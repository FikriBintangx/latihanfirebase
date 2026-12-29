import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

/// Layar pilih kontak untuk memulai chat baru.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  Timer? _presenceTimer;
  late Future<List<ChatUser>> _future;
  bool _opening = false;
  bool _group = false;
  final _groupTitle = TextEditingController();
  final _selected = <int, ChatUser>{};

  @override
  void initState() {
    super.initState();
    _future = ApiService.getContacts();
    _presenceTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          !_opening &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        setState(
          () => _future = ApiService.getContacts(search: _searchCtrl.text),
        );
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _presenceTimer?.cancel();
    _searchCtrl.dispose();
    _groupTitle.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _future = ApiService.getContacts(search: value));
    });
  }

  Future<void> _startChat(ChatUser user) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final conv = await ApiService.openChat(user.id);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatRoomScreen(
            chatId: conv.id,
            title: conv.displayTitle,
            peer: conv.peer ?? user,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _createGroup() async {
    if (_opening || _groupTitle.text.trim().isEmpty || _selected.length < 2) {
      return;
    }
    setState(() => _opening = true);
    try {
      final conv = await ApiService.createGroup(
        _groupTitle.text.trim(),
        _selected.keys.toList(),
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatRoomScreen(
            chatId: conv.id,
            title: conv.displayTitle,
            isGroup: true,
            memberCount: conv.memberCount,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _toggleMember(ChatUser user) {
    if (_opening) return;
    setState(() {
      if (_selected.containsKey(user.id)) {
        _selected.remove(user.id);
      } else if (_selected.length < 49) {
        _selected[user.id] = user;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(
        title: Text(_group ? 'Grup baru' : 'Pilih Kontak'),
        actions: [
          TextButton.icon(
            onPressed: _opening
                ? null
                : () => setState(() {
                    _group = !_group;
                    _selected.clear();
                  }),
            icon: Icon(
              _group ? Icons.person_outline : Icons.group_add_outlined,
            ),
            label: Text(_group ? 'Pribadi' : 'Grup baru'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_group) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _groupTitle,
                maxLength: 100,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Nama grup'),
              ),
            ),
            if (_selected.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final user in _selected.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: InputChip(
                          label: Text(user.displayName),
                          onDeleted: _opening
                              ? null
                              : () => _toggleMember(user),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_selected.length} dipilih · Minimal 2 kontak',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Cari nama, email, atau NIM...',
                prefixIcon: Icon(Icons.search_rounded, color: c.faint),
                filled: true,
                fillColor: c.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.border),
                ),
              ),
            ),
          ),
          if (_opening) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: FutureBuilder<List<ChatUser>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return Center(
                    child: CupertinoActivityIndicator(
                      radius: 13,
                      color: c.faint,
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 42,
                            color: c.danger,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            snapshot.error.toString(),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: c.muted),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => setState(
                              () => _future = ApiService.getContacts(
                                search: _searchCtrl.text,
                              ),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Coba lagi'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final users = snapshot.data ?? [];
                if (users.isEmpty) {
                  return Center(
                    child: Text(
                      'Tidak ada kontak ditemukan',
                      style: TextStyle(color: c.muted),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: users.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, indent: 74, color: c.border),
                  itemBuilder: (context, index) {
                    final u = users[index];
                    final subtitle = [
                      if (u.nim != null && u.nim!.isNotEmpty) u.nim!,
                      if (u.prodi != null && u.prodi!.isNotEmpty) u.prodi!,
                      if ((u.nim == null || u.nim!.isEmpty) &&
                          (u.prodi == null || u.prodi!.isEmpty))
                        u.email,
                    ].join(' • ');

                    return ListTile(
                      onTap: () => _group ? _toggleMember(u) : _startChat(u),
                      trailing: _group
                          ? Checkbox(
                              value: _selected.containsKey(u.id),
                              onChanged: (_) => _toggleMember(u),
                            )
                          : null,
                      leading: ChatAvatar(
                        name: u.displayName,
                        photoUrl: u.photoUrl,
                        radius: 22,
                        showOnlineDot: true,
                        isOnline: u.isOnline,
                      ),
                      title: Text(
                        u.displayName,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      subtitle: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: c.muted),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: _group
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed:
                      !_opening &&
                          _selected.length >= 2 &&
                          _groupTitle.text.trim().isNotEmpty
                      ? _createGroup
                      : null,
                  child: Text('Buat grup (${_selected.length + 1} anggota)'),
                ),
              ),
            )
          : null,
    );
  }
}
