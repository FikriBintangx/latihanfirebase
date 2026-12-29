import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/firebase_options.dart';
import 'package:login_firebase/notification_detail_screen.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/screens/call_screen.dart';

/// Kunci global Navigator, supaya kita bisa pindah halaman
/// dari luar widget (misalnya saat notifikasi di-klik).
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// HANDLER BACKGROUND / TERMINATED
/// - Wajib fungsi top-level (di luar class).
/// - Wajib diberi @pragma('vm:entry-point') agar tidak dibuang saat build release.
/// - Dipanggil saat pesan masuk ketika aplikasi di background / mati.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  debugPrint('[FCM] Pesan BACKGROUND: ${message.messageId}');
  debugPrint('[FCM] Data: ${message.data}');
  // Catatan: notifikasi di system tray sudah ditampilkan otomatis oleh
  // Android jika payload memiliki bagian "notification".
}

class NotificationService {
  NotificationService._();

  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotif =
      FlutterLocalNotificationsPlugin();

  static const String defaultTopic = 'kelas';
  static final ValueNotifier<bool> isSubscribedKelas = ValueNotifier<bool>(
    true,
  );

  static Future<void> toggleTopicSubscription() async {
    if (isSubscribedKelas.value) {
      await _messaging.unsubscribeFromTopic(defaultTopic);
      isSubscribedKelas.value = false;
    } else {
      await _messaging.subscribeToTopic(defaultTopic);
      isSubscribedKelas.value = true;
    }
  }

  /// [Materi 10] ID ruang chat yang sedang dibuka agar tidak memunculkan pop-up.
  static int? activeChatId;

  /// [Materi 9] Siaran "ada pesan baru masuk saat aplikasi dibuka".
  /// Dashboard mendengarkan stream ini untuk memperbarui badge kotak masuk.
  static final StreamController<RemoteMessage> _foregroundController =
      StreamController<RemoteMessage>.broadcast();
  static Stream<RemoteMessage> get onForegroundMessage =>
      _foregroundController.stream;

  /// [Materi 9] Ambil FCM token HP ini (untuk didaftarkan ke backend).
  static Future<String?> getToken() async {
    try {
      // ignore: deprecated_member_use
      return await _messaging.getToken().timeout(
        const Duration(seconds: 8),
        onTimeout: () => null,
      );
    } catch (e) {
      debugPrint('[FCM] Gagal mengambil token: $e');
      return null;
    }
  }

  static Timer? _callTimer;
  static bool _checkingCall = false;
  static Future<void> _checkIncomingCall() async {
    if (_checkingCall ||
        CallScreen.isShowing ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        FirebaseAuth.instance.currentUser == null) {
      return;
    }
    _checkingCall = true;
    try {
      final call = await ApiService.incomingCall();
      final nav = navigatorKey.currentState;
      if (call != null && nav != null && !CallScreen.isShowing) {
        unawaited(
          CallScreen.present(
            nav,
            callId: call['id'],
            title: call['title'],
            video: call['video'] == true,
          ),
        );
      }
    } catch (_) {
      // Backend may be offline; polling will retry only while app is active.
    } finally {
      _checkingCall = false;
    }
  }

  /// Channel Android (Android 8+ wajib punya channel).
  /// ID ini HARUS sama dengan yang ada di AndroidManifest.xml
  /// dan di payload Postman ("channel_id").
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'high_importance_channel', // id
    'Notifikasi Penting', // nama yang terlihat di pengaturan HP
    description: 'Channel untuk notifikasi dari Firebase Cloud Messaging',
    importance: Importance.max,
  );

  static Future<void> init() async {
    // 1. Minta izin notifikasi (Android 13+ akan muncul dialog izin)
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    debugPrint('[FCM] Status izin: ${settings.authorizationStatus}');

    // 2. Inisialisasi flutter_local_notifications + buat channel
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _localNotif.initialize(
      settings: const InitializationSettings(android: androidInit),
      // Dipanggil saat notifikasi LOKAL (foreground) di-klik
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload != null) {
          _openDetail(jsonDecode(response.payload!) as Map<String, dynamic>);
        }
      },
    );
    await _localNotif
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    // 3. Ambil FCM Token (alamat tujuan notifikasi untuk device ini)
    try {
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      debugPrint('[FCM] TOKEN: $token');
    } catch (e) {
      debugPrint('[FCM] Gagal mengambil token: $e');
    }
    // ignore: deprecated_member_use
    _messaging.onTokenRefresh.listen((newToken) async {
      debugPrint('[FCM] TOKEN BARU: $newToken');
      // [Materi 9] Token berganti → beri tahu backend (jika sedang login)
      if (FirebaseAuth.instance.currentUser != null) {
        try {
          await ApiService.registerDevice(newToken);
        } on ApiException catch (e) {
          debugPrint('[API] Gagal memperbarui token: $e');
        }
      }
    });

    // 4. Subscribe ke topic "kelas" (untuk kirim ke banyak device sekaligus)
    await _messaging.subscribeToTopic('kelas');

    // 5. FOREGROUND: pesan masuk saat aplikasi sedang dibuka
    FirebaseMessaging.onMessage.listen(_showForegroundNotification);
    _callTimer?.cancel();
    _callTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _checkIncomingCall(),
    );

    // 6. BACKGROUND -> klik notifikasi -> aplikasi kembali terbuka
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint('[FCM] Dibuka dari BACKGROUND');
      _openDetail(_messageToMap(message));
    });

    // 7. TERMINATED -> klik notifikasi -> aplikasi dijalankan dari awal
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      debugPrint('[FCM] Dibuka dari kondisi MATI (terminated)');
      _openDetail(_messageToMap(initialMessage));
    }

    // 8. (Tambahan) Aplikasi dibuka dari notifikasi LOKAL saat app sudah mati
    final launchDetails = await _localNotif.getNotificationAppLaunchDetails();
    final payload = launchDetails?.notificationResponse?.payload;
    if ((launchDetails?.didNotificationLaunchApp ?? false) && payload != null) {
      _openDetail(jsonDecode(payload) as Map<String, dynamic>);
    }
  }

  /// Menampilkan notifikasi saat aplikasi di FOREGROUND.
  /// Android TIDAK menampilkan notifikasi FCM secara otomatis
  /// jika aplikasi sedang dibuka, jadi kita tampilkan sendiri.
  static Future<void> _showForegroundNotification(RemoteMessage message) async {
    debugPrint('[FCM] Pesan FOREGROUND: ${message.notification?.title}');
    _foregroundController.add(message); // [Materi 9]
    final data = message.data;
    if (data['type'] == 'call') {
      unawaited(_checkIncomingCall());
      return;
    }
    if (data['type'] == 'chat_read') return;
    if (data['type'] == 'chat') {
      final cid = int.tryParse(data['chat_id']?.toString() ?? '');
      if (cid != null && cid == activeChatId) return;
    }
    final notification = message.notification;
    if (notification == null) return;

    await _localNotif.show(
      id: notification.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
      payload: jsonEncode(_messageToMap(message)),
    );
  }

  /// Gabungkan title, body, dan data menjadi satu Map.
  static Map<String, dynamic> _messageToMap(RemoteMessage message) {
    return {
      'title': message.notification?.title ?? '-',
      'body': message.notification?.body ?? '-',
      ...message.data,
    };
  }

  /// Buka halaman detail notifikasi atau ruang chat ([Materi 10]).
  static void _openDetail(Map<String, dynamic> data) {
    void push() {
      if (data['type'] == 'call') {
        final id = data['call_id']?.toString();
        final nav = navigatorKey.currentState;
        if (id != null &&
            nav != null &&
            FirebaseAuth.instance.currentUser != null) {
          unawaited(
            CallScreen.present(
              nav,
              callId: id,
              title: 'Panggilan masuk',
              video: data['video'] == 'true',
            ),
          );
        }
        return;
      }
      if (data['type'] == 'chat') {
        final chatId = int.tryParse(data['chat_id']?.toString() ?? '');
        if (chatId != null) {
          final title =
              data['chat_title']?.toString() ??
              data['sender_name']?.toString() ??
              'Chat';
          navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => ChatRoomScreen(
                chatId: chatId,
                title: title,
                isGroup: data['chat_type'] == 'group',
                memberCount:
                    int.tryParse(data['member_count']?.toString() ?? '') ?? 2,
              ),
            ),
          );
          return;
        }
      }
      navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => NotificationDetailScreen(data: data)),
      );
    }

    // Jika Navigator belum siap (aplikasi baru start), tunggu frame pertama.
    if (navigatorKey.currentState != null) {
      push();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => push());
    }
  }
}
