import 'chat_attachment.dart';

import 'package:flutter/material.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/utils/chat_format.dart';

/// Avatar lingkaran dengan inisial atau foto + titik status online opsional.
class ChatAvatar extends StatelessWidget {
  final String name;
  final String? photoUrl;
  final double radius;
  final bool showOnlineDot;
  final bool isOnline;

  const ChatAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 22,
    this.showOnlineDot = false,
    this.isOnline = false,
  });

  static const _palette = [
    Color(0xFF5865F2),
    Color(0xFF0B6CF2),
    Color(0xFF00897B),
    Color(0xFF7B1FA2),
    Color(0xFFE65100),
    Color(0xFF2E7D32),
    Color(0xFFC2185B),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '?';
    final bg = _palette[trimmed.hashCode.abs() % _palette.length];
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;

    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      foregroundImage: hasPhoto ? NetworkImage(photoUrl!) : null,
      onForegroundImageError: hasPhoto ? (_, _) {} : null,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.78,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );

    if (!showOnlineDot) return avatar;

    final dotSize = (radius * 0.54).clamp(10.0, 14.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: isOnline ? c.success : c.faint,
              shape: BoxShape.circle,
              border: Border.all(color: c.surface, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// Ikon status centang pesan (sending / failed / sent / delivered / read).
class StatusTick extends StatelessWidget {
  final MessageStatus status;
  final double size;

  const StatusTick({super.key, required this.status, this.size = 15});

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return switch (status) {
      MessageStatus.sending => Icon(
        Icons.schedule_rounded,
        size: size - 1,
        color: c.faint,
      ),
      MessageStatus.failed => Icon(
        Icons.error_outline_rounded,
        size: size,
        color: c.danger,
      ),
      MessageStatus.sent => Icon(
        Icons.done_rounded,
        size: size,
        color: c.muted,
      ),
      MessageStatus.delivered => Icon(
        Icons.done_all_rounded,
        size: size,
        color: c.muted,
      ),
      MessageStatus.read => Icon(
        Icons.done_all_rounded,
        size: size,
        color: const Color(0xFF34B7F1),
      ),
    };
  }
}

/// Pemisah tanggal seperti timeline Discord.
class DateChip extends StatelessWidget {
  final DateTime date;
  const DateChip({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: c.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              ChatFormat.dateSeparator(date),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.muted,
              ),
            ),
          ),
          Expanded(child: Divider(color: c.border)),
        ],
      ),
    );
  }
}

/// Hanya kelompokkan pesan berurutan dari pengirim yang sama.
bool startsMessageGroup(ChatMessage current, ChatMessage? previous) {
  if (previous == null) return true;
  if (current.isMine != previous.isMine ||
      (!current.isMine && current.senderId != previous.senderId) ||
      !ChatFormat.isSameDay(current.createdAt, previous.createdAt) ||
      current.quote != null ||
      previous.deleted ||
      current.deleted) {
    return true;
  }
  final elapsed = current.createdAt.difference(previous.createdAt);
  return elapsed.isNegative || elapsed >= const Duration(minutes: 5);
}

/// Pesan Discord: avatar dan nama di kiri; tidak ada gelembung biru.
class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final MessageStatus? status;
  final VoidCallback? onRetry;
  final bool showHeader;
  final String? authorName;
  final String? authorPhoto;
  final VoidCallback? onReactionTap;

  const MessageBubble({
    super.key,
    required this.message,
    this.status,
    this.onRetry,
    this.showHeader = true,
    this.authorName,
    this.authorPhoto,
    this.onReactionTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final name =
        authorName ??
        message.senderName ??
        (message.isMine ? 'Kamu' : 'Pengguna');
    final failed = status == MessageStatus.failed;
    final counts = <String, int>{};
    for (final reaction in message.reactions) {
      counts.update(reaction, (n) => n + 1, ifAbsent: () => 1);
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(16, showHeader ? 22 : 6, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: showHeader
                ? ChatAvatar(
                    name: name,
                    photoUrl: authorPhoto ?? message.senderPhotoUrl,
                    radius: 19,
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showHeader) ...[
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      Text(
                        ChatFormat.time(message.createdAt),
                        style: TextStyle(fontSize: 11, color: c.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                ],
                if (message.quote != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.fromLTRB(9, 5, 10, 5),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: c.faint, width: 2),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.reply_rounded, size: 14, color: c.muted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            message.quote!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (message.filename != null && message.id != null)
                  ChatAttachment(message, key: ValueKey(message.id))
                else
                  Text(
                    message.body,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.43,
                      color: message.deleted ? c.muted : c.ink,
                      fontStyle: message.deleted ? FontStyle.italic : null,
                    ),
                  ),
                if (counts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final entry in counts.entries)
                          Semantics(
                            button: onReactionTap != null,
                            label: 'Reaksi ${entry.key}, ${entry.value}',
                            child: InkWell(
                              onTap: onReactionTap,
                              borderRadius: BorderRadius.circular(7),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: message.myReaction == entry.key
                                      ? c.accentSoft
                                      : c.surfaceAlt,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: message.myReaction == entry.key
                                        ? c.accent
                                        : Colors.transparent,
                                  ),
                                ),
                                child: Text(
                                  '${entry.key}  ${entry.value}',
                                  style: TextStyle(fontSize: 12, color: c.ink),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (message.edited || message.isMine && status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Wrap(
                      spacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (message.edited)
                          Text(
                            '(diedit)',
                            style: TextStyle(fontSize: 11, color: c.muted),
                          ),
                        if (message.isMine && status != null)
                          StatusTick(status: status!, size: 13),
                        if (failed && onRetry != null)
                          TextButton(
                            onPressed: onRetry,
                            style: TextButton.styleFrom(
                              foregroundColor: c.danger,
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Kirim ulang'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
