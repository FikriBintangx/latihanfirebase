import 'dart:io';
import 'dart:async';

import 'package:audio_waveforms/audio_waveforms.dart' as waves;

import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api_service.dart';
import '../models/chat.dart';
import '../theme/app_theme.dart';
import 'voice_waveform.dart';

class ChatAttachment extends StatefulWidget {
  final ChatMessage message;
  const ChatAttachment(this.message, {super.key});
  @override
  State<ChatAttachment> createState() => _ChatAttachmentState();
}

class _ChatAttachmentState extends State<ChatAttachment> {
  AudioPlayer? player;
  bool busy = false;
  File? cached;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  List<double> _samples = [];
  waves.WaveformExtractionController? _extractor;
  bool _extracting = false;
  final _subscriptions = <StreamSubscription>[];
  String get _waveKey =>
      VoiceWaveCache.key(widget.message.conversationId, widget.message.id);

  @override
  void initState() {
    super.initState();
    _samples = VoiceWaveCache.samples(_waveKey);
    _duration = VoiceWaveCache.duration(_waveKey) ?? Duration.zero;
  }

  Future<void> _extract(String path) async {
    if (_extracting || _samples.isNotEmpty) return;
    _extracting = true;
    final extractor = waves.WaveformExtractionController();
    _extractor = extractor;
    try {
      final raw = await extractor.extractWaveformData(
        path: path,
        noOfSamples: 80,
      );
      if (!mounted) return;
      final data = voiceNormalize(raw);
      VoiceWaveCache.remember(_waveKey, data);
      setState(() => _samples = data);
    } catch (_) {
      // Keep silence dots rather than invent a waveform if the codec is not supported.
    } finally {
      _extracting = false;
      _extractor = null;
    }
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    unawaited(_extractor?.stopWaveformExtraction() ?? Future.value());
    player?.dispose();
    super.dispose();
  }

  Future<void> open(String ext) async {
    setState(() => busy = true);
    try {
      final m = widget.message;
      if (cached == null || !await cached!.exists()) {
        final bytes = await ApiService.download(m);
        final dir = await getTemporaryDirectory();
        cached = await File('${dir.path}/chat-${m.conversationId}-${m.id}.$ext')
            .writeAsBytes(bytes);
      }
      if (!mounted) return;
      if (ext == 'm4a') {
        if (player == null) {
          player = AudioPlayer();
          _subscriptions.add(
            player!.onPlayerStateChanged.listen((_) {
              if (mounted) setState(() {});
            }),
          );
          _subscriptions.add(
            player!.onDurationChanged.listen((duration) {
              VoiceWaveCache.rememberDuration(_waveKey, duration);
              if (mounted) setState(() => _duration = duration);
            }),
          );
          _subscriptions.add(
            player!.onPositionChanged.listen((position) {
              if (mounted) setState(() => _position = position);
            }),
          );
          _subscriptions.add(
            player!.onPlayerComplete.listen((_) {
              if (mounted) setState(() => _position = Duration.zero);
            }),
          );
        }
        final p = player!;
        unawaited(_extract(cached!.path));
        if (p.state == PlayerState.playing) {
          await p.pause();
        } else if (p.state == PlayerState.paused) {
          await p.resume();
        } else {
          await p.play(DeviceFileSource(cached!.path));
        }
      } else if (['jpg', 'jpeg', 'png', 'webp'].contains(ext)) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    child: Image.file(
                      cached!,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Foto rusak',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: CloseButton(
                    color: Colors.white,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final result = await OpenFilex.open(cached!.path);
        if (result.type != ResultType.done) throw Exception();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'File gagal dibuka. Periksa koneksi atau aplikasi pembuka file.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.message.filename!;
    final ext = name.split('.').last.toLowerCase();
    final voice = ext == 'm4a';
    final playing = player?.state == PlayerState.playing;
    final c = context.dc;
    if (voice) {
      final myVoice = widget.message.isMine;
      final background = myVoice ? const Color(0xFF2585ED) : c.surfaceAlt;
      final ink = myVoice ? Colors.white : c.ink;
      final progress = _duration.inMilliseconds > 0
          ? (_position.inMilliseconds / _duration.inMilliseconds)
                .clamp(0.0, 1.0)
                .toDouble()
          : 0.0;
      return Material(
        color: background,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 7, 12, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: playing ? 'Jeda pesan suara' : 'Putar pesan suara',
                onPressed: busy ? null : () => open(ext),
                icon: busy
                    ? SizedBox.square(
                        dimension: 23,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ink,
                        ),
                      )
                    : Icon(
                        playing
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill,
                        size: 34,
                        color: myVoice ? Colors.white : c.accent,
                      ),
              ),
              Expanded(
                child: VoiceWaveform(
                  samples: _samples,
                  progress: progress,
                  activeColor: myVoice ? Colors.white : c.accent,
                  idleColor: ink.withValues(alpha: .45),
                  onSeek: player != null && _duration > Duration.zero
                      ? (p) {
                          unawaited(
                            player!.seek(
                              Duration(
                                milliseconds: (_duration.inMilliseconds * p)
                                    .round(),
                              ),
                            ),
                          );
                        }
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                voiceDuration(playing ? _position : _duration),
                style: TextStyle(
                  color: ink,
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Material(
      color: c.bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: busy ? null : () => open(ext),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  voice
                      ? (playing
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill)
                      : ['jpg', 'jpeg', 'png', 'webp'].contains(ext)
                      ? Icons.image_outlined
                      : Icons.insert_drive_file_outlined,
                  size: 30,
                  color: voice ? c.accent : c.muted,
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      voice
                          ? (playing ? 'Jeda pesan suara' : 'Pesan suara')
                          : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      voice
                          ? (playing ? 'Sedang diputar' : 'Ketuk untuk memutar')
                          : 'Ketuk untuk membuka',
                      style: TextStyle(fontSize: 11, color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
