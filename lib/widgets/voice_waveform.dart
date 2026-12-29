import 'dart:math' as math;

import 'package:flutter/material.dart';

/// dBFS microphone amplitude scaled to a readable visual bar (silence is flat).
double voiceDbLevel(double db) {
  if (!db.isFinite) return 0;
  return ((db + 55) / 55).clamp(0.0, 1.0).toDouble();
}

/// RMS data from the decoded file, normalized preserving relative dynamics.
List<double> voiceNormalize(Iterable<double> data) {
  final clean = data.map((v) => v.isFinite ? v.abs() : 0.0).toList();
  final peak = clean.fold<double>(0.08, (p, v) => math.max(p, v));
  return clean.map((v) => math.sqrt((v / peak).clamp(0.0, 1.0))).toList();
}

String voiceDuration(Duration value) {
  final s = value.inSeconds.clamp(0, 36000);
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Short-lived waveform cache; audio remains local to the regular attachment flow.
class VoiceWaveCache {
  VoiceWaveCache._();
  static final _samples = <String, List<double>>{};
  static final _durations = <String, Duration>{};
  static String key(int conversation, int? id) => '$conversation:$id';
  static List<double> samples(String key) => _samples[key] ?? const [];
  static Duration? duration(String key) => _durations[key];
  static void remember(String key, List<double> values) {
    _samples[key] = List.unmodifiable(values);
    if (_samples.length > 100) {
      final oldest = _samples.keys.first;
      _samples.remove(oldest);
      _durations.remove(oldest);
    }
  }

  static void rememberDuration(String key, Duration value) {
    if (value > Duration.zero) _durations[key] = value;
    if (_durations.length > 100) _durations.remove(_durations.keys.first);
  }
}

class VoiceWaveform extends StatelessWidget {
  final List<double> samples;
  final double progress;
  final Color activeColor;
  final Color idleColor;
  final bool live;
  final ValueChanged<double>? onSeek;
  const VoiceWaveform({
    super.key,
    required this.samples,
    required this.activeColor,
    required this.idleColor,
    this.progress = 0,
    this.live = false,
    this.onSeek,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, box) {
        void seek(double x) {
          if (onSeek != null && box.maxWidth > 0) {
            onSeek!((x / box.maxWidth).clamp(0.0, 1.0).toDouble());
          }
        }

        return Semantics(
          label: live ? 'Gelombang suara saat merekam' : 'Gelombang suara',
          value: live ? null : '${(progress * 100).round()} persen',
          slider: onSeek != null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: onSeek == null
                ? null
                : (details) => seek(details.localPosition.dx),
            onHorizontalDragUpdate: onSeek == null
                ? null
                : (details) => seek(details.localPosition.dx),
            child: SizedBox(
              height: 36,
              width: double.infinity,
              child: CustomPaint(
                painter: _VoicePainter(
                  samples,
                  progress,
                  activeColor,
                  idleColor,
                  live,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VoicePainter extends CustomPainter {
  final List<double> samples;
  final double progress;
  final Color active, idle;
  final bool live;
  _VoicePainter(this.samples, this.progress, this.active, this.idle, this.live);
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final count = math.max(1, (size.width / 4).floor());
    final step = size.width / count;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.min(2.6, step * .63);
    for (var i = 0; i < count; i++) {
      double v = 0;
      if (samples.isNotEmpty) {
        if (live) {
          final idx = samples.length - count + i;
          if (idx >= 0) v = samples[idx];
        } else {
          final start = (i * samples.length / count).floor();
          final end = math.max(
            start + 1,
            ((i + 1) * samples.length / count).ceil(),
          );
          for (var j = start; j < math.min(end, samples.length); j++) {
            v = math.max(v, samples[j]);
          }
        }
      }
      final barHeight = 2 + (size.height - 6) * v.clamp(0.0, 1.0);
      final x = (i + .5) * step;
      p.color = (live && v > 0 || !live && (i + .5) / count <= progress)
          ? active
          : idle;
      canvas.drawLine(
        Offset(x, (size.height - barHeight) / 2),
        Offset(x, (size.height + barHeight) / 2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_VoicePainter old) => true;
}
