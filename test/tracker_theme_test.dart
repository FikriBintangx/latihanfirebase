import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/screens/tracker_screen.dart';
import 'package:login_firebase/theme/app_theme.dart';

void main() {
  testWidgets('Gradasi tracker dan angka mengikuti perubahan tema', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          themeAnimationDuration: Duration.zero,
          home: const TrackerScreen(uid: 'theme-test'),
        ),
      );
      await tester.pump();
      final shades = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>()
          .where((g) => g.begin == Alignment.topCenter && g.colors.length == 4);
      final colors = shades.single.colors;
      expect(colors.first.a, 0);
      expect(colors.last.withAlpha(255), dark ? Colors.black : Colors.white);
      final label = tester.element(find.text('0,00'));
      expect(
        DefaultTextStyle.of(label).style.color,
        dark ? Colors.white : Colors.black,
      );
    }
  });
}
