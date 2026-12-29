import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api/api_service.dart';

/// One foreground lease per running installation; no background presence tracking.
class PresenceService with WidgetsBindingObserver {
  PresenceService._();
  static final instance = PresenceService._();
  final String _session = List.generate(
    16,
    (_) => Random.secure().nextInt(256),
  ).map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  Timer? _timer;
  StreamSubscription<User?>? _auth;
  bool _active = false;
  bool _started = false;
  Future<void> _queue = Future.value();

  void start() {
    if (_started) return;
    _started = true;
    ApiService.presenceSession = _session;
    WidgetsBinding.instance.addObserver(this);
    _active =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null && _active) unawaited(_send(true));
    });
    _timer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (_active && FirebaseAuth.instance.currentUser != null) {
        unawaited(_send(true));
      }
    });
  }

  Future<void> _send(bool active) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Future.value();
    _queue = _queue.then((_) async {
      if (FirebaseAuth.instance.currentUser?.uid != uid) return;
      // Skip a queued heartbeat if the application was paused in the meantime.
      if (active && !_active) return;
      try {
        await ApiService.setPresence(_session, active);
      } catch (_) {}
    });
    return _queue;
  }

  Future<void> offline() async {
    _active = false;
    await _send(false);
  }

  void onlineAfterLogin() {
    _active =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_active) unawaited(_send(true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _active = true;
      unawaited(_send(true));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_active) {
        _active = false;
        unawaited(_send(false));
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    _auth?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }
}
