"""Ephemeral, authenticated WebRTC signaling; no media or recordings on server."""
import os
import presence
import time
import uuid
import threading
import hmac
import hashlib
import base64
from flask import Blueprint, g, request
from auth import require_firebase_user
from db import query_all, query_one
from push import push_to_users
from responses import ok, error

bp = Blueprint("call_api", __name__, url_prefix="/api/me")
_lock = threading.RLock()
_rooms = {}
MAX_PEERS = 4
MAX_ROOMS = 64
MAX_SIGNALS = 512


def now():
    return time.monotonic()


def _close(room, reason):
    room.update(state="ended", reason=reason, ended=now(), peers={}, signals=[])


def _prune():
    t = now()
    for key, room in list(_rooms.items()):
        if room["state"] == "ended":
            if t - room["ended"] > 60:
                del _rooms[key]
            continue
        for uid, peer in list(room["peers"].items()):
            if t - peer["seen"] > 35:
                del room["peers"][uid]
        if not room["peers"] or t - room["created"] > 7200:
            _close(room, "timeout")
        elif room["kind"] == "private" and (
            (room["connected"] and len(room["peers"]) < 2)
            or (not room["connected"] and t - room["created"] > 60)
        ):
            _close(room, "timeout")
        elif room["kind"] == "group" and not room["connected"] and t - room["created"] > 90:
            _close(room, "timeout")
        else:
            room["signals"] = [s for s in room["signals"] if t - s["time"] < 90]


def _info(room, uid, after=0):
    peers = room["peers"]
    return {
        "id": room["id"], "chat_id": room["chat_id"], "title": (next((p["name"] for k,p in room["members"].items() if k!=uid),room["title"]) if room["kind"]=="private" else room["title"]),
        "kind": room["kind"], "video": room["video"], "state": room["state"],
        "reason": room.get("reason"), "my_id": uid,
        "joined": uid in peers,
        "peers": [{"id": k, "name": p["name"], "photo_url": p["photo_url"],
                   "join_id": p["join_id"]} for k, p in peers.items()],
        "signals": [{k: s[k] for k in ("seq","from_id","from_join","type","data")}
                    for s in room["signals"]
                    if uid in peers and s["to_id"] == uid and
                    s["to_join"] == peers[uid]["join_id"] and s["seq"] > after],
    }


def _room(call_id, uid):
    room = _rooms.get(call_id)
    return room if room and uid in room["members"] else None


def _identity():
    return g.user["id"] if g.user else None


def _join(room, uid):
    profile = room["members"][uid]
    room["peers"][uid] = {
        "join_id": uuid.uuid4().hex,
        "name": profile["name"], "photo_url": profile["photo_url"], "seen": now(),
    }
    room["declined"].discard(uid)
    if len(room["peers"]) >= 2:
        room["connected"] = True


def _busy(uid, except_id=None):
    return any(r["state"] == "active" and r["id"] != except_id and uid in r["peers"]
               for r in _rooms.values())


@bp.get("/calls/ice")
@require_firebase_user
def ice_servers():
    if not _identity():
        return error("Login diperlukan", 401)
    servers = [{"urls": ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"]}]
    # Optional coturn REST credentials, never expose the shared secret.
    turn_url, secret = os.getenv("CALL_TURN_URL"), os.getenv("CALL_TURN_SECRET")
    if turn_url and secret:
        username = f"{int(time.time())+3600}:{_identity()}"
        credential = base64.b64encode(hmac.new(secret.encode(), username.encode(), hashlib.sha1).digest()).decode()
        servers.append({"urls": [turn_url], "username": username, "credential": credential})
    return ok(servers)


@bp.post("/chats/<int:chat_id>/call")
@require_firebase_user
def start_call(chat_id):
    uid = _identity()
    if not uid:
        return error("Login diperlukan", 401)
    body = request.get_json(silent=True)
    if not isinstance(body, dict) or type(body.get("video")) is not bool:
        return error("Mode panggilan tidak valid", 422)
    chat = query_one("SELECT c.type,c.title FROM conversations c JOIN conversation_members cm "
                     "ON cm.conversation_id=c.id WHERE c.id=%s AND cm.user_id=%s",(chat_id,uid))
    if not chat:
        return error("Chat tidak ditemukan", 404)
    rows = query_all("SELECT u.id,COALESCE(u.name,u.email) AS name,u.photo_url FROM conversation_members cm "
                     "JOIN users u ON u.id=cm.user_id WHERE cm.conversation_id=%s AND u.is_active=1",(chat_id,))
    profiles = {r["id"]:r for r in rows}
    if uid not in profiles or len(profiles)<2:
        return error("Kontak tidak tersedia", 422)
    with _lock:
        _prune()
        for r in _rooms.values():
            if r["chat_id"]==chat_id and r["state"]=="active":
                return ok(_info(r,uid)) if uid in r["members"] else error("Panggilan tidak ditemukan",404)
        if _busy(uid) or len(_rooms)>=MAX_ROOMS:
            return error("Panggilan sedang sibuk",409)
        if any(r["creator"]==uid and now()-r["created"]<5 for r in _rooms.values()):
            return error("Tunggu sebentar sebelum memanggil lagi",429)
        rid=uuid.uuid4().hex
        room={"id":rid,"chat_id":chat_id,"kind":chat["type"],
              "title":chat["title"] or profiles[uid]["name"],
              "video":body["video"],"state":"active","creator":uid,
              "members":profiles,"peers":{},"declined":set(),
              "signals":[],"seq":0,"created":now(),"connected":False}
        _rooms[rid]=room
        _join(room,uid)
        payload=_info(room,uid)
    # No media is transmitted through FCM; it only rings invited chat members.
    try:
        push_to_users([k for k in profiles if k!=uid],
                      data={"type":"call","call_id":rid,"chat_id":chat_id,"video":str(body["video"]).lower()},
                      title="Panggilan video" if body["video"] else "Panggilan suara",
                      body=f"{profiles[uid]['name']} mengundang Anda",tag=f"call_{rid}")
    except Exception:
        pass # the authenticated incoming poll is a fallback
    return ok(payload,"Panggilan dibuat",201)


@bp.get("/calls/incoming")
@require_firebase_user
def incoming():
    uid=_identity()
    if not uid: return error("Login diperlukan",401)
    presence.legacy_touch(uid,request.headers)
    with _lock:
        _prune()
        if _busy(uid): return ok(None)
        r=next((r for r in reversed(list(_rooms.values())) if r["state"]=="active"
                and uid in r["members"] and uid not in r["declined"] and uid not in r["peers"]
                and len(r["peers"]) < MAX_PEERS),None)
        return ok(_info(r,uid) if r else None)


@bp.get("/calls/<call_id>")
@require_firebase_user
def poll_call(call_id):
    uid=_identity()
    presence.legacy_touch(uid,request.headers)
    with _lock:
        _prune()
        r=_room(call_id,uid)
        if not r: return error("Panggilan tidak ditemukan",404)
        if uid in r["peers"]: r["peers"][uid]["seen"]=now()
        return ok(_info(r,uid,max(0,request.args.get("after",0,type=int))))


@bp.post("/calls/<call_id>/join")
@require_firebase_user
def join_call(call_id):
    uid=_identity()
    with _lock:
        _prune()
        r=_room(call_id,uid)
        if not r: return error("Panggilan tidak ditemukan",404)
        if r["state"]!="active": return error("Panggilan telah berakhir",409)
        if uid not in r["peers"]:
            if _busy(uid) or len(r["peers"])>=MAX_PEERS: return error("Panggilan penuh atau sibuk",409)
            _join(r,uid)
        return ok(_info(r,uid))


@bp.post("/calls/<call_id>/signal")
@require_firebase_user
def send_signal(call_id):
    uid=_identity()
    if request.content_length and request.content_length>100000:
        return error("Data signaling terlalu besar",413)
    body=request.get_json(silent=True)
    if not isinstance(body,dict): return error("Data signaling tidak valid",422)
    kind,data,other,join=body.get("type"),body.get("data"),body.get("to_id"),body.get("to_join")
    if type(other) is not int or uid==other or not isinstance(join,str) or not isinstance(data,dict):
        return error("Data signaling tidak valid",422)
    if kind in ("offer","answer"):
        if set(data)!={"type","sdp"} or data["type"]!=kind or not isinstance(data["sdp"],str) or not 1<=len(data["sdp"])<=75000:
            return error("SDP tidak valid",422)
    elif kind=="candidate":
        if set(data)!={"candidate","sdpMid","sdpMLineIndex"} or not isinstance(data["candidate"],str) or not 1<=len(data["candidate"])<=2048:
            return error("ICE tidak valid",422)
        if data["sdpMid"] is not None and (not isinstance(data["sdpMid"],str) or len(data["sdpMid"])>64):
            return error("ICE tidak valid",422)
        if data["sdpMLineIndex"] is not None and (type(data["sdpMLineIndex"]) is not int or not 0<=data["sdpMLineIndex"]<=32):
            return error("ICE tidak valid",422)
    else: return error("Sinyal tidak didukung",422)
    with _lock:
        _prune()
        r=_room(call_id,uid)
        if not r or uid not in r["peers"] or other not in r["peers"]: return error("Peserta tidak tersedia",404)
        if r["state"]!="active" or r["peers"][other]["join_id"]!=join: return error("Peserta telah berubah",409)
        if sum(1 for s in r["signals"] if s["from_id"]==uid)>128:
            return error("Batas signaling tercapai",429)
        r["seq"]+=1
        r["signals"].append({"seq":r["seq"],"from_id":uid,"from_join":r["peers"][uid]["join_id"],
                             "to_id":other,"to_join":join,"type":kind,"data":data,"time":now()})
        r["signals"]=r["signals"][-MAX_SIGNALS:]
        return ok()


@bp.post("/calls/<call_id>/leave")
@require_firebase_user
def leave_call(call_id):
    uid=_identity()
    with _lock:
        _prune()
        r=_room(call_id,uid)
        if not r: return error("Panggilan tidak ditemukan",404)
        if r["state"]=="active":
            r["peers"].pop(uid,None)
            r["declined"].add(uid)
            r["signals"]=[s for s in r["signals"] if s["from_id"]!=uid and s["to_id"]!=uid]
            if r["kind"]=="private" or not r["peers"]:
                _close(r,"ended")
        return ok()
