import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

/// Layanan autentikasi terpusat (Email/Password & Google Sign-In).
class AuthService {
  static const String _iosClientId =
      '194613325888-ndtb05n784fljcvqt01fiorrmmpeui6m.apps.googleusercontent.com';
  static const String _webServerClientId =
      '194613325888-tnfd6q2spa1gp5citjof3ntsb4ibom63.apps.googleusercontent.com';

  static bool _googleInitialized = false;

  static Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized || kIsWeb) return;
    final isApple = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    await GoogleSignIn.instance.initialize(
      clientId: isApple ? _iosClientId : null,
      serverClientId: _webServerClientId,
    );
    _googleInitialized = true;
  }

  /// Login atau otomatis Register menggunakan akun Google.
  /// Mengembalikan `null` jika pengguna membatalkan popup Google.
  static Future<UserCredential?> signInWithGoogle() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      return FirebaseAuth.instance.signInWithPopup(provider);
    }

    await _ensureGoogleInitialized();

    try {
      final GoogleSignInAccount account =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = account.authentication;
      final String? idToken = googleAuth.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw FirebaseAuthException(
          code: 'missing-google-id-token',
          message: 'Gagal mendapatkan ID Token dari Google.',
        );
      }

      final credential = GoogleAuthProvider.credential(
        idToken: idToken,
      );
      return await FirebaseAuth.instance.signInWithCredential(credential);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      rethrow;
    }
  }

  /// Daftar akun baru dengan Email & Password.
  static Future<UserCredential> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    if (displayName != null &&
        displayName.trim().isNotEmpty &&
        cred.user != null) {
      await cred.user!.updateDisplayName(displayName.trim());
      await cred.user!.reload();
    }
    return cred;
  }

  /// Keluar dari Firebase dan sesi Google Sign-In agar bisa ganti akun.
  static Future<void> signOut() async {
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    await FirebaseAuth.instance.signOut();
  }
}
