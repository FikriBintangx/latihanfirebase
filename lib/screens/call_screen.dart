import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../api/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_widgets.dart';

class CallScreen extends StatefulWidget {
  final int? chatId;
  final String? callId;
  final String title;
  final bool video;
  static bool isShowing = false;

  const CallScreen({
    super.key,
    this.chatId,
    this.callId,
    required this.title,
    required this.video,
  });

  static Future<void> present(
    NavigatorState nav, {
    int? chatId,
    String? callId,
    required String title,
    required bool video,
  }) async {
    if (isShowing || !nav.mounted) return;
    isShowing = true;
    try {
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => CallScreen(
            chatId: chatId,
            callId: callId,
            title: title,
            video: video,
          ),
        ),
      );
    } finally {
      isShowing = false;
    }
  }

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _Peer {
  final int id;
  final String joinId;
  final RTCPeerConnection pc;
  final RTCVideoRenderer renderer;
  final List<RTCIceCandidate> pending = [];
  bool remoteSet = false;
  bool connected = false;
  _Peer(this.id, this.joinId, this.pc, this.renderer);
  Future<void> close() async {
    pc.onIceCandidate = null;
    pc.onTrack = null;
    pc.onConnectionState = null;
    try {
      await pc.close();
    } catch (_) {}
    try {
      await pc.dispose();
    } catch (_) {}
    try {
      await renderer.dispose();
    } catch (_) {}
  }
}

class _CallScreenState extends State<CallScreen> with WidgetsBindingObserver {
  final _localView = RTCVideoRenderer();
  final _peers = <int, _Peer>{};
  List<dynamic> _ice = [];
  List<Map<String, dynamic>> _participants = [];
  MediaStream? _local;
  Timer? _timer;
  Map<String, dynamic>? _room;
  String? _id;
  String? _error;
  bool _polling = false, _busy = true, _joined = false, _closing = false;
  bool _mic = true, _camera = true, _speaker = true, _renderReady = false;
  bool get _video => _room?['video'] == true || (_room == null && widget.video);
  bool get _ended => _room?['state'] == 'ended';
  int _cursor = 0;
  int _myId = 0;
  DateTime? _connected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _id = widget.callId;
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      if (_id != null) {
        final room = await ApiService.pollCall(_id!, 0);
        if (!mounted || _closing) return;
        _applyRoom(room);
      } else {
        final room = await ApiService.startCall(widget.chatId!, widget.video);
        final id = room['id'] as String;
        if (!mounted || _closing) {
          if (room['joined'] == true) {
            unawaited(ApiService.leaveCall(id).catchError((_) {}));
          }
          return;
        }
        _id = id;
        _applyRoom(room);
      }
      _timer = Timer.periodic(
        const Duration(milliseconds: 900),
        (_) => _poll(),
      );
      if (_room?['joined'] == true && !_ended) {
        await _joinMedia(alreadyJoined: true);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'Panggilan tidak tersedia',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyRoom(Map<String, dynamic> room) {
    _room = room;
    _myId = (room['my_id'] as num).toInt();
    _participants = (room['peers'] as List? ?? [])
        .map((p) => Map<String, dynamic>.from(p as Map))
        .toList();
    if (mounted) setState(() {});
  }

  Future<void> _joinMedia({bool alreadyJoined = false}) async {
    if (_closing || _ended || _id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ice = await ApiService.callIceServers();
      if (!mounted || _closing) return;
      _ice = ice;
      await _localView.initialize();
      _renderReady = true;
      _speaker = _video;
      final media = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _video
            ? {
                'facingMode': 'user',
                'width': 480,
                'height': 360,
                'frameRate': 20,
              }
            : false,
      });
      if (!mounted || _closing) {
        for (final t in media.getTracks()) {
          await t.stop();
        }
        await media.dispose();
        return;
      }
      _local = media;
      _localView.srcObject = media;
      await Helper.setSpeakerphoneOn(_speaker);
      if (!alreadyJoined) {
        final room = await ApiService.joinCall(_id!);
        if (!mounted || _closing) {
          unawaited(ApiService.leaveCall(_id!).catchError((_) {}));
          return;
        }
        _applyRoom(room);
      }
      _joined = true;
      await _poll();
    } catch (e) {
      await _releaseMedia();
      if (alreadyJoined && _id != null) {
        try {
          await ApiService.leaveCall(_id!);
        } catch (_) {}
      }
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'Kamera/mikrofon tidak tersedia. Periksa izin.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signal(_Peer p, String kind, Map<String, dynamic> data) async {
    if (_closing || _id == null || _peers[p.id] != p) return;
    try {
      await ApiService.sendCallSignal(_id!, p.id, p.joinId, kind, data);
    } catch (_) {
      if (_closing || _peers[p.id] != p) return;
      // A transient network failure should not discard a candidate immediately.
      try {
        await ApiService.sendCallSignal(_id!, p.id, p.joinId, kind, data);
      } catch (_) {}
    }
  }

  Future<_Peer?> _ensurePeer(Map<String, dynamic> member) async {
    final uid = (member['id'] as num).toInt();
    final join = member['join_id'] as String;
    if (_local == null || uid == _myId || _closing) return null;
    final existing = _peers[uid];
    if (existing != null && existing.joinId == join) return existing;
    if (existing != null) {
      _peers.remove(uid);
      await existing.close();
    }
    final pc = await createPeerConnection({
      'iceServers': _ice,
      'sdpSemantics': 'unified-plan',
    });
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    final p = _Peer(uid, join, pc, renderer);
    if (_closing || !mounted) {
      await p.close();
      return null;
    }
    _peers[uid] = p;
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty && mounted && !_closing) {
        renderer.srcObject = event.streams.first;
        setState(() {});
      }
    };
    pc.onConnectionState = (state) {
      if (!mounted || _closing) return;
      p.connected =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
      if (p.connected) _connected ??= DateTime.now();
      setState(() {});
    };
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate?.isNotEmpty == true) {
        unawaited(
          _signal(p, 'candidate', {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          }),
        );
      }
    };
    for (final track in _local!.getTracks()) {
      await pc.addTrack(track, _local!);
    }
    // One deterministic offer for each pair avoids simultaneous negotiation.
    if (_myId < uid) {
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _signal(p, 'offer', {'type': offer.type, 'sdp': offer.sdp});
    }
    if (mounted) setState(() {});
    return p;
  }

  Future<void> _applySignal(Map<String, dynamic> signal) async {
    final uid = (signal['from_id'] as num).toInt();
    final p = _peers[uid];
    if (p == null || p.joinId != signal['from_join']) return;
    final data = Map<String, dynamic>.from(signal['data'] as Map);
    if (signal['type'] == 'candidate') {
      final c = RTCIceCandidate(
        data['candidate'],
        data['sdpMid'],
        data['sdpMLineIndex'],
      );
      if (p.remoteSet) {
        await p.pc.addCandidate(c);
      } else {
        p.pending.add(c);
      }
    } else {
      await p.pc.setRemoteDescription(
        RTCSessionDescription(data['sdp'], data['type']),
      );
      p.remoteSet = true;
      for (final c in p.pending) {
        await p.pc.addCandidate(c);
      }
      p.pending.clear();
      if (signal['type'] == 'offer') {
        final answer = await p.pc.createAnswer();
        await p.pc.setLocalDescription(answer);
        await _signal(p, 'answer', {'type': answer.type, 'sdp': answer.sdp});
      }
    }
  }

  Future<void> _poll() async {
    if (_id == null || _closing || _polling || !mounted) return;
    _polling = true;
    try {
      final room = await ApiService.pollCall(_id!, _cursor);
      if (!mounted || _closing) return;
      _applyRoom(room);
      if (_ended) {
        _timer?.cancel();
        await _releaseMedia();
        if (mounted) {
          setState(() {
            _joined = false;
            _busy = false;
          });
        }
        return;
      }
      if (!_joined || _local == null) return;
      final live = _participants.map((p) => (p['id'] as num).toInt()).toSet();
      for (final uid in _peers.keys.toList()) {
        if (!live.contains(uid)) {
          await _peers.remove(uid)!.close();
        }
      }
      for (final person in _participants) {
        await _ensurePeer(person);
      }
      for (final raw in room['signals'] as List? ?? []) {
        if (_closing) return;
        final signal = Map<String, dynamic>.from(raw as Map);
        try {
          await _applySignal(signal);
        } catch (_) {}
        _cursor = (signal['seq'] as num).toInt();
      }
    } on ApiException catch (e) {
      if (e.statusCode == 404 && mounted) {
        _timer?.cancel();
        await _releaseMedia();
        if (mounted) {
          setState(() {
            _error = 'Panggilan telah berakhir';
            _joined = false;
          });
        }
      }
    } catch (_) {
      // Polling retries while the screen is visible; a failed NAT route may need TURN.
    } finally {
      _polling = false;
    }
  }

  Future<void> _releaseMedia() async {
    _joined = false;
    final stream = _local;
    _local = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await stream.dispose();
      } catch (_) {}
    }
    for (final p in _peers.values.toList()) {
      await p.close();
    }
    _peers.clear();
    if (_renderReady) {
      _renderReady = false;
      try {
        _localView.srcObject = null;
        await _localView.dispose();
      } catch (_) {}
    }
  }

  Future<void> _hangUp({bool pop = true}) async {
    if (_closing) {
      if (pop && mounted) Navigator.pop(context);
      return;
    }
    _closing = true;
    _timer?.cancel();
    if (mounted) setState(() {});
    final id = _id;
    if (id != null) unawaited(ApiService.leaveCall(id).catchError((_) {}));
    await _releaseMedia();
    if (pop && mounted) Navigator.pop(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Stop capture if app truly goes to background; permission prompts can be inactive.
    if (state == AppLifecycleState.paused && _joined) {
      unawaited(_hangUp(pop: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_closing) {
      _closing = true;
      _timer?.cancel();
      final id = _id;
      if (id != null) unawaited(ApiService.leaveCall(id).catchError((_) {}));
      unawaited(_releaseMedia());
    }
    super.dispose();
  }

  Widget _action(
    IconData icon,
    String label,
    VoidCallback? onTap, {
    bool danger = false,
    bool active = false,
  }) {
    final c = context.dc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: danger
                ? c.danger
                : active
                ? c.accent
                : c.surfaceAlt,
            foregroundColor: danger || active ? Colors.white : c.ink,
            minimumSize: const Size(52, 52),
          ),
          onPressed: onTap,
          tooltip: label,
          icon: Icon(icon),
        ),
        const SizedBox(height: 5),
        Text(label, style: TextStyle(color: c.muted, fontSize: 11)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final title = widget.callId != null
        ? (_room?['title']?.toString() ?? widget.title)
        : widget.title;
    final people = _participants.where((p) => p['id'] != _myId).toList();
    final status =
        _error ??
        (_closing || _ended
            ? 'Panggilan berakhir'
            : _busy
            ? 'Menyiapkan panggilan…'
            : !_joined
            ? 'Panggilan masuk'
            : people.isEmpty
            ? 'Menunggu peserta…'
            : _peers.values.any((p) => p.connected)
            ? 'Terhubung · ${_participants.length} peserta'
            : 'Menghubungkan…');
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        title: Text(_video ? 'Panggilan video' : 'Panggilan suara'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: c.ink,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              status,
              style: TextStyle(color: _error != null ? c.warning : c.muted),
              textAlign: TextAlign.center,
            ),
            if (_connected != null)
              Text(
                '${DateTime.now().difference(_connected!).inMinutes}:${(DateTime.now().difference(_connected!).inSeconds % 60).toString().padLeft(2, "0")}',
                style: TextStyle(color: c.muted),
              ),
            const SizedBox(height: 18),
            Expanded(
              child: people.isEmpty && !_joined
                  ? Center(child: ChatAvatar(name: title, radius: 48))
                  : GridView.count(
                      crossAxisCount: people.length >= 2 ? 2 : 1,
                      childAspectRatio: people.length >= 2 ? 0.9 : 1.25,
                      padding: const EdgeInsets.all(12),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      children: [
                        if (_joined)
                          _tile(
                            'Kamu',
                            _renderReady ? _localView : null,
                            mirror: true,
                          ),
                        for (final p in people)
                          _tile(
                            p['name']?.toString() ?? 'Peserta',
                            _peers[p['id']]?.renderer,
                            photo: p['photo_url']?.toString(),
                          ),
                      ],
                    ),
            ),
            if (!_joined && !_busy && !_ended && !_closing && _error == null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _action(
                      Icons.call_end,
                      'Tolak',
                      () => _hangUp(),
                      danger: true,
                    ),
                    _action(
                      _video ? Icons.videocam : Icons.call,
                      'Terima',
                      () => _joinMedia(),
                      active: true,
                    ),
                  ],
                ),
              )
            else if (_joined && !_closing && !_ended)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    _action(_mic ? Icons.mic : Icons.mic_off, 'Mikrofon', () {
                      setState(() => _mic = !_mic);
                      for (final t
                          in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
                        t.enabled = _mic;
                      }
                    }, active: _mic),
                    if (_video)
                      _action(
                        _camera ? Icons.videocam : Icons.videocam_off,
                        'Kamera',
                        () {
                          setState(() => _camera = !_camera);
                          for (final t
                              in _local?.getVideoTracks() ??
                                  <MediaStreamTrack>[]) {
                            t.enabled = _camera;
                          }
                        },
                        active: _camera,
                      ),
                    if (_video)
                      _action(Icons.cameraswitch, 'Balik kamera', () {
                        final t = _local?.getVideoTracks();
                        if (t != null && t.isNotEmpty) {
                          unawaited(
                            Helper.switchCamera(t.first)
                                .then((_) {})
                                .catchError((_) {}),
                          );
                        }
                      }),
                    _action(
                      _speaker ? Icons.volume_up : Icons.hearing,
                      'Speaker',
                      () {
                        setState(() => _speaker = !_speaker);
                        unawaited(
                          Helper.setSpeakerphoneOn(_speaker).catchError((_) {}),
                        );
                      },
                      active: _speaker,
                    ),
                    _action(
                      Icons.call_end,
                      'Akhiri',
                      () => _hangUp(),
                      danger: true,
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(20),
                child: FilledButton(
                  onPressed: () => _hangUp(),
                  child: Text(_busy ? 'Batalkan' : 'Tutup'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    String name,
    RTCVideoRenderer? view, {
    bool mirror = false,
    String? photo,
  }) {
    final c = context.dc;
    final show =
        _video &&
        view != null &&
        view.srcObject != null &&
        (!mirror || _camera);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: c.surface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (show)
              RTCVideoView(
                view,
                mirror: mirror,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              Center(
                child: ChatAvatar(name: name, photoUrl: photo, radius: 34),
              ),
            Positioned(
              bottom: 8,
              left: 8,
              right: 8,
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.ink,
                  fontWeight: FontWeight.w700,
                  shadows: [Shadow(color: c.bg, blurRadius: 5)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
