import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:login_firebase/auth_service.dart';
import 'package:login_firebase/firebase_options.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/presence_service.dart';
import 'package:login_firebase/screens/dashboard_screen.dart';
import 'package:login_firebase/splash_screen.dart';
import 'package:login_firebase/theme/app_theme.dart';

const String kStudentName = 'Fikri Bintang Purnomo';
const String kStudentNim = '1122140142';
const String kStudentClass = 'TI 24 SH SE';
const String kProfileAsset = 'assets/images/profile_biru.jpg';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Wajib didaftarkan sebelum runApp() untuk menangani pesan background/terminated.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool('temporarySession') == true) {
    await AuthService.signOut();
    await prefs.remove('temporarySession');
  }

  // Muat mode tema tersimpan (light / dark) sebelum UI tampil.
  await ThemeController.load();

  runApp(const MyApp());
  PresenceService.instance.start();

  // Inisialisasi izin notifikasi, channel Android, token, dan listener FCM.
  await NotificationService.init();
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.mode,
      builder: (context, mode, _) => MaterialApp(
        title: 'Latihan Firebase - $kStudentNim',
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        themeAnimationDuration: const Duration(milliseconds: 280),
        home: const SplashScreen(),
      ),
    );
  }
}

/// Penyaring state autentikasi Firebase secara real-time.
class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            body: Center(
              child: CupertinoActivityIndicator(
                radius: 13,
                color: context.dc.faint,
              ),
            ),
          );
        }
        if (snapshot.hasData) {
          // [Materi 9] Dashboard baru yang terhubung ke backend API
          return DashboardScreen(
            key: ValueKey(snapshot.data!.uid), // ganti akun → layar baru
            user: snapshot.data!,
          );
        }
        return const LoginScreen();
      },
    );
  }
}

/// Halaman Login Firebase Authentication.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isRegisterMode = false;
  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _obscurePassword = true;
  bool _rememberLogin = true;
  String? _errorMessage;

  bool get _busy => _isLoading || _isGoogleLoading;

  Future<void> _submitEmailAuth() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = 'Email dan password wajib diisi.';
      });
      return;
    }

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _errorMessage = 'Format email tidak valid.');
      return;
    }
    if (_isRegisterMode && password.length < 6) {
      setState(() {
        _errorMessage = 'Password minimal 6 karakter.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        'temporarySession',
        !_isRegisterMode && !_rememberLogin,
      );
      if (_isRegisterMode) {
        await AuthService.registerWithEmail(
          email: email,
          password: password,
          displayName: name,
        );
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      }
    } on FirebaseAuthException catch (e) {
      setState(() {
        _errorMessage =
            e.message ??
            (_isRegisterMode
                ? 'Terjadi kesalahan saat mendaftar.'
                : 'Terjadi kesalahan saat login.');
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal terhubung ke Firebase: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('temporarySession');
      final credential = await AuthService.signInWithGoogle();
      if (credential == null) {
        // User membatalkan pilihan akun Google
        return;
      }
    } on FirebaseAuthException catch (e) {
      setState(() {
        _errorMessage = e.message ?? 'Gagal masuk dengan Google (${e.code}).';
      });
    } on GoogleSignInException catch (e) {
      setState(() {
        _errorMessage =
            e.description ?? 'Google Sign-In gagal (${e.code.name}).';
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal masuk dengan Google: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      body: Stack(
        children: [
          // Latar gradasi blurple ala halaman login Discord
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: context.isDark
                      ? const [Color(0xFF404EED), Color(0xFF1E1F22)]
                      : const [Color(0xFF5865F2), Color(0xFFE0E3FF)],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Stack(
              children: [
                const Positioned(top: 4, right: 4, child: _LoginThemeToggle()),
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                        decoration: BoxDecoration(
                          color: context.isDark
                              ? const Color(0xFF313338)
                              : c.surface,
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x26000000),
                              blurRadius: 12,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: c.accent,
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                child: const Icon(
                                  Icons.forum_rounded,
                                  size: 30,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              _isRegisterMode
                                  ? 'Buat akun baru'
                                  : 'Selamat datang kembali!',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _isRegisterMode
                                  ? 'Daftar dengan email atau akun Google.'
                                  : 'Senang melihatmu lagi. Masuk untuk lanjut.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14, color: c.muted),
                            ),
                            const SizedBox(height: 24),
                            if (_errorMessage != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: c.dangerSoft,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      size: 18,
                                      color: c.danger,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _errorMessage!,
                                        style: TextStyle(
                                          color: c.danger,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (_isRegisterMode) ...[
                              _fieldLabel('NAMA LENGKAP'),
                              TextField(
                                controller: _nameController,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                style: TextStyle(color: c.ink),
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(
                                    Icons.person_outline_rounded,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            _fieldLabel('EMAIL', required: true),
                            Semantics(
                              identifier: 'login_email',
                              child: TextField(
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                style: TextStyle(color: c.ink),
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(
                                    Icons.alternate_email_rounded,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            _fieldLabel('PASSWORD', required: true),
                            Semantics(
                              identifier: 'login_password',
                              child: TextField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                style: TextStyle(color: c.ink),
                                onSubmitted: (_) =>
                                    _busy ? null : _submitEmailAuth(),
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(
                                    Icons.lock_outline_rounded,
                                  ),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!_isRegisterMode) ...[
                              const SizedBox(height: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: _busy
                                    ? null
                                    : () => setState(
                                        () => _rememberLogin = !_rememberLogin,
                                      ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Checkbox(
                                        value: _rememberLogin,
                                        onChanged: _busy
                                            ? null
                                            : (v) => setState(
                                                () =>
                                                    _rememberLogin = v ?? false,
                                              ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Ingat saya',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                            Text(
                                              'Tetap masuk di perangkat ini',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: c.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: _busy ? null : _submitEmailAuth,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                disabledBackgroundColor: c.accent.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                              child: _isLoading
                                  ? const CupertinoActivityIndicator(
                                      radius: 10,
                                      color: Colors.white,
                                    )
                                  : Text(_isRegisterMode ? 'Daftar' : 'Masuk'),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: c.faint.withValues(alpha: 0.25),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'ATAU',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: c.faint,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    color: c.faint.withValues(alpha: 0.25),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: _busy ? null : _signInWithGoogle,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                side: BorderSide(
                                  color: c.faint.withValues(alpha: 0.3),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                backgroundColor: context.isDark
                                    ? const Color(0xFF2B2D31)
                                    : Colors.white,
                                foregroundColor: c.ink,
                              ),
                              child: _isGoogleLoading
                                  ? CupertinoActivityIndicator(
                                      radius: 10,
                                      color: c.ink,
                                    )
                                  : Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const _GoogleGLogo(size: 18),
                                        const SizedBox(width: 10),
                                        Text(
                                          _isRegisterMode
                                              ? 'Daftar dengan Google'
                                              : 'Lanjutkan dengan Google',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _isRegisterMode
                                      ? 'Sudah punya akun?'
                                      : 'Belum punya akun?',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.muted,
                                  ),
                                ),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() {
                                          _isRegisterMode = !_isRegisterMode;
                                          _errorMessage = null;
                                        }),
                                  child: Text(
                                    _isRegisterMode ? 'Masuk' : 'Daftar',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: c.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Firebase Auth & Cloud Messaging • Global Institute',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: c.faint, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(String text, {bool required = false}) {
    final c = context.dc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 2),
      child: Text.rich(
        TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: c.muted,
          ),
          children: [
            if (required)
              TextSpan(
                text: ' *',
                style: TextStyle(color: c.danger),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoginThemeToggle extends StatelessWidget {
  const _LoginThemeToggle();

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return IconButton(
      tooltip: dark ? 'Mode terang' : 'Mode gelap',
      onPressed: () => ThemeController.toggle(context),
      icon: Icon(
        dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
        color: Colors.white,
      ),
    );
  }
}

/// Logo Google "G" 4-warna tanpa perlu asset eksternal.
class _GoogleGLogo extends StatelessWidget {
  final double size;
  const _GoogleGLogo({this.size = 18});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _GoogleGPainter());
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.width * 0.2;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (size.width - strokeWidth) / 2,
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    // Merah (atas)
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.75, false, paint);

    // Kuning (kiri)
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.55, 1.18, false, paint);

    // Hijau (bawah)
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.78, 1.77, false, paint);

    // Biru (kanan)
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.1, 0.92, false, paint);

    // Garis horizontal biru ke tengah
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;
    final cy = size.height / 2;
    canvas.drawLine(
      Offset(size.width * 0.5, cy),
      Offset(size.width * 0.96, cy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
