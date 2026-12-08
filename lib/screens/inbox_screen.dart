import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/notification_detail_screen.dart';
import 'package:login_firebase/theme/app_theme.dart';

/// Kotak Masuk → GET /api/me/notifications
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late Future<NotificationPage> _future;
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getNotifications();
  }

  Future<void> _reload() async {
    final future = ApiService.getNotifications(unreadOnly: _unreadOnly);
    setState(() {
      _future = future;
    });
    await future;
  }

  Future<void> _markAllRead() async {
    try {
      await ApiService.markAllAsRead();
      await _reload();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  Future<void> _open(AppNotification n) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NotificationDetailScreen(data: n.toDetailMap()),
      ),
    );
    _reload();
  }

  String _formatTime(DateTime t) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return 'baru saja';
    if (diff.inHours < 1) return '${diff.inMinutes}m lalu';
    if (diff.inDays < 1) return '${diff.inHours}j lalu';
    return '${t.day}/${t.month}/${t.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kotak Masuk'),
        actions: [
          IconButton(
            icon: Icon(Icons.done_all_rounded, color: c.accent),
            tooltip: 'Tandai semua dibaca',
            onPressed: _markAllRead,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // Segmented filter ala tab Discord
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: c.surfaceAlt,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  _segment('Semua', !_unreadOnly, () {
                    if (_unreadOnly) {
                      _unreadOnly = false;
                      _reload();
                    }
                  }),
                  _segment('Belum dibaca', _unreadOnly, () {
                    if (!_unreadOnly) {
                      _unreadOnly = true;
                      _reload();
                    }
                  }),
                ],
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<NotificationPage>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child:
                        CupertinoActivityIndicator(radius: 13, color: c.faint),
                  );
                }
                if (snapshot.hasError) {
                  return _ErrorView(
                    message: snapshot.error.toString(),
                    onRetry: _reload,
                  );
                }
                final items = snapshot.data!.items;
                return RefreshIndicator(
                  color: c.accent,
                  backgroundColor: c.surface,
                  onRefresh: _reload,
                  child: items.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 110),
                            Center(
                              child: Container(
                                width: 84,
                                height: 84,
                                decoration: BoxDecoration(
                                  color: c.surfaceAlt,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.notifications_off_rounded,
                                    size: 40, color: c.faint),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Center(
                              child: Text(
                                'Belum ada notifikasi',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Center(
                              child: Text(
                                'Sepi banget di sini... 🦗',
                                style: TextStyle(fontSize: 13, color: c.muted),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 28),
                          itemCount: items.length,
                          itemBuilder: (context, i) => _tile(items[i]),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Baris notifikasi gaya daftar DM Discord.
  Widget _tile(AppNotification n) {
    final c = context.dc;
    final unread = !n.isRead;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: unread ? c.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(n),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Pill indikator belum dibaca (seperti unread channel Discord)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 4,
                  height: unread ? 22 : 0,
                  margin: const EdgeInsets.only(top: 9, right: 8),
                  decoration: BoxDecoration(
                    color: c.ink,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: unread ? c.accent : c.surfaceAlt,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    unread
                        ? Icons.mark_email_unread_rounded
                        : Icons.drafts_rounded,
                    size: 20,
                    color: unread ? Colors.white : c.faint,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              n.title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight:
                                    unread ? FontWeight.w700 : FontWeight.w500,
                                color: unread ? c.ink : c.muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _formatTime(n.createdAt),
                            style: TextStyle(fontSize: 11.5, color: c.faint),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        n.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: unread ? c.muted : c.faint,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment(String label, bool active, VoidCallback onTap) {
    final c = context.dc;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? c.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: active && !context.isDark
                ? const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: active ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 48, color: c.faint),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted)),
            const SizedBox(height: 14),
            FilledButton(onPressed: onRetry, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }
}
