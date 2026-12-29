import 'package:flutter/material.dart';

import '../api/api_service.dart';
import '../models/chat.dart';
import '../widgets/chat_widgets.dart';

class ChatSearch extends StatefulWidget {
  final int chatId;
  const ChatSearch(this.chatId, {super.key});
  @override
  State<ChatSearch> createState() => _ChatSearchState();
}

class _ChatSearchState extends State<ChatSearch> {
  final input = TextEditingController();
  final results = <ChatMessage>[];
  String query = '';
  bool busy = false, more = false, failed = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> search({bool older = false}) async {
    if (busy) return;
    setState(() {
      if (!older) {
        query = input.text.trim();
        results.clear();
        more = false;
      }
      busy = query.isNotEmpty;
      failed = false;
    });
    if (!busy) return;
    try {
      final page = await ApiService.getMessages(
        widget.chatId,
        search: query,
        beforeId: older ? results.last.id : null,
      );
      results.addAll(page.messages.reversed);
      more = page.hasMore;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TextField(
        controller: input,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => search(),
        decoration: const InputDecoration(
          hintText: 'Cari pesan atau nama file',
        ),
      ),
      actions: [
        IconButton(
          onPressed: busy ? null : () => search(),
          icon: const Icon(Icons.search),
        ),
      ],
    ),
    body: ListView.builder(
      itemCount: results.length + 1,
      itemBuilder: (_, i) {
        if (i == results.length) {
          return Center(
            child: busy
                ? const LinearProgressIndicator()
                : failed
                ? TextButton(
                    onPressed: () => search(older: results.isNotEmpty),
                    child: const Text('Gagal mencari. Coba lagi'),
                  )
                : more
                ? TextButton(
                    onPressed: () => search(older: true),
                    child: const Text('Hasil sebelumnya'),
                  )
                : Text(
                    query.isNotEmpty && results.isEmpty
                        ? 'Pesan tidak ditemukan'
                        : '',
                  ),
          );
        }
        final m = results[i];
        return Column(
          children: [
            DateChip(date: m.createdAt),
            MessageBubble(message: m),
          ],
        );
      },
    ),
  );
}
