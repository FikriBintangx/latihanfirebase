import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/screens/contacts_screen.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/utils/chat_format.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

/// Daftar pesan langsung ala Discord dengan pencarian lokal & refresh otomatis.
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  late Future<ChatList> _future;
  StreamSubscription? _msgSub;
  Timer? _presenceTimer;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getChats();
    _presenceTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refresh();
      }
    });
    _msgSub = NotificationService.onForegroundMessage.listen((msg) {
      final type = msg.data['type'];
      if (type == 'chat' || type == 'chat_read') {
        _refresh();
      }
    });
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _presenceTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted || _refreshing) return;
    _refreshing = true;
    final next = ApiService.getChats();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _openRoom(Conversation chat) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen(
          chatId: chat.id,
          title: chat.displayTitle,
          peer: chat.peer,
          isGroup: chat.type == 'group',
          memberCount: chat.memberCount,
        ),
      ),
    );
    _refresh();
  }

  Future<void> _openContacts() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ContactsScreen()),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: c.ink, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Cari nama atau pesan...',
                  hintStyle: TextStyle(color: c.faint),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
              )
            : const Text('Pesan'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Tutup pencarian' : 'Cari chat',
            icon: Icon(
              _searching ? Icons.close_rounded : Icons.search_rounded,
              color: c.muted,
            ),
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openContacts,
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        tooltip: 'Chat baru',
        child: const Icon(Icons.chat_rounded),
      ),
      body: FutureBuilder<ChatList>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return Center(
              child: CupertinoActivityIndicator(radius: 13, color: c.faint),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 42, color: c.danger),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.error.toString(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }

          final query = _searchCtrl.text;
          final chats = (snapshot.data?.chats ?? [])
              .where((ch) => ch.matchesQuery(query))
              .toList();

          if (chats.isEmpty) {
            return RefreshIndicator(
              color: c.accent,
              backgroundColor: c.surface,
              onRefresh: _refresh,
              child: ListView(
                children: [
                  SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
                  Icon(
                    query.trim().isEmpty
                        ? Icons.forum_outlined
                        : Icons.search_off_rounded,
                    size: 52,
                    color: c.faint,
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      query.trim().isEmpty
                          ? 'Belum ada percakapan'
                          : 'Tidak ada chat yang cocok',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.muted,
                      ),
                    ),
                  ),
                  if (query.trim().isEmpty) ...[
                    const SizedBox(height: 6),
                    Center(
                      child: Text(
                        'Tekan tombol chat di kanan bawah untuk memulai',
                        style: TextStyle(fontSize: 13, color: c.faint),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }

          return RefreshIndicator(
            color: c.accent,
            backgroundColor: c.surface,
            onRefresh: _refresh,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
              itemCount: chats.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'PERCAKAPAN',
                            style: TextStyle(
                              color: c.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .4,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _openContacts,
                          tooltip: 'Pesan langsung baru',
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                  );
                }
                final chat = chats[index - 1];
                return _ChatTile(chat: chat, onTap: () => _openRoom(chat));
              },
            ),
          );
        },
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  final Conversation chat;
  final VoidCallback onTap;

  const _ChatTile({required this.chat, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final last = chat.lastMessage;
    final unread = chat.unreadCount;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            if (chat.type == 'group')
              CircleAvatar(
                radius: 22,
                backgroundColor: c.accentSoft,
                child: Icon(Icons.group, color: c.accent),
              )
            else
              ChatAvatar(
                name: chat.displayTitle,
                photoUrl: chat.peer?.photoUrl,
                radius: 22,
                showOnlineDot: chat.peer != null,
                isOnline: chat.peer?.isOnline ?? false,
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          chat.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ),
                      if (last != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          ChatFormat.chatListTime(last.createdAt),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: unread > 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: unread > 0 ? c.accent : c.faint,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (last != null && last.isMine) ...[
                        StatusTick(
                          status: last.statusWith(
                            deliveredUpTo: chat.deliveredUpTo,
                            readUpTo: chat.readUpTo,
                          ),
                          size: 15,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          last?.body ??
                              (chat.type == 'group'
                                  ? '${chat.memberCount} anggota · Mulai obrolan'
                                  : 'Belum ada pesan'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: unread > 0 ? c.ink : c.muted,
                            fontWeight: unread > 0
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (unread > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.danger,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$unread',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
