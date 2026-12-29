import 'package:login_firebase/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';
import 'package:login_firebase/utils/chat_format.dart';

void main() {
  final message = ChatMessage.fromJson({
    'id': 9,
    'sender_id': 1,
    'conversation_id': 2,
    'body': 'Siap',
    'reply_id': 7,
    'quote': 'Besok?',
    'edited': true,
    'my_reaction': '👍',
    'reactions': ['👍', '❤️'],
    'created_at': '2026-12-29T09:00:00',
  });
  test('Retry mempertahankan kutipan dan lampiran', () {
    final retry = ChatMessage.fromJson({
      'sender_id': 1,
      'conversation_id': 2,
      'filename': 'file.pdf',
      'reply_id': 7,
      'quote': 'Besok?',
    }).copyWith(localStatus: MessageStatus.failed);
    expect(retry.filename, 'file.pdf');
    expect(retry.quote, 'Besok?');
    expect(retry.replyId, 7);
    expect(
      retry.statusWith(deliveredUpTo: 0, readUpTo: 0),
      MessageStatus.failed,
    );
  });
  test('Grup pesan mengikuti pengirim, waktu dan tanggal', () {
    ChatMessage m(int sender, DateTime time, {bool mine = false}) =>
        ChatMessage(
          conversationId: 2,
          senderId: sender,
          body: 'Pesan',
          isMine: mine,
          createdAt: time,
        );
    final t = DateTime(2026, 12, 29, 9);
    expect(startsMessageGroup(m(1, t), null), isTrue);
    expect(
      startsMessageGroup(m(1, t.add(const Duration(minutes: 2))), m(1, t)),
      isFalse,
    );
    expect(
      startsMessageGroup(m(2, t.add(const Duration(minutes: 2))), m(1, t)),
      isTrue,
    );
    expect(
      startsMessageGroup(m(1, t.add(const Duration(minutes: 6))), m(1, t)),
      isTrue,
    );
  });
  testWidgets('Balasan menampilkan kutipan, reaksi dan tanda edit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: MessageBubble(message: message)),
      ),
    );
    expect(find.text('Besok?'), findsOneWidget);
    expect(find.text('Siap'), findsOneWidget);
    expect(find.text('👍  1'), findsOneWidget);
    expect(find.text('❤️  1'), findsOneWidget);
    expect(find.textContaining('diedit'), findsOneWidget);
    expect(message.myReaction, '👍');
  });
  for (final dark in [true, false]) {
    testWidgets(
      'Timeline compact ${dark ? "dark" : "light"} dengan reaction dan retry',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var reactionTapped = false;
        var retryTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  DateChip(date: message.createdAt),
                  MessageBubble(
                    message: message,
                    authorName: 'Nama panjang sekali',
                    onReactionTap: () => reactionTapped = true,
                  ),
                  MessageBubble(
                    message: ChatMessage(
                      conversationId: 2,
                      senderId: 1,
                      body: 'Pesan lanjutan dari orang yang sama',
                      createdAt: message.createdAt,
                    ),
                    showHeader: false,
                    authorName: 'Nama panjang sekali',
                  ),
                  MessageBubble(
                    message: ChatMessage(
                      conversationId: 2,
                      senderId: -1,
                      isMine: true,
                      body: 'Pesan gagal',
                      createdAt: message.createdAt,
                    ),
                    status: MessageStatus.failed,
                    onRetry: () => retryTapped = true,
                  ),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Nama panjang sekali'), findsOneWidget);
        expect(find.byType(ChatAvatar), findsNWidgets(2));
        await tester.tap(find.text('👍  1'));
        expect(reactionTapped, isTrue);
        await tester.tap(find.text('Kirim ulang'));
        expect(retryTapped, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Jarak antar pesan dan pergantian pengirim lebih lega', (
    tester,
  ) async {
    final t = DateTime(2026, 12, 29, 10);
    ChatMessage m(String body) =>
        ChatMessage(conversationId: 2, senderId: 1, body: body, createdAt: t);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ListView(
            children: [
              MessageBubble(message: m('pertama'), authorName: 'Satu'),
              MessageBubble(message: m('lanjutan'), showHeader: false),
              MessageBubble(message: m('baru'), authorName: 'Dua'),
            ],
          ),
        ),
      ),
    );
    final bubbles = find.byType(MessageBubble);
    final first = tester.getRect(find.text('pertama'));
    final second = tester.getRect(find.text('lanjutan'));
    final next = tester.getRect(find.text('Dua'));
    expect(bubbles, findsNWidgets(3));
    expect(second.top - first.bottom, greaterThanOrEqualTo(12));
    expect(next.top - second.bottom, greaterThanOrEqualTo(28));
  });
  test('Foto pengirim dipertahankan saat parsing dan retry', () {
    final m = ChatMessage.fromJson({
      'id': 9,
      'conversation_id': 3,
      'sender_id': 2,
      'sender_name': 'Saya',
      'sender_photo_url': 'https://example.test/avatar.png',
      'body': 'halo',
      'is_mine': true,
    });
    expect(m.senderPhotoUrl, 'https://example.test/avatar.png');
    expect(
      m.copyWith(localStatus: MessageStatus.failed).senderPhotoUrl,
      m.senderPhotoUrl,
    );
  });
  test('Model grup memuat jenis dan jumlah anggota', () {
    final group = Conversation.fromJson({
      'id': 2,
      'type': 'group',
      'title': 'Kelas',
      'member_count': 3,
    });
    expect(group.type, 'group');
    expect(group.displayTitle, 'Kelas');
    expect(group.memberCount, 3);
    expect(group.peer, isNull);
  });
  test('Presence parse UTC dan status online', () {
    final user = ChatUser.fromJson({
      'id': 1,
      'name': 'QA',
      'is_online': true,
      'last_seen_at': '2026-12-29T04:00:00+00:00',
    });
    expect(user.isOnline, isTrue);
    expect(user.lastSeenAt?.toUtc(), DateTime.utc(2026, 12, 29, 4));
    expect(
      ChatFormat.lastSeen(user.lastSeenAt, isOnline: user.isOnline),
      'Online',
    );
  });
  test('Format foto kamera dan galeri diverifikasi dari magic bytes', () {
    expect(ChatFormat.imageExtension([255, 216, 255]), 'jpg');
    expect(ChatFormat.imageExtension([137, 80, 78, 71, 13, 10, 26, 10]), 'png');
    expect(
      ChatFormat.imageExtension([82, 73, 70, 70, 0, 0, 0, 0, 87, 69, 66, 80]),
      'webp',
    );
    expect(ChatFormat.imageExtension([1, 2, 3]), isNull);
  });
}
