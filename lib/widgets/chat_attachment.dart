import 'dart:io';

import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api_service.dart';
import '../models/chat.dart';
import '../theme/app_theme.dart';

class ChatAttachment extends StatefulWidget {
  final ChatMessage message;
  const ChatAttachment(this.message, {super.key});
  @override
  State<ChatAttachment> createState() => _ChatAttachmentState();
}

class _ChatAttachmentState extends State<ChatAttachment> {
  AudioPlayer? player;
  bool busy = false;
  File? cached;

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  Future<void> open(String ext) async {
    setState(() => busy = true);
    try {
      final m = widget.message;
      if (cached == null || !await cached!.exists()) {
        final bytes = await ApiService.download(m);
        final dir = await getTemporaryDirectory();
        cached = await File('${dir.path}/chat-${m.conversationId}-${m.id}.$ext')
            .writeAsBytes(bytes);
      }
      if (!mounted) return;
      if (ext == 'm4a') {
        if (player == null) {
          player = AudioPlayer();
          player!.onPlayerStateChanged.listen((_) {
            if (mounted) setState(() {});
          });
        }
        final p = player!;
        if (p.state == PlayerState.playing) {
          await p.pause();
        } else if (p.state == PlayerState.paused) {
          await p.resume();
        } else {
          await p.play(DeviceFileSource(cached!.path));
        }
      } else if (['jpg', 'jpeg', 'png', 'webp'].contains(ext)) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    child: Image.file(
                      cached!,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Foto rusak',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: CloseButton(
                    color: Colors.white,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final result = await OpenFilex.open(cached!.path);
        if (result.type != ResultType.done) throw Exception();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'File gagal dibuka. Periksa koneksi atau aplikasi pembuka file.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.message.filename!;
    final ext = name.split('.').last.toLowerCase();
    final voice = ext == 'm4a';
    final playing = player?.state == PlayerState.playing;
    final c = context.dc;
    return Material(
      color: c.bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: busy ? null : () => open(ext),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  voice
                      ? (playing
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill)
                      : ['jpg', 'jpeg', 'png', 'webp'].contains(ext)
                      ? Icons.image_outlined
                      : Icons.insert_drive_file_outlined,
                  size: 30,
                  color: voice ? c.accent : c.muted,
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      voice
                          ? (playing ? 'Jeda pesan suara' : 'Pesan suara')
                          : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      voice
                          ? (playing ? 'Sedang diputar' : 'Ketuk untuk memutar')
                          : 'Ketuk untuk membuka',
                      style: TextStyle(fontSize: 11, color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
