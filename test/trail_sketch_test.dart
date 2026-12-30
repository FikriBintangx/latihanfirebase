import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/widgets/trail_sketch.dart';

void main() {
  testWidgets('Sketsa tidak meluber dan langkah berhenti saat posisi diam', (
    tester,
  ) async {
    Widget view(bool moving) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 320,
          height: 200,
          child: Stack(
            children: [
              const Positioned.fill(child: Trailhead()),
              TrailWalker(moving: moving, left: true),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(view(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(view(false));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
