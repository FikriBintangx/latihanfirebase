import 'package:login_firebase/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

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
    expect(find.text('👍 ❤️'), findsOneWidget);
    expect(find.textContaining('diedit'), findsOneWidget);
    expect(message.myReaction, '👍');
  });
}
