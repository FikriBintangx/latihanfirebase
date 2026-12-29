import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/chat.dart';
import '../theme/app_theme.dart';
import 'voice_waveform.dart';

Future<String?> showMessageContextMenu(
  BuildContext context,
  ChatMessage message,
) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup pilihan pesan',
    barrierColor: Colors.black.withValues(alpha: .20),
    transitionDuration: const Duration(milliseconds: 190),
    pageBuilder: (ctx, _, _) => MessageContextMenu(message: message),
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: anim,
      child: ScaleTransition(
        scale: Tween<double>(
          begin: .96,
          end: 1,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class MessageContextMenu extends StatelessWidget {
  final ChatMessage message;
  const MessageContextMenu({super.key, required this.message});
  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final bg = context.isDark
        ? const Color(0xEE303238)
        : const Color(0xF5FFFFFF);
    final voice = message.filename?.toLowerCase().endsWith('.m4a') == true;
    final key = VoiceWaveCache.key(message.conversationId, message.id);
    void choose(String value) => Navigator.pop(context, value);
    Widget panel(Widget child, {double radius = 18}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Material(color: bg, child: child),
    );
    Widget option(
      String title,
      IconData icon,
      String action, {
      bool danger = false,
    }) => InkWell(
      onTap: () => choose(action),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  color: danger ? c.danger : c.ink,
                ),
              ),
            ),
            Icon(icon, color: danger ? c.danger : c.ink, size: 21),
          ],
        ),
      ),
    );
    final options = <Widget>[
      option('Balas', Icons.reply_rounded, 'reply'),
      if (voice) option('Simpan audio', Icons.save_alt_rounded, 'save-audio'),
      if (message.filename == null) option('Salin', Icons.copy_rounded, 'copy'),
      if (message.isMine && message.filename == null)
        option('Edit pesan', Icons.edit_outlined, 'edit'),
      if (message.isMine)
        option(
          'Hapus untuk semua',
          Icons.delete_outline,
          'delete',
          danger: true,
        ),
    ];
    return Stack(
      children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(context),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: message.isMine
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: Column(
                  crossAxisAlignment: message.isMine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    panel(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final e in ['❤️', '👍', '😂', '😭'])
                            IconButton(
                              tooltip: 'Reaksi $e',
                              onPressed: () => choose(e),
                              style: IconButton.styleFrom(
                                backgroundColor: e == message.myReaction
                                    ? c.accentSoft
                                    : Colors.transparent,
                                minimumSize: const Size(53, 53),
                              ),
                              icon: Text(
                                e,
                                style: const TextStyle(fontSize: 25),
                              ),
                            ),
                        ],
                      ),
                      radius: 30,
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Material(
                        color: message.isMine
                            ? const Color(0xFF2585ED)
                            : c.surfaceAlt,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: voice
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_circle_fill,
                                      size: 29,
                                      color: message.isMine
                                          ? Colors.white
                                          : c.accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: VoiceWaveform(
                                        samples: VoiceWaveCache.samples(key),
                                        activeColor: Colors.white,
                                        idleColor:
                                            (message.isMine
                                                    ? Colors.white
                                                    : c.ink)
                                                .withValues(alpha: .55),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      VoiceWaveCache.duration(key) == null
                                          ? 'VN'
                                          : voiceDuration(
                                              VoiceWaveCache.duration(key)!,
                                            ),
                                      style: TextStyle(
                                        color: message.isMine
                                            ? Colors.white
                                            : c.ink,
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  message.filename ?? message.body,
                                  maxLines: 6,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.4,
                                    color: message.isMine
                                        ? Colors.white
                                        : c.ink,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 270,
                      child: panel(
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < options.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: .7,
                                  color: c.border,
                                ),
                              options[i],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
