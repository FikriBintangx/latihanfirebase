import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/widgets/voice_waveform.dart';
import 'package:login_firebase/widgets/message_context_menu.dart';

void main() {
  test('Voice waveform uses actual amplitudes, preserves silence and formats duration', () {
    expect(voiceDbLevel(-80), 0);
    expect(voiceDbLevel(-10), greaterThan(voiceDbLevel(-40)));
    expect(voiceDbLevel(double.nan), 0);
    final normalized = voiceNormalize([0, .1, .5, 0]);
    expect(normalized[0], 0);
    expect(normalized[1], lessThan(normalized[2]));
    expect(normalized[2], 1);
    expect(voiceDuration(const Duration(minutes: 2, seconds: 7)), '02:07');
  });

  testWidgets('Waveform can seek on compact layout', (tester) async {
    double? position;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              child: VoiceWaveform(
                samples: const [.1, .2, .7, 0, .3],
                progress: .4,
                activeColor: Colors.blue,
                idleColor: Colors.grey,
                onSeek: (value) => position = value,
              ),
            ),
          ),
        ),
      ),
    );
    final waveform = find.byType(VoiceWaveform);
    final rect = tester.getRect(waveform);
    await tester.tapAt(Offset(rect.left + rect.width * .75, rect.center.dy));
    expect(position, closeTo(.75, .03));
    expect(tester.takeException(), isNull);
  });

  for (final dark in [true, false]) {
    testWidgets(
      'Context menu voice note ${dark ? "dark" : "light"}: save and reaction, no edit',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? chosen;
        final message = ChatMessage(
          id: 4,
          conversationId: 1,
          senderId: 1,
          body: 'Pesan suara.m4a',
          filename: 'Pesan suara.m4a',
          isMine: true,
          createdAt: DateTime(2026),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () async {
                    chosen = await showMessageContextMenu(ctx, message);
                  },
                  child: const Text('Menu'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Menu'));
        await tester.pumpAndSettle();
        expect(find.text('Simpan audio'), findsOneWidget);
        expect(find.text('Edit pesan'), findsNothing);
        expect(find.text('Hapus untuk semua'), findsOneWidget);
        expect(find.byType(VoiceWaveform), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Simpan audio'));
        await tester.pumpAndSettle();
        expect(chosen, 'save-audio');
      },
    );
  }

  testWidgets('Pesan orang lain: salin dan balas tanpa akses hapus/edit', (
    tester,
  ) async {
    final message = ChatMessage(
      id: 7,
      conversationId: 1,
      senderId: 2,
      body: 'QA',
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showMessageContextMenu(ctx, message),
              child: const Text('Menu'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Salin'), findsOneWidget);
    expect(find.text('Balas'), findsOneWidget);
    expect(find.text('Hapus untuk semua'), findsNothing);
    expect(find.text('Edit pesan'), findsNothing);
    await tester.tap(find.byTooltip('Reaksi 👍'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
