import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/utils/chat_format.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

/// Ruang chat dengan optimistic UI, centang status, pagination, polling 5s,
/// dan sinkronisasi real-time lewat FCM foreground push.
class ChatRoomScreen extends StatefulWidget {
  final int chatId;
  final String title;
  final ChatUser? peer;

  const ChatRoomScreen({
    super.key,
    required this.chatId,
    required this.title,
    this.peer,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _textCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<ChatMessage> _messages = [];
  int _deliveredUpTo = 0;
  int _readUpTo = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingOlder = false;
  String? _error;

  Timer? _pollTimer;
  StreamSubscription? _msgSub;
  int _localCounter = 0;

  @override
  void initState() {
    super.initState();
    NotificationService.activeChatId = widget.chatId;
    _scrollCtrl.addListener(_onScroll);
    _loadInitial();

    // Cadangan real-time: polling setiap 5 detik
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) => _fetchNew());

    // Push FCM foreground: langsung ambil pesan baru / perbarui centang biru
    _msgSub = NotificationService.onForegroundMessage.listen((msg) {
      final type = msg.data['type'];
      final cid = int.tryParse(msg.data['chat_id']?.toString() ?? '');
      if (cid != widget.chatId) return;

      if (type == 'chat') {
        _fetchNew();
      } else if (type == 'chat_read') {
        final readId =
            int.tryParse(msg.data['last_read_message_id']?.toString() ?? '') ??
                0;
        if (mounted && readId > _readUpTo) {
          setState(() => _readUpTo = readId);
        }
      }
    });
  }

  @override
  void dispose() {
    if (NotificationService.activeChatId == widget.chatId) {
      NotificationService.activeChatId = null;
    }
    _pollTimer?.cancel();
    _msgSub?.cancel();
    _scrollCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  int? get _lastServerId {
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].id != null) return _messages[i].id;
    }
    return null;
  }

  int? get _firstServerId {
    for (int i = 0; i < _messages.length; i++) {
      if (_messages[i].id != null) return _messages[i].id;
    }
    return null;
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ApiService.getMessages(widget.chatId);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(page.messages);
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        _hasMore = page.hasMore;
        _loading = false;
      });
      _markRead();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _fetchNew() async {
    if (_loading) return;
    try {
      final afterId = _lastServerId ?? 0;
      final page = await ApiService.getMessages(widget.chatId, afterId: afterId);
      if (!mounted) return;
      bool changed = false;
      if (page.deliveredUpTo > _deliveredUpTo || page.readUpTo > _readUpTo) {
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        changed = true;
      }
      if (page.messages.isNotEmpty) {
        final existingIds = _messages.map((m) => m.id).whereType<int>().toSet();
        final existingClients =
            _messages.map((m) => m.clientId).whereType<String>().toSet();
        for (final msg in page.messages) {
          if (msg.id != null && existingIds.contains(msg.id)) continue;
          if (msg.clientId != null && existingClients.contains(msg.clientId)) {
            final idx =
                _messages.indexWhere((m) => m.clientId == msg.clientId);
            if (idx != -1) _messages[idx] = msg;
          } else {
            _messages.add(msg);
          }
          changed = true;
        }
        _markRead();
      }
      if (changed) setState(() {});
    } catch (e) {
      // Polling gagal → diam-diam, dicoba lagi 5 detik kemudian
      debugPrint('[CHAT] Polling error: $e');
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMore) return;
    final beforeId = _firstServerId;
    if (beforeId == null) return;
    setState(() => _loadingOlder = true);
    try {
      final page =
          await ApiService.getMessages(widget.chatId, beforeId: beforeId);
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, page.messages);
        _hasMore = page.hasMore;
      });
    } catch (e) {
      debugPrint('[CHAT] Load older error: $e');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    // ListView terbalik: maxScrollExtent adalah bagian paling atas (pesan lama)
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 120) {
      _loadOlder();
    }
  }

  Future<void> _markRead() async {
    final lastId = _lastServerId;
    if (lastId == null) return;
    try {
      await ApiService.markChatRead(widget.chatId, lastMessageId: lastId);
    } catch (e) {
      debugPrint('[CHAT] markRead error: $e');
    }
  }

  Future<void> _sendText() async {
    final body = _textCtrl.text.trim();
    if (body.isEmpty) return;
    _textCtrl.clear();

    final clientId =
        '${DateTime.now().millisecondsSinceEpoch}-${++_localCounter}';
    final temp = ChatMessage(
      conversationId: widget.chatId,
      senderId: -1,
      body: body,
      clientId: clientId,
      createdAt: DateTime.now(),
      isMine: true,
      localStatus: MessageStatus.sending,
    );

    setState(() => _messages.add(temp));
    await _deliverMessage(temp);
  }

  Future<void> _deliverMessage(ChatMessage temp) async {
    try {
      final sent = await ApiService.sendMessage(
        widget.chatId,
        temp.body,
        clientId: temp.clientId!,
      );
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere((m) => m.clientId == temp.clientId);
        if (idx != -1) _messages[idx] = sent;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere((m) => m.clientId == temp.clientId);
        if (idx != -1) {
          _messages[idx] = temp.copyWith(localStatus: MessageStatus.failed);
        }
      });
    }
  }

  Future<void> _retryMessage(ChatMessage msg) async {
    setState(() {
      final idx = _messages.indexWhere((m) => m.clientId == msg.clientId);
      if (idx != -1) {
        _messages[idx] = msg.copyWith(localStatus: MessageStatus.sending);
      }
    });
    await _deliverMessage(msg);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final statusText = widget.peer != null
        ? ChatFormat.lastSeen(
            widget.peer!.lastSeenAt,
            isOnline: widget.peer!.isOnline,
          )
        : null;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            ChatAvatar(
              name: widget.title,
              photoUrl: widget.peer?.photoUrl,
              radius: 18,
              showOnlineDot: widget.peer != null,
              isOnline: widget.peer?.isOnline ?? false,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16),
                  ),
                  if (statusText != null)
                    Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: (widget.peer?.isOnline ?? false)
                            ? c.success
                            : c.muted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _buildBody(),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final c = context.dc;
    if (_loading) {
      return Center(
        child: CupertinoActivityIndicator(radius: 13, color: c.faint),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 42, color: c.danger),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _loadInitial,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return Center(
        child: Text(
          'Belum ada pesan. Mulai obrolan!',
          style: TextStyle(color: c.muted),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: _messages.length + (_loadingOlder ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: CupertinoActivityIndicator(radius: 10, color: c.faint),
            ),
          );
        }
        // Index 0 = pesan terbaru (karena reverse: true)
        final msgIdx = _messages.length - 1 - index;
        final msg = _messages[msgIdx];
        final showDate = msgIdx == 0 ||
            !ChatFormat.isSameDay(
              _messages[msgIdx - 1].createdAt,
              msg.createdAt,
            );
        final status = msg.isMine
            ? msg.statusWith(
                deliveredUpTo: _deliveredUpTo,
                readUpTo: _readUpTo,
              )
            : null;

        return Column(
          children: [
            if (showDate) DateChip(date: msg.createdAt),
            MessageBubble(
              message: msg,
              status: status,
              onRetry: status == MessageStatus.failed
                  ? () => _retryMessage(msg)
                  : null,
            ),
          ],
        );
      },
    );
  }

  Widget _buildInputBar() {
    final c = context.dc;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textCtrl,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 4,
                onSubmitted: (_) => _sendText(),
                decoration: InputDecoration(
                  hintText: 'Ketik pesan...',
                  filled: true,
                  fillColor: c.surfaceAlt,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                onPressed: _sendText,
                style: IconButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.send_rounded, size: 20),
                tooltip: 'Kirim',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
