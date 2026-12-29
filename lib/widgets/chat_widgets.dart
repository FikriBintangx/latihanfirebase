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
      backgroundColor: hasPhoto ? c.surfaceAlt : bg.withValues(alpha: 0.18),
      backgroundImage: hasPhoto ? NetworkImage(photoUrl!) : null,
      child: hasPhoto
          ? null
          : Text(
              initial,
              style: TextStyle(
                fontSize: radius * 0.78,
                fontWeight: FontWeight.w800,
                color: bg,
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

/// Chip pemisah tanggal di tengah ruang chat.
class DateChip extends StatelessWidget {
  final DateTime date;
  const DateChip({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: c.surfaceAlt,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.border),
          ),
          child: Text(
            ChatFormat.dateSeparator(date),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Gelembung pesan chat.
class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final MessageStatus? status;
  final VoidCallback? onRetry;

  const MessageBubble({
    super.key,
    required this.message,
    this.status,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final isMine = message.isMine;
    final isFailed = status == MessageStatus.failed;
    final bubbleColor = isMine
        ? (context.isDark ? const Color(0xFF1F3B6E) : const Color(0xFFE7F0FF))
        : c.surface;
    final borderColor = isMine
        ? (context.isDark ? const Color(0xFF2D5599) : const Color(0xFFBDD4FF))
        : c.border;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Row(
        mainAxisAlignment: isMine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (isMine && isFailed && onRetry != null) ...[
            IconButton(
              tooltip: 'Kirim ulang',
              onPressed: onRetry,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(Icons.refresh_rounded, size: 18, color: c.danger),
            ),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.76,
            ),
            child: GestureDetector(
              onTap: isFailed ? onRetry : null,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                decoration: BoxDecoration(
                  color: bubbleColor,
                  border: Border.all(
                    color: isFailed
                        ? c.danger.withValues(alpha: 0.6)
                        : borderColor,
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isMine ? 16 : 4),
                    bottomRight: Radius.circular(isMine ? 4 : 16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message.quote != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: c.accent.withValues(alpha: 0.09),
                          border: Border(
                            left: BorderSide(color: c.accent, width: 3),
                          ),
                        ),
                        child: Text(
                          message.quote!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ),
                    if (message.filename != null && message.id != null)
                      ChatAttachment(message, key: ValueKey(message.id))
                    else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          message.body,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.35,
                            color: message.deleted ? c.muted : c.ink,
                            fontStyle: message.deleted
                                ? FontStyle.italic
                                : null,
                          ),
                        ),
                      ),
                    if (message.reactions.isNotEmpty)
                      Text(message.reactions.join(' ')),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${message.edited ? "diedit · " : ""}${ChatFormat.time(message.createdAt)}',
                          style: TextStyle(fontSize: 11, color: c.muted),
                        ),
                        if (isMine && status != null) ...[
                          const SizedBox(width: 4),
                          StatusTick(status: status!, size: 14),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
