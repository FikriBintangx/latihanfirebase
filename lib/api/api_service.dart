import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:login_firebase/api/api_config.dart';
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/models/user_profile.dart';

/// Error dari API, berisi pesan yang siap ditampilkan ke user.
class ApiException implements Exception {
  final String message;
  final int? statusCode;

  /// Error per field dari server (status 422), contoh: {"nim": "NIM sudah terdaftar"}
  final Map<String, String> fieldErrors;

  ApiException(this.message, {this.statusCode, this.fieldErrors = const {}});

  @override
  String toString() => message;
}

/// Semua komunikasi aplikasi dengan backend ada di sini.
/// Halaman (screen) TIDAK memanggil http langsung, cukup memanggil ApiService.
class ApiService {
  ApiService._();
  static String? presenceSession;

  // ================================================================
  //  BAGIAN 1 — "Mesin" request: header, kirim, baca JSON, cek error
  // ================================================================

  /// Header untuk setiap request.
  /// Firebase ID token dikirim sebagai Bearer token → backend tahu siapa kita.
  static Future<Map<String, String>> _headers() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw ApiException('Anda belum login', statusCode: 401);
    }
    // getIdToken() otomatis memperbarui token jika sudah kedaluwarsa (berlaku 1 jam)
    final idToken = await user.getIdToken().timeout(
      ApiConfig.timeout,
      onTimeout: () => throw ApiException(
        'Gagal mengambil token Firebase (timeout). Periksa koneksi internet.',
      ),
    );
    return {
      'Authorization': 'Bearer $idToken',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      'X-Presence-Session': ?presenceSession,
    };
  }

  /// Kirim request lalu kembalikan JSON respons (Map).
  /// Melempar [ApiException] jika gagal.
  static Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final url = Uri.parse('${ApiConfig.baseUrl}$path');
    final headers = await _headers();
    final encoded = body == null ? null : jsonEncode(body);

    http.Response response;
    try {
      final Future<http.Response> request = switch (method) {
        'GET' => http.get(url, headers: headers),
        'POST' => http.post(url, headers: headers, body: encoded),
        'PUT' => http.put(url, headers: headers, body: encoded),
        'PATCH' => http.patch(url, headers: headers, body: encoded),
        'DELETE' => http.delete(url, headers: headers, body: encoded),
        _ => throw ArgumentError('Method tidak dikenal: $method'),
      };
      response = await request.timeout(ApiConfig.timeout);
    } on TimeoutException {
      throw ApiException('Server tidak merespons. Coba lagi nanti.');
    } on http.ClientException catch (e) {
      // Server mati, IP salah, beda jaringan WiFi, dsb.
      throw ApiException(
        'Tidak bisa terhubung ke server (${ApiConfig.baseUrl}).\n${e.message}',
      );
    } catch (e) {
      throw ApiException(
        'Gagal terhubung ke server (${ApiConfig.baseUrl}).\n$e',
      );
    }

    debugPrint('[API] $method ${url.path} → ${response.statusCode}');

    Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      throw ApiException(
        'Respons server bukan JSON (status ${response.statusCode})',
        statusCode: response.statusCode,
      );
    }

    if (json['success'] != true) {
      final errors =
          (json['errors'] as Map?)?.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ) ??
          {};
      throw ApiException(
        json['message']?.toString() ?? 'Terjadi kesalahan',
        statusCode: response.statusCode,
        fieldErrors: errors,
      );
    }
    return json;
  }

  // ================================================================
  //  BAGIAN 2 — Endpoint: satu fungsi untuk satu endpoint
  // ================================================================

  /// POST /api/me/login — catat login & ambil profil dari MySQL.
  static Future<UserProfile> login() async {
    final json = await _send('POST', '/me/login');
    return UserProfile.fromJson(json['data'] as Map<String, dynamic>);
  }

  /// GET /api/me — profil user yang sedang login.
  static Future<UserProfile> getProfile() async {
    final json = await _send('GET', '/me');
    return UserProfile.fromJson(json['data'] as Map<String, dynamic>);
  }

  /// PUT /api/me — ubah profil.
  static Future<UserProfile> updateProfile({
    required String name,
    required String nim,
    required String prodi,
    int? angkatan,
    String? phone,
  }) async {
    final json = await _send(
      'PUT',
      '/me',
      body: {
        'name': name,
        'nim': nim,
        'prodi': prodi,
        'angkatan': angkatan,
        'phone': phone,
      },
    );
    return UserProfile.fromJson(json['data'] as Map<String, dynamic>);
  }

  /// POST /api/me/devices — daftarkan FCM token HP ini.
  static Future<void> registerDevice(String fcmToken) async {
    await _send(
      'POST',
      '/me/devices',
      body: {
        'fcm_token': fcmToken,
        'platform': defaultTargetPlatform.name, // "android" / "iOS"
      },
    );
  }

  /// DELETE /api/me/devices/{token} — dipanggil saat logout.
  static Future<void> unregisterDevice(String fcmToken) async {
    await _send('DELETE', '/me/devices/${Uri.encodeComponent(fcmToken)}');
  }

  /// GET /api/me/notifications — kotak masuk.
  static Future<NotificationPage> getNotifications({
    bool unreadOnly = false,
  }) async {
    final query = unreadOnly ? '?unread=1' : '';
    final json = await _send('GET', '/me/notifications$query');
    final list = (json['data'] as List)
        .map((item) => AppNotification.fromJson(item as Map<String, dynamic>))
        .toList();
    return NotificationPage(
      items: list,
      unreadCount: json['unread_count'] as int,
    );
  }

  /// PATCH /api/me/notifications/{id}/read
  static Future<void> markAsRead(int notificationId) async {
    await _send('PATCH', '/me/notifications/$notificationId/read');
  }

  /// PATCH /api/me/notifications/read-all
  static Future<void> markAllAsRead() async {
    await _send('PATCH', '/me/notifications/read-all');
  }

  // ================================================================
  //  BAGIAN 3 — Chat ([Materi 10])
  // ================================================================

  /// GET /api/me/contacts?search= — daftar user yang bisa diajak chat.
  static Future<List<ChatUser>> getContacts({String search = ''}) async {
    final q = search.trim();
    final query = q.isEmpty ? '' : '?search=${Uri.encodeQueryComponent(q)}';
    final json = await _send('GET', '/me/contacts$query');
    return (json['data'] as List)
        .map((item) => ChatUser.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// GET /api/me/chats — daftar percakapan + total belum dibaca.
  static Future<ChatList> getChats() async {
    final json = await _send('GET', '/me/chats');
    final chats = (json['data'] as List)
        .map((item) => Conversation.fromJson(item as Map<String, dynamic>))
        .toList();
    return ChatList(
      chats: chats,
      totalUnread: (json['total_unread'] as num?)?.toInt() ?? 0,
    );
  }

  /// POST /api/me/chats — buka atau buat chat private dengan user lain.
  static Future<Conversation> openChat(int userId) async {
    final json = await _send('POST', '/me/chats', body: {'user_id': userId});
    return Conversation.fromJson(json['data'] as Map<String, dynamic>);
  }

  static Future<Conversation> createGroup(String title, List<int> ids) async {
    final json = await _send(
      'POST',
      '/me/chats/group',
      body: {'title': title, 'user_ids': ids},
    );
    return Conversation.fromJson(json['data'] as Map<String, dynamic>);
  }

  static Future<List<ChatUser>> getChatMembers(int chatId) async {
    final json = await _send('GET', '/me/chats/$chatId/members');
    return (json['data'] as List)
        .map((item) => ChatUser.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  static Future<void> setPresence(String session, bool active) async {
    await _send(
      'POST',
      '/me/presence',
      body: {'session': session, 'active': active},
    );
  }

  static Future<List<dynamic>> callIceServers() async =>
      (await _send('GET', '/me/calls/ice'))['data'] as List;
  static Future<Map<String, dynamic>?> incomingCall() async =>
      (await _send('GET', '/me/calls/incoming'))['data']
          as Map<String, dynamic>?;
  static Future<Map<String, dynamic>> startCall(int chatId, bool video) async =>
      (await _send(
        'POST',
        '/me/chats/$chatId/call',
        body: {'video': video},
      ))['data'];
  static Future<Map<String, dynamic>> pollCall(String id, int after) async =>
      (await _send('GET', '/me/calls/$id?after=$after'))['data'];
  static Future<Map<String, dynamic>> joinCall(String id) async =>
      (await _send('POST', '/me/calls/$id/join'))['data'];
  static Future<void> sendCallSignal(
    String id,
    int to,
    String join,
    String type,
    Map<String, dynamic> data,
  ) async {
    await _send(
      'POST',
      '/me/calls/$id/signal',
      body: {'to_id': to, 'to_join': join, 'type': type, 'data': data},
    );
  }

  static Future<void> leaveCall(String id) async {
    await _send('POST', '/me/calls/$id/leave');
  }

  /// GET /api/me/chats/{id}/messages — ambil pesan (polling / pesan lama).
  static Future<MessagePage> getMessages(
    int chatId, {
    int? afterId,
    int? beforeId,
    int? limit,
    String? since,
    String? search,
  }) async {
    final params = <String>[
      if (afterId != null) 'after_id=$afterId',
      if (beforeId != null) 'before_id=$beforeId',
      if (since != null) 'since=${Uri.encodeQueryComponent(since)}',
      if (search != null) 'search=${Uri.encodeQueryComponent(search)}',
      if (limit != null) 'limit=$limit',
    ];
    final query = params.isEmpty ? '' : '?${params.join('&')}';
    final json = await _send('GET', '/me/chats/$chatId/messages$query');
    return MessagePage(
      typing: json['typing'] == true,
      peer: json['peer'] is Map<String, dynamic>
          ? ChatUser.fromJson(json['peer'])
          : null,
      cursor: json['cursor_time'],
      changes: (json['changes'] as List? ?? [])
          .map((e) => ChatMessage.fromJson(e))
          .toList(),
      messages: (json['data'] as List)
          .map((item) => ChatMessage.fromJson(item as Map<String, dynamic>))
          .toList(),
      deliveredUpTo: (json['delivered_up_to'] as num?)?.toInt() ?? 0,
      readUpTo: (json['read_up_to'] as num?)?.toInt() ?? 0,
      hasMore: json['has_more'] as bool? ?? false,
    );
  }

  /// POST /api/me/chats/{id}/messages — kirim pesan (idempoten via client_id).
  static Future<ChatMessage> sendMessage(
    int chatId,
    String body, {
    required String clientId,
    int? replyId,
    String? filename,
    Uint8List? bytes,
  }) async {
    final json = await _send(
      'POST',
      '/me/chats/$chatId/messages',
      body: {
        'body': body,
        'client_id': clientId,
        'reply_id': replyId,
        if (bytes != null) ...{
          'filename': filename,
          'content': base64Encode(bytes),
        },
      },
    );
    return ChatMessage.fromJson(json['data'] as Map<String, dynamic>);
  }

  /// PATCH /api/me/chats/{id}/read — tandai semua pesan sudah dibaca.
  static Future<void> markChatRead(int chatId, {int? lastMessageId}) async {
    await _send(
      'PATCH',
      '/me/chats/$chatId/read',
      body: lastMessageId == null ? null : {'last_message_id': lastMessageId},
    );
  }

  static Future<void> typing(int id, bool active) async {
    await _send('POST', '/me/chats/$id/typing', body: {'active': active});
  }

  static Future<ChatMessage> change(
    ChatMessage m,
    Map<String, dynamic>? data,
  ) async {
    final result = await _send(
      data == null ? 'DELETE' : 'PATCH',
      '/me/chats/${m.conversationId}/messages/${m.id}',
      body: data,
    );
    return ChatMessage.fromJson(result['data']);
  }

  static Future<Uint8List> download(ChatMessage m) async {
    final response = await http
        .get(
          Uri.parse(
            '${ApiConfig.baseUrl}/me/chats/${m.conversationId}/messages/${m.id}/file',
          ),
          headers: await _headers(),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) throw ApiException('Gagal mengambil file');
    return response.bodyBytes;
  }
}
