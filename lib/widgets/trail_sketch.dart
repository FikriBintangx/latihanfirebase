import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

const _ink = Color(0xff202321);
const _paper = Color(0xfff4f4ff);

/// Feet are anchored to the geographic point. Limbs swing in opposite pairs.
class TrailWalker extends StatefulWidget {
  final bool moving;
  final bool left;
  const TrailWalker({super.key, required this.moving, this.left = false});
  @override
  State<TrailWalker> createState() => _TrailWalkerState();
}

class _TrailWalkerState extends State<TrailWalker>
    with SingleTickerProviderStateMixin {
  late final AnimationController stride = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(TrailWalker old) {
    super.didUpdateWidget(old);
    sync();
  }

  void sync() {
    if (widget.moving && !MediaQuery.disableAnimationsOf(context)) {
      if (!stride.isAnimating) stride.repeat();
    } else {
      stride.stop();
      stride.value = 0;
    }
  }

  @override
  void dispose() {
    stride.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Posisi terakhir',
    child: CustomPaint(
      painter: _Walker(stride, widget.left),
      size: const Size(76, 76),
    ),
  );
}

class _Walker extends CustomPainter {
  final Animation<double> stride;
  final bool left;
  _Walker(this.stride, this.left) : super(repaint: stride);
  @override
  bool shouldRepaint(_Walker old) => old.left != left || old.stride != stride;
  @override
  void paint(Canvas c, Size size) {
    c.translate(size.width / 2, size.height - 6);
    c.scale((left ? -1 : 1) * size.width / 76, size.height / 76);
    final t = stride.value * 2 * math.pi;
    final swing = math.cos(t);
    final lift = math.sin(t);
    final bob = lift.abs() * 2;
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 44, height: 10),
      Paint()..color = DiscordColors.blurple,
    );
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final shape = Path()
      ..moveTo(3, -40 + bob)
      ..lineTo(-2, -23 + bob);
    for (final s in [-1, 1]) {
      final foot = Offset(14 * s * swing, -2 - math.max(0, s * lift) * 7);
      shape
        ..moveTo(-2, -23 + bob)
        ..lineTo(4 + s * 7 * swing, -13 + bob)
        ..lineTo(foot.dx, foot.dy)
        ..relativeLineTo(5, -1)
        ..moveTo(2, -37 + bob)
        ..lineTo(1 - s * 10 * swing, -28 + bob)
        ..relativeLineTo(7 - s * 5 * swing, -2 - s * 4 * swing);
    }
    for (final halo in [true, false]) {
      c.drawPath(
        shape,
        pen
          ..color = halo ? Colors.white : _ink
          ..strokeWidth = halo ? 7 : 3.3,
      );
    }
    final head = Offset(5, -49 + bob);
    c.drawCircle(head, 10, Paint()..color = Colors.white);
    c.drawCircle(
      head,
      8,
      pen
        ..strokeWidth = 2.5
        ..color = _ink,
    );
    c.drawCircle(head + const Offset(4, -1), 1.2, Paint()..color = _ink);
    c.drawLine(
      head + const Offset(-8, -5),
      head + const Offset(12, -6),
      pen
        ..color = DiscordColors.blurple
        ..strokeWidth = 4,
    );
    c.drawPath(
      Path()
        ..moveTo(-1, -40 + bob)
        ..relativeQuadraticBezierTo(-12, -5, -18, 2)
        ..relativeLineTo(10, 2)
        ..relativeLineTo(-1, 4)
        ..close(),
      Paint()..color = DiscordColors.blurple,
    );
  }
}

/// Decorative trailhead illustration, shown only before the first GPS fix.
class Trailhead extends StatelessWidget {
  const Trailhead({super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, b) {
      final k = math.min(b.maxWidth / 390, b.maxHeight / 300);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _Hills()),
            Positioned(
              left: b.maxWidth / 2 - 125 * k,
              top: b.maxHeight / 2 + 98 * k - 80 * k,
              width: 88 * k,
              height: 88 * k,
              child: const TrailWalker(moving: false),
            ),
          ],
        ),
      );
    },
  );
}

class _Hills extends CustomPainter {
  @override
  bool shouldRepaint(_Hills old) => false;
  @override
  void paint(Canvas c, Size size) {
    c.drawRect(Offset.zero & size, Paint()..color = _paper);
    final scale = math.min(size.width / 390, size.height / 300);
    c.translate(size.width / 2, size.height / 2);
    c.scale(scale);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rng = math.Random(12);
    for (int i = 0; i < 2000; i++) {
      c.drawCircle(
        Offset(rng.nextDouble() * 600 - 300, rng.nextDouble() * 500 - 250),
        .45,
        Paint()..color = const Color(0x24202321),
      );
    }
    void line(Path p, [double w = 1.8, Color color = _ink]) {
      c.drawPath(
        p,
        pen
          ..strokeWidth = w
          ..color = color,
      );
    }

    c.drawCircle(
      const Offset(74, -73),
      34,
      Paint()..color = DiscordColors.blurple,
    );
    for (int j = 0; j < 9; j++) {
      final a = j * .35 + math.pi;
      line(
        Path()
          ..moveTo(74 + 42 * math.cos(a), -73 + 42 * math.sin(a))
          ..relativeLineTo(7 * math.cos(a), 7 * math.sin(a)),
        1.6,
        DiscordColors.blurple,
      );
    }
    final ridge = Path()
      ..moveTo(-340, 30)
      ..lineTo(-180, -39)
      ..lineTo(-152, -36)
      ..lineTo(-129, -54)
      ..lineTo(-106, -40)
      ..lineTo(-42, -114)
      ..lineTo(-21, -91)
      ..lineTo(-13, -93)
      ..lineTo(46, -30)
      ..lineTo(73, -55)
      ..lineTo(90, -43)
      ..lineTo(122, -69)
      ..lineTo(182, -12)
      ..lineTo(280, 5);
    line(ridge, 2.3);
    line(
      Path()
        ..moveTo(-92, -56)
        ..lineTo(-58, -80)
        ..lineTo(-62, -61)
        ..lineTo(-36, -85)
        ..lineTo(-28, -68)
        ..lineTo(-13, -71)
        ..lineTo(10, -54),
    );
    for (int i = 0; i < 15; i++) {
      line(
        Path()
          ..moveTo(-43 + i * 2, -105 + i * 2.2)
          ..relativeLineTo(-10, 16),
        .9,
      );
    }
    for (int j = 0; j < 3; j++) {
      final hill = Path()
        ..moveTo(-400, 45 + j * 35)
        ..quadraticBezierTo(-180, -65 + j * 42, -25, 12 + j * 35)
        ..quadraticBezierTo(130, -42 + j * 24, 420, 30 + j * 30);
      c.drawPath(
        Path.from(hill)
          ..lineTo(420, 400)
          ..lineTo(-400, 400)
          ..close(),
        Paint()..color = _paper,
      );
      line(hill, 1.7);
    }
    for (final tree in [
      (-164.0, 45.0, 1.25),
      (-137.0, 41.0, .72),
      (148.0, 41.0, 1.55),
      (173.0, 38.0, 1.0),
      (-47.0, 10.0, .6),
      (120.0, 83.0, .85),
      (-174.0, 112.0, 1.1),
    ]) {
      c.save();
      c.translate(tree.$1, tree.$2);
      c.scale(tree.$3);
      line(
        Path()
          ..moveTo(0, 0)
          ..lineTo(1, -46),
        2,
      );
      for (int i = 0; i < 5; i++) {
        final y = -45.0 + i * 6;
        line(
          Path()
            ..moveTo(-4.0 - i * 2, y + 10)
            ..lineTo(1, y)
            ..lineTo(5.0 + i * 2, y + 9),
          2.2,
        );
      }
      c.restore();
    }
    final trail = Path()
      ..moveTo(-83, 98)
      ..cubicTo(-10, 128, 119, 72, 16, 58)
      ..cubicTo(-113, 41, 8, 4, 81, 4);
    for (final p in trail.computeMetrics()) {
      for (double s = 0; s < p.length; s += 14) {
        line(p.extractPath(s, s + 7), 3.7, DiscordColors.blurple);
      }
    }
    line(
      Path()
        ..moveTo(82, 5)
        ..lineTo(81, -36),
      2.3,
    );
    c.drawPath(
      Path()
        ..moveTo(83, -36)
        ..lineTo(111, -27)
        ..lineTo(83, -19)
        ..close(),
      Paint()..color = DiscordColors.blurple,
    );
    for (int i = 0; i < 3; i++) {
      line(
        Path()
          ..moveTo(-163 + i * 17, -89 - i % 2 * 9)
          ..relativeQuadraticBezierTo(5, -1, 7, 4)
          ..relativeQuadraticBezierTo(3, -6, 9, -6),
        1.5,
      );
    }
  }
}
