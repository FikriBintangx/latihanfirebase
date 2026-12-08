import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:login_firebase/main.dart';
import 'package:login_firebase/theme/app_theme.dart';

/// Splash: logo Flutter biru → gelombang biru naik memenuhi layar →
/// bagian logo yang terendam berubah jadi putih → teks muncul → AuthWrapper.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _blue = Color(0xFF0B6CF2);
  static const _blueDeep = Color(0xFF0447B8);

  /// Gerak horizontal gelombang (loop terus).
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  /// Timeline utama: logo masuk → air naik → teks muncul.
  late final AnimationController _timeline = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );

  late final Animation<double> _logoIn = CurvedAnimation(
    parent: _timeline,
    curve: const Interval(0.0, 0.2, curve: Curves.easeOutBack),
  );

  late final Animation<double> _fill = CurvedAnimation(
    parent: _timeline,
    curve: const Interval(0.18, 0.78, curve: Curves.easeInOutCubic),
  );

  late final Animation<double> _textIn = CurvedAnimation(
    parent: _timeline,
    curve: const Interval(0.72, 0.95, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    _timeline.forward().whenComplete(_goNext);
  }

  void _goNext() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => const AuthWrapper(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 1.04, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _wave.dispose();
    _timeline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    const logoSize = 96.0;

    return Scaffold(
      backgroundColor: c.bg,
      body: AnimatedBuilder(
        animation: Listenable.merge([_wave, _timeline]),
        builder: (context, _) {
          final scale = 0.6 + 0.4 * _logoIn.value;
          Widget centered(Color logoColor) => Center(
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: _logoIn.value.clamp(0.0, 1.0),
                    child: CustomPaint(
                      size: const Size.square(logoSize),
                      painter: _FlutterLogoPainter(logoColor),
                    ),
                  ),
                ),
              );

          final phase = _wave.value * 2 * math.pi;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1) Layar dasar + logo biru
              centered(_blue),

              // 2) Gelombang belakang (lebih transparan, fase beda)
              ClipPath(
                clipper: _WaveClipper(
                  progress: _fill.value,
                  phase: phase + math.pi * 0.8,
                  amplitude: 14,
                  lead: 0.04,
                ),
                child: Container(color: _blue.withValues(alpha: 0.35)),
              ),

              // 3) Gelombang depan: area biru penuh + logo PUTIH di dalamnya.
              //    Karena di-clip, logo berubah putih tepat di garis air.
              ClipPath(
                clipper: _WaveClipper(
                  progress: _fill.value,
                  phase: phase,
                  amplitude: 18,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [_blue, _blueDeep],
                        ),
                      ),
                    ),
                    centered(Colors.white),
                  ],
                ),
              ),

              // 4) Teks muncul setelah layar penuh biru
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: logoSize + 72),
                  child: Opacity(
                    opacity: _textIn.value,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - _textIn.value)),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Latihan Firebase',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Auth & Cloud Messaging',
                            style: TextStyle(
                              color: Color(0xCCFFFFFF),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.4,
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
        },
      ),
    );
  }
}

/// Clip area di bawah garis gelombang sinus.
/// progress 0 → air di bawah layar, 1 → layar tertutup penuh.
class _WaveClipper extends CustomClipper<Path> {
  final double progress;
  final double phase;
  final double amplitude;
  final double lead; // gelombang belakang sedikit lebih tinggi

  _WaveClipper({
    required this.progress,
    required this.phase,
    required this.amplitude,
    this.lead = 0,
  });

  @override
  Path getClip(Size size) {
    final p = (progress + lead).clamp(0.0, 1.0);
    // Mulai dari bawah (+amplitude) sampai di atas layar (-amplitude*2)
    // supaya puncak gelombang tidak tersisa di tepi atas.
    final start = size.height + amplitude;
    final end = -amplitude * 2;
    final baseY = start + (end - start) * p;

    final path = Path()..moveTo(0, size.height);
    final waveLength = size.width / 1.3;
    for (double x = 0; x <= size.width; x += 4) {
      final y = baseY +
          math.sin((x / waveLength) * 2 * math.pi + phase) * amplitude;
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_WaveClipper old) =>
      old.progress != progress || old.phase != phase;
}

/// Logo Flutter monokrom (geometri 24x24, diskalakan).
class _FlutterLogoPainter extends CustomPainter {
  final Color color;
  _FlutterLogoPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.save();
    canvas.scale(s);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;

    // Balok atas
    final top = Path()
      ..moveTo(14.314, 0)
      ..lineTo(2.3, 12)
      ..lineTo(6, 15.7)
      ..lineTo(21.684, 0.013)
      ..close();

    // Chevron bawah
    final bottom = Path()
      ..moveTo(14.328, 11.072)
      ..lineTo(7.857, 17.53)
      ..lineTo(14.327, 24)
      ..lineTo(21.7, 24)
      ..lineTo(15.24, 17.532)
      ..lineTo(21.7, 11.072)
      ..close();

    canvas.drawPath(top, paint);
    canvas.drawPath(bottom, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlutterLogoPainter old) => old.color != color;
}
