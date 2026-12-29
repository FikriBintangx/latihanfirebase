"""[Materi 10] API CHAT untuk aplikasi Flutter (seperti WhatsApp).

Semua endpoint wajib header:  Authorization: Bearer <Firebase ID Token>

| Method | Endpoint                                  | Fungsi                                 |
|--------|-------------------------------------------|----------------------------------------|
| GET    | /api/me/contacts?search=                  | daftar user yang bisa diajak chat      |
| GET    | /api/me/chats                             | daftar percakapan saya (+ belum dibaca)|
| POST   | /api/me/chats                             | buka / buat chat dengan user lain      |
| GET    | /api/me/chats/<id>/messages               | ambil pesan (?after_id= / ?before_id=) |
| POST   | /api/me/chats/<id>/messages               | kirim pesan                            |
| PATCH  | /api/me/chats/<id>/read                   | tandai sudah dibaca (centang biru)     |

Cara kerja "real-time":
  1. Pesan disimpan ke MySQL (sumber kebenaran).
  2. Server mengirim push FCM ke HP penerima → aplikasi langsung mengambil pesan baru.
  3. Aplikasi juga mengecek berkala (polling) sebagai cadangan jika push terlambat.
"""
import base64
import json
import re
import presence

from flask import Response, Blueprint, g, request
from pymysql.err import IntegrityError

from auth import require_firebase_user
from db import execute, get_db, query_all, query_one
from push import push_to_users
from responses import error, ok

bp = Blueprint("chat_api", __name__, url_prefix="/api/me")

MAX_BODY = 2000          # panjang maksimal satu pesan
DEFAULT_LIMIT = 30       # jumlah pesan per halaman
CONTACT_FIELDS = "id, name, email, nim, prodi, role, photo_url"


# ================================================================
#  Fungsi bantu
# ================================================================
def _need_login_first():
    return error("User belum terdaftar. Panggil POST /api/me/login terlebih dahulu.", 404)


def _membership(chat_id: int) -> dict | None:
    """Baris conversation_members milik user yang login (None = bukan anggota)."""
    return query_one(
        "SELECT * FROM conversation_members WHERE conversation_id = %s AND user_id = %s",
        (chat_id, g.user["id"]),
    )


def _others_progress(chat_id: int) -> tuple[int, int]:
    """Sampai pesan mana SEMUA anggota lain sudah menerima & membaca.
    Untuk chat private hanya ada 1 anggota lain. Untuk grup dipakai MIN
    (centang biru jika semua anggota sudah membaca)."""
    row = query_one(
        "SELECT MIN(last_delivered_message_id) AS delivered, MIN(last_read_message_id) AS read_id "
        "FROM conversation_members WHERE conversation_id = %s AND user_id <> %s",
        (chat_id, g.user["id"]),
    )
    return int(row["delivered"] or 0), int(row["read_id"] or 0)


def _mark_delivered(chat_ids: list[int] | None = None):
    """Saat aplikasi mengambil data, berarti pesan sudah SAMPAI di HP → centang dua."""
    sql = (
        "UPDATE conversation_members cm SET cm.last_delivered_message_id = GREATEST("
        "  cm.last_delivered_message_id,"
        "  (SELECT COALESCE(MAX(m.id), 0) FROM messages m WHERE m.conversation_id = cm.conversation_id)"
        ") WHERE cm.user_id = %s"
    )
    params = [g.user["id"]]
    if chat_ids:
        sql += f" AND cm.conversation_id IN ({', '.join(['%s'] * len(chat_ids))})"
        params += chat_ids
    execute(sql, params)


def _clean_message(row: dict) -> dict:
    reactions = json.loads(row["reactions"] or "{}")
    return {
        "reply_id": row["reply_id"],
        "quote": row["quote"],
        "filename": row["filename"],
        "edited": bool(row["edited"]),
        "deleted": bool(row["deleted"]),
        "reactions": list(reactions.values()),
        "my_reaction": reactions.get(str(g.user["id"])),
        "id": row["id"],
        "conversation_id": row["conversation_id"],
        "sender_id": row["sender_id"],
        "sender_name": row.get("sender_name"),
        "sender_photo_url": row.get("sender_photo_url"),
        "body": row["body"],
        "client_id": row["client_id"],
        "created_at": row["created_at"],
        "is_mine": row["sender_id"] == g.user["id"],
    }


MESSAGE_SELECT = (
    "SELECT m.id, m.conversation_id, m.sender_id, m.body, m.client_id, m.created_at, "
    "m.reply_id, q.body AS quote, m.filename, m.edited, m.deleted, m.reactions, "
    "COALESCE(u.name, u.email) AS sender_name, u.photo_url AS sender_photo_url "
    "FROM messages m JOIN users u ON u.id = m.sender_id LEFT JOIN messages q ON q.id=m.reply_id "
)


def _load_chats(chat_id: int | None = None, only_with_messages: bool = True) -> list[dict]:
    """Daftar percakapan user yang login, lengkap dengan lawan bicara,
    pesan terakhir, jumlah belum dibaca, dan progres baca anggota lain."""
    where = "me.user_id = %s"
    params: list = [g.user["id"]]
    if chat_id is not None:
        where += " AND c.id = %s"
        params.append(chat_id)
    if only_with_messages:
        where += " AND (m.id IS NOT NULL OR c.type = 'group')"  # grup baru tetap tampil sebelum pesan pertama

    rows = query_all(
        "SELECT c.id, c.type, c.title, c.created_at, "
        "  m.id AS last_id, m.sender_id AS last_sender_id, m.body AS last_body, "
        "  m.client_id AS last_client_id, m.created_at AS last_created_at, "
        "  (SELECT COUNT(*) FROM messages x WHERE x.conversation_id = c.id "
        "     AND x.id > me.last_read_message_id AND x.sender_id <> me.user_id) AS unread_count "
        "FROM conversation_members me "
        "JOIN conversations c ON c.id = me.conversation_id "
        "LEFT JOIN messages m ON m.id = (SELECT MAX(id) FROM messages WHERE conversation_id = c.id) "
        f"WHERE {where} "
        "ORDER BY COALESCE(m.created_at, c.created_at) DESC, c.id DESC",
        params,
    )
    if not rows:
        return []

    # Anggota LAIN dari semua percakapan di atas — cukup satu query
    ids = [r["id"] for r in rows]
    members = query_all(
        f"SELECT cm.conversation_id, cm.last_delivered_message_id, cm.last_read_message_id, "
        f"  u.{CONTACT_FIELDS.replace(', ', ', u.')} "
        f"FROM conversation_members cm JOIN users u ON u.id = cm.user_id "
        f"WHERE cm.conversation_id IN ({', '.join(['%s'] * len(ids))}) AND cm.user_id <> %s",
        [*ids, g.user["id"]],
    )
    by_chat: dict[int, list[dict]] = {}
    for mem in members:
        by_chat.setdefault(mem["conversation_id"], []).append(mem)

    result = []
    for r in rows:
        others = by_chat.get(r["id"], [])
        peer = None
        if r["type"] == "private" and others:
            o = others[0]
            peer = presence.enrich({k: o[k] for k in ("id", "name", "email", "nim", "prodi", "role", "photo_url")})
        title = r["title"] or (peer and (peer["name"] or peer["email"])) or "Chat"
        last_message = None
        if r["last_id"]:
            last_message = {
                "id": r["last_id"],
                "conversation_id": r["id"],
                "sender_id": r["last_sender_id"],
                "body": r["last_body"],
                "client_id": r["last_client_id"],
                "created_at": r["last_created_at"],
                "is_mine": r["last_sender_id"] == g.user["id"],
            }
        result.append({
            "id": r["id"],
            "type": r["type"],
            "title": title,
            "peer": peer,
            "member_count": len(others) + 1,
            "last_message": last_message,
            "unread_count": int(r["unread_count"]),
            "delivered_up_to": min((o["last_delivered_message_id"] for o in others), default=0),
            "read_up_to": min((o["last_read_message_id"] for o in others), default=0),
        })
    return result


# ================================================================
#  1. KONTAK
# ================================================================
@bp.get("/contacts")
@require_firebase_user
def contacts():
    """Semua user aktif selain diri sendiri. ?search= mencari nama / email / NIM."""
    if g.user is None:
        return _need_login_first()
    search = request.args.get("search", "").strip()
    sql = f"SELECT {CONTACT_FIELDS} FROM users WHERE is_active = 1 AND id <> %s"
    params: list = [g.user["id"]]
    if search:
        sql += " AND (name LIKE %s OR email LIKE %s OR nim LIKE %s)"
        like = f"%{search}%"
        params += [like, like, like]
    sql += " ORDER BY COALESCE(name, email) LIMIT 50"
    return ok([presence.enrich(row) for row in query_all(sql, params)])


# ================================================================
#  2. DAFTAR PERCAKAPAN
# ================================================================
@bp.get("/chats")
@require_firebase_user
def list_chats():
    if g.user is None:
        return _need_login_first()
    _mark_delivered()  # semua pesan yang terlihat di daftar → sudah sampai
    chats = _load_chats()
    total_unread = sum(c["unread_count"] for c in chats)
    return ok(chats, total_unread=total_unread)


@bp.post("/chats")
@require_firebase_user
def open_chat():
    """Body: {"user_id": 7}. Membuka chat private dengan user 7.
    Jika sudah pernah ada → 200 (chat lama), jika belum → 201 (chat baru)."""
    if g.user is None:
        return _need_login_first()
    body = request.get_json(silent=True) or {}
    other_id = body.get("user_id")
    if not isinstance(other_id, int):
        return error("Data tidak valid", 422, {"user_id": "Wajib angka (id user)"})
    if other_id == g.user["id"]:
        return error("Data tidak valid", 422, {"user_id": "Tidak bisa chat dengan diri sendiri"})
    other = query_one("SELECT id FROM users WHERE id = %s AND is_active = 1", (other_id,))
    if other is None:
        return error("User tujuan tidak ditemukan", 404)

    a, b = sorted([g.user["id"], other_id])
    key = f"{a}-{b}"
    existing = query_one("SELECT id FROM conversations WHERE private_key = %s", (key,))
    status, message = 200, "Chat sudah ada"
    if existing:
        chat_id = existing["id"]
    else:
        try:
            chat_id = execute(
                "INSERT INTO conversations (type, private_key, created_by) VALUES ('private', %s, %s)",
                (key, g.user["id"]),
            )
            execute(
                "INSERT INTO conversation_members (conversation_id, user_id) VALUES (%s, %s), (%s, %s)",
                (chat_id, a, chat_id, b),
            )
            status, message = 201, "Chat baru dibuat"
        except IntegrityError:
            # Dua orang membuka chat bersamaan → pakai yang sudah dibuat duluan
            chat_id = query_one("SELECT id FROM conversations WHERE private_key = %s", (key,))["id"]

    chat = _load_chats(chat_id, only_with_messages=False)[0]
    return ok(chat, message, status)


@bp.post("/chats/group")
@require_firebase_user
def create_group():
    """Buat grup atomik dengan 2–49 kontak aktif (maksimal 50 anggota)."""
    if g.user is None:
        return _need_login_first()
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return error("Data grup tidak valid", 422)
    title, ids = body.get("title"), body.get("user_ids")
    if not isinstance(title, str) or not 1 <= len(title.strip()) <= 100:
        return error("Nama grup harus 1–100 karakter", 422)
    uid = g.user["id"]
    if (not isinstance(ids, list) or not 2 <= len(ids) <= 49
            or any(type(i) is not int or i <= 0 or i == uid for i in ids)
            or len(set(ids)) != len(ids)):
        return error("Pilih 2–49 kontak berbeda", 422)
    db = get_db()
    db.begin()
    try:
        active = query_all(
            f"SELECT id FROM users WHERE is_active=1 AND id IN ({','.join(['%s']*len(ids))}) FOR UPDATE",
            ids)
        if len(active) != len(ids):
            db.rollback()
            return error("Salah satu kontak tidak tersedia", 404)
        chat_id = execute("INSERT INTO conversations (type,title,created_by) VALUES ('group',%s,%s)",
                          (title.strip(), uid))
        with db.cursor() as cur:
            cur.executemany(
                "INSERT INTO conversation_members (conversation_id,user_id) VALUES (%s,%s)",
                [(chat_id, member) for member in [uid, *ids]])
        db.commit()
    except Exception:
        db.rollback()
        raise
    return ok(_load_chats(chat_id, only_with_messages=False)[0], "Grup dibuat", 201)


@bp.get("/chats/<int:chat_id>/members")
@require_firebase_user
def chat_members(chat_id):
    if not g.user or not _membership(chat_id):
        return error("Chat tidak ditemukan", 404)
    return ok([presence.enrich(row) for row in query_all(
        "SELECT u.id, COALESCE(u.name,'Pengguna') AS name, u.photo_url "
        "FROM conversation_members cm JOIN users u ON u.id=cm.user_id "
        "WHERE cm.conversation_id=%s ORDER BY u.name,u.id", (chat_id,))])


# ================================================================
#  3. PESAN
# ================================================================
@bp.get("/chats/<int:chat_id>/messages")
@require_firebase_user
def get_messages(chat_id):
    """Query parameter (pilih salah satu):
    (kosong)       → pesan TERBARU (saat ruang chat dibuka)
    ?after_id=120  → pesan SETELAH id 120 (pesan baru, dipakai polling)
    ?before_id=80  → pesan SEBELUM id 80 (scroll ke atas, pesan lama)
    ?limit=30      → jumlah maksimal (default 30, maks 100)
    """
    if g.user is None:
        return _need_login_first()
    if _membership(chat_id) is None:
        return error("Chat tidak ditemukan", 404)

    limit = min(max(request.args.get("limit", DEFAULT_LIMIT, type=int), 1), 100)
    after_id = request.args.get("after_id", type=int)
    before_id = request.args.get("before_id", type=int)

    state = query_one(
        "SELECT CAST(NOW(6) AS CHAR) AS cursor_time, "
        "EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=%s "
        "AND user_id<>%s AND typing_until>NOW(6)) AS typing", (chat_id, g.user["id"]))
    changes = []
    since = request.args.get("since")
    if after_id is not None and since:
        changes = query_all(
            MESSAGE_SELECT + "WHERE m.conversation_id=%s AND m.id<=%s "
            "AND (m.changed_at >= %s OR q.changed_at >= %s)",
            (chat_id, after_id, since, since))
    if after_id is not None:
        rows = query_all(
            MESSAGE_SELECT + "WHERE m.conversation_id = %s AND m.id > %s ORDER BY m.id ASC LIMIT %s",
            (chat_id, after_id, limit),
        )
    else:
        sql = MESSAGE_SELECT + "WHERE m.conversation_id = %s"
        params: list = [chat_id]
        search = request.args.get("search", "").strip()
        if search:
            sql += " AND m.deleted=0 AND LOCATE(%s,m.body)>0"
            params.append(search)
        if before_id is not None:
            sql += " AND m.id < %s"
            params.append(before_id)
        sql += " ORDER BY m.id DESC LIMIT %s"
        params.append(limit)
        rows = list(reversed(query_all(sql, params)))  # tampilkan urut lama → baru

    has_more = after_id is None and len(rows) == limit
    _mark_delivered([chat_id])
    delivered, read_id = _others_progress(chat_id)
    peer = query_one("SELECT u.id,u.name,u.email,u.photo_url FROM conversations c "
                     "JOIN conversation_members cm ON cm.conversation_id=c.id "
                     "JOIN users u ON u.id=cm.user_id "
                     "WHERE c.id=%s AND c.type='private' AND u.id<>%s",
                     (chat_id,g.user["id"]))
    return ok(
        [_clean_message(r) for r in rows],
        delivered_up_to=delivered,
        read_up_to=read_id,
        has_more=has_more,
        cursor_time=state["cursor_time"],
        typing=bool(state["typing"]),
        changes=[_clean_message(r) for r in changes],
        peer=presence.enrich(peer) if peer else None,
    )


@bp.post("/chats/<int:chat_id>/messages")
@require_firebase_user
def send_message(chat_id):
    """Body: {"body": "Halo!", "client_id": "a1b2c3"}  (client_id opsional)."""
    if g.user is None:
        return _need_login_first()
    if _membership(chat_id) is None:
        return error("Chat tidak ditemukan", 404)

    if request.content_length and request.content_length > 8 * 1024 * 1024:
        return error("Permintaan terlalu besar", 413)
    data = request.get_json(silent=True) or {}
    text = str(data.get("body", "")).strip()
    reply = data.get("reply_id")
    if reply is not None and (type(reply) is not int or not query_one(
            "SELECT id FROM messages WHERE conversation_id=%s AND id=%s AND deleted=0",
            (chat_id, reply))):
        return error("Pesan yang dibalas tidak tersedia", 422)
    filename = data.get("filename")
    blob = None
    if filename is not None:
        if not isinstance(filename, str) or not re.fullmatch(
                r"[\w .()-]{1,165}\.(jpg|jpeg|png|webp|pdf|docx?|xlsx?|pptx?|txt|m4a)",
                filename, re.I):
            return error("Nama atau jenis file tidak didukung", 422)
        try:
            blob = base64.b64decode(data.get("content"), validate=True)
        except (ValueError, TypeError):
            return error("File tidak valid", 422)
        if not blob or len(blob) > 5 * 1024 * 1024:
            return error("Ukuran file harus 1 byte sampai 5 MB", 422)
        text = filename
    client_id = str(data.get("client_id") or "").strip()[:64] or None
    if not text:
        return error("Data tidak valid", 422, {"body": "Pesan tidak boleh kosong"})
    if len(text) > MAX_BODY:
        return error("Data tidak valid", 422, {"body": f"Maksimal {MAX_BODY} karakter"})

    # Pesan yang sama dikirim ulang (retry) → kembalikan yang lama, jangan dobel
    if client_id:
        dup = query_one(MESSAGE_SELECT + "WHERE m.sender_id = %s AND m.client_id = %s",
                        (g.user["id"], client_id))
        if dup and dup["conversation_id"] != chat_id:
            return error("ID pesan sudah digunakan", 409)
        if dup:
            return ok(_clean_message(dup), "Pesan sudah pernah diterima")

    try:
        message_id = execute(
            "INSERT INTO messages (conversation_id, sender_id, body, client_id, reply_id, filename, attachment) VALUES (%s, %s, %s, %s, %s, %s, %s)",
            (chat_id, g.user["id"], text, client_id, reply, filename, blob),
        )
    except IntegrityError:
        dup = query_one(MESSAGE_SELECT + "WHERE m.sender_id = %s AND m.client_id = %s",
                        (g.user["id"], client_id))
        if not dup or dup["conversation_id"] != chat_id:
            return error("ID pesan tidak valid", 409)
        return ok(_clean_message(dup), "Pesan sudah pernah diterima")

    # Pesan sendiri otomatis dianggap sudah dibaca oleh pengirimnya
    execute(
        "UPDATE conversation_members SET last_read_message_id = %s, last_delivered_message_id = %s "
        "WHERE conversation_id = %s AND user_id = %s",
        (message_id, message_id, chat_id, g.user["id"]),
    )
    message = _clean_message(query_one(MESSAGE_SELECT + "WHERE m.id = %s", (message_id,)))

    # Push ke HP semua anggota lain
    chat = query_one("SELECT type, title FROM conversations WHERE id = %s", (chat_id,))
    receivers = [r["user_id"] for r in query_all(
        "SELECT user_id FROM conversation_members WHERE conversation_id = %s AND user_id <> %s",
        (chat_id, g.user["id"]),
    )]
    sender_name = message["sender_name"]
    title = sender_name if chat["type"] == "private" else f"{chat['title']}: {sender_name}"
    summary = push_to_users(
        receivers,
        data={
            "type": "chat",
            "chat_id": chat_id,
            "message_id": message_id,
            "sender_id": g.user["id"],
            "sender_name": sender_name,
            "chat_title": chat["title"] or sender_name,
            "chat_type": chat["type"],
            "member_count": len(receivers) + 1,
        },
        title=title,
        body=text[:100],
        tag=f"chat_{chat_id}",  # notifikasi dari chat yang sama saling menggantikan
    )
    return ok(message, "Pesan terkirim", 201, push=summary)


@bp.patch("/chats/<int:chat_id>/read")
@require_firebase_user
def mark_chat_read(chat_id):
    """Tandai semua pesan di chat ini sudah dibaca (atau sampai last_message_id)."""
    if g.user is None:
        return _need_login_first()
    member = _membership(chat_id)
    if member is None:
        return error("Chat tidak ditemukan", 404)

    body = request.get_json(silent=True) or {}
    max_id = int(query_one(
        "SELECT COALESCE(MAX(id), 0) AS max_id FROM messages WHERE conversation_id = %s", (chat_id,)
    )["max_id"])
    last_id = body.get("last_message_id")
    # Tidak dikirim → baca semua. Dikirim → tidak boleh melebihi pesan terakhir yang ada.
    last_id = min(last_id, max_id) if isinstance(last_id, int) else max_id

    new_read = max(member["last_read_message_id"], last_id)
    if new_read > member["last_read_message_id"]:
        execute(
            "UPDATE conversation_members SET last_read_message_id = %s, "
            "last_delivered_message_id = GREATEST(last_delivered_message_id, %s) WHERE id = %s",
            (new_read, new_read, member["id"]),
        )
        # Beri tahu pengirim agar centangnya berubah biru (push data-only, tidak muncul di HP)
        others = [r["user_id"] for r in query_all(
            "SELECT user_id FROM conversation_members WHERE conversation_id = %s AND user_id <> %s",
            (chat_id, g.user["id"]),
        )]
        push_to_users(
            others,
            data={"type": "chat_read", "chat_id": chat_id, "reader_id": g.user["id"],
                  "last_read_message_id": new_read},
            data_only=True,
        )
    return ok({"chat_id": chat_id, "last_read_message_id": new_read}, "Ditandai sudah dibaca")


@bp.post("/chats/<int:chat_id>/typing")
@require_firebase_user
def typing(chat_id):
    if not g.user or not _membership(chat_id):
        return error("Chat tidak ditemukan", 404)
    active = (request.get_json(silent=True) or {}).get("active") is True
    execute("UPDATE conversation_members SET typing_until=IF(%s,NOW(6)+INTERVAL 5 SECOND,NULL) "
            "WHERE conversation_id=%s AND user_id=%s", (active, chat_id, g.user["id"]))
    return ok()


@bp.get("/chats/<int:chat_id>/messages/<int:mid>/file")
@require_firebase_user
def download(chat_id, mid):
    if not g.user or not _membership(chat_id):
        return error("Chat tidak ditemukan", 404)
    row = query_one("SELECT attachment FROM messages WHERE conversation_id=%s AND id=%s",
                    (chat_id, mid))
    if not row or not row["attachment"]:
        return error("File tidak ditemukan", 404)
    return Response(row["attachment"], mimetype="application/octet-stream",
                    headers={"Cache-Control": "private, no-store", "Content-Disposition": "attachment"})


@bp.route("/chats/<int:chat_id>/messages/<int:mid>", methods=["PATCH", "DELETE"])
@require_firebase_user
def change_message(chat_id, mid):
    if not g.user or not _membership(chat_id):
        return error("Chat tidak ditemukan", 404)
    if request.content_length and request.content_length > 8 * 1024 * 1024:
        return error("Permintaan terlalu besar", 413)
    data = request.get_json(silent=True) or {}
    uid = g.user["id"]
    where = " WHERE conversation_id=%s AND id=%s AND deleted=0"
    if request.method == "DELETE":
        execute("UPDATE messages SET deleted=1,body='Pesan dihapus',filename=NULL,"
                "attachment=NULL,reactions=NULL,reply_id=NULL,edited=0" + where +
                " AND sender_id=%s", (chat_id, mid, uid))
    elif "reaction" in data:
        emoji = data["reaction"]
        path = f'$."{uid}"'
        if emoji is None:
            execute("UPDATE messages SET reactions=JSON_REMOVE(reactions,%s)" + where,
                    (path, chat_id, mid))
        elif emoji in ("❤️", "😂", "👍", "😭"):
            execute("UPDATE messages SET reactions=JSON_SET(COALESCE(reactions,JSON_OBJECT()),%s,%s)"
                    + where, (path, emoji, chat_id, mid))
        else:
            return error("Emoji tidak valid", 422)
    else:
        body = data.get("body")
        if not isinstance(body, str) or not 0 < len(body.strip()) <= MAX_BODY:
            return error("Isi pesan harus 1–2000 karakter", 422)
        execute("UPDATE messages SET body=%s,edited=1" + where +
                " AND sender_id=%s AND filename IS NULL", (body.strip(), chat_id, mid, uid))
    row = query_one(MESSAGE_SELECT + "WHERE m.conversation_id=%s AND m.id=%s", (chat_id, mid))
    if not row or (request.method == "DELETE" or "reaction" not in data) and row["sender_id"] != uid:
        return error("Pesan tidak bisa diubah", 403)
    if request.method != "DELETE" and (row["deleted"] or ("reaction" not in data and row["filename"])):
        return error("Pesan tidak bisa diubah", 409)
    return ok(_clean_message(row))
