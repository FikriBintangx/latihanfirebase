/// Status pengiriman pesan (untuk ikon centang ala WhatsApp).
enum MessageStatus { sending, failed, sent, delivered, read }

/// Model user untuk kontak & lawan bicara di fitur chat.
class ChatUser {
  final int id;
  final String name;
  final String email;
  final String? nim;
  final String? prodi;
  final String? role;
  final String? photoUrl;
  final DateTime? lastSeenAt;
  final bool isOnline;

  const ChatUser({
    required this.id,
    required this.name,
    required this.email,
    this.nim,
    this.prodi,
    this.role,
    this.photoUrl,
    this.lastSeenAt,
    this.isOnline = false,
  });

  String get displayName => name.trim().isNotEmpty ? name : email;

  factory ChatUser.fromJson(Map<String, dynamic> json) => ChatUser(
    id: (json['id'] as num).toInt(),
    name: json['name']?.toString() ?? '',
    email: json['email']?.toString() ?? '',
    nim: json['nim']?.toString(),
    prodi: json['prodi']?.toString(),
    role: json['role']?.toString(),
    photoUrl: json['photo_url']?.toString(),
    lastSeenAt: json['last_seen_at'] != null
        ? DateTime.tryParse(json['last_seen_at'].toString())?.toLocal()
        : null,
    isOnline: json['is_online'] as bool? ?? false,
  );
}

/// Model satu pesan chat.
class ChatMessage {
  final int? id;
  final int conversationId;
  final int senderId;
  final String? senderName;
  final String? senderPhotoUrl;
  final String body;
  final String? clientId;
  final DateTime createdAt;
  final bool isMine;

  /// Status lokal untuk optimistic UI (sending / failed).
  /// Jika null, status dihitung dari [id], `deliveredUpTo`, dan `readUpTo`.
  final MessageStatus? localStatus;

  final int? replyId;
  final String? quote;
  final String? filename;
  final bool edited;
  final bool deleted;
  final List<String> reactions;
  final String? myReaction;
  const ChatMessage({
    this.myReaction,
    this.reactions = const [],
    this.deleted = false,
    this.edited = false,
    this.filename,
    this.quote,
    this.replyId,
    this.id,
    required this.conversationId,
    required this.senderId,
    this.senderName,
    this.senderPhotoUrl,
    required this.body,
    this.clientId,
    required this.createdAt,
    this.isMine = false,
    this.localStatus,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    myReaction: json['my_reaction'] as String?,
    reactions: (json['reactions'] as List? ?? []).cast<String>(),
    deleted: json['deleted'] == true,
    edited: json['edited'] == true,
    filename: json['filename'] as String?,
    quote: json['quote'] as String?,
    replyId: json['reply_id'] as int?,
    id: (json['id'] as num?)?.toInt(),
    conversationId: (json['conversation_id'] as num).toInt(),
    senderId: (json['sender_id'] as num).toInt(),
    senderName: json['sender_name']?.toString(),
    senderPhotoUrl: json['sender_photo_url']?.toString(),
    body: json['body']?.toString() ?? '',
    clientId: json['client_id']?.toString(),
    createdAt:
        DateTime.tryParse(json['created_at']?.toString() ?? '') ??
        DateTime.now(),
    isMine: json['is_mine'] as bool? ?? false,
  );

  /// Membuat salinan pesan dengan status lokal baru (mis. failed / sending).
  ChatMessage copyWith({
    int? id,
    MessageStatus? localStatus,
    bool clearLocalStatus = false,
  }) => ChatMessage(
    id: id ?? this.id,
    conversationId: conversationId,
    senderId: senderId,
    senderName: senderName,
    senderPhotoUrl: senderPhotoUrl,
    replyId: replyId,
    quote: quote,
    filename: filename,
    edited: edited,
    deleted: deleted,
    reactions: reactions,
    myReaction: myReaction,
    body: body,
    clientId: clientId,
    createdAt: createdAt,
    isMine: isMine,
    localStatus: clearLocalStatus ? null : (localStatus ?? this.localStatus),
  );

  /// Menghitung status centang berdasarkan batas delivered/read dari server.
  MessageStatus statusWith({
    required int deliveredUpTo,
    required int readUpTo,
  }) {
    if (localStatus != null) return localStatus!;
    if (id == null) return MessageStatus.sending;
    if (readUpTo >= id!) return MessageStatus.read;
    if (deliveredUpTo >= id!) return MessageStatus.delivered;
    return MessageStatus.sent;
  }
}

/// Model satu ruang percakapan (item daftar chat).
class Conversation {
  final int id;
  final String type;
  final String title;
  final int memberCount;
  final ChatUser? peer;
  final ChatMessage? lastMessage;
  final int unreadCount;
  final int deliveredUpTo;
  final int readUpTo;

  const Conversation({
    required this.id,
    required this.type,
    required this.title,
    this.memberCount = 2,
    this.peer,
    this.lastMessage,
    this.unreadCount = 0,
    this.deliveredUpTo = 0,
    this.readUpTo = 0,
  });

  String get displayTitle =>
      title.trim().isNotEmpty ? title : (peer?.displayName ?? 'Chat');

  bool matchesQuery(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return displayTitle.toLowerCase().contains(q) ||
        (peer?.email.toLowerCase().contains(q) ?? false) ||
        (peer?.nim?.toLowerCase().contains(q) ?? false) ||
        (lastMessage?.body.toLowerCase().contains(q) ?? false);
  }

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: (json['id'] as num).toInt(),
    type: json['type']?.toString() ?? 'private',
    title: json['title']?.toString() ?? '',
    memberCount: (json['member_count'] as num?)?.toInt() ?? 2,
    peer: json['peer'] is Map<String, dynamic>
        ? ChatUser.fromJson(json['peer'] as Map<String, dynamic>)
        : null,
    lastMessage: json['last_message'] is Map<String, dynamic>
        ? ChatMessage.fromJson(json['last_message'] as Map<String, dynamic>)
        : null,
    unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
    deliveredUpTo: (json['delivered_up_to'] as num?)?.toInt() ?? 0,
    readUpTo: (json['read_up_to'] as num?)?.toInt() ?? 0,
  );
}

/// Hasil GET /api/me/chats.
class ChatList {
  final List<Conversation> chats;
  final int totalUnread;

  const ChatList({required this.chats, required this.totalUnread});
}

/// Hasil GET /api/me/chats/{id}/messages.
class MessagePage {
  final List<ChatMessage> messages;
  final ChatUser? peer;
  final int deliveredUpTo;
  final int readUpTo;
  final bool hasMore;

  final bool typing;
  final String? cursor;
  final List<ChatMessage> changes;
  const MessagePage({
    this.typing = false,
    this.cursor,
    this.changes = const [],
    required this.messages,
    this.peer,
    required this.deliveredUpTo,
    required this.readUpTo,
    required this.hasMore,
  });
}
