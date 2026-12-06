import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Coordinates `google_sign_in` v7.x singleton initialization and Firebase sign-out.
class GoogleAuthHelper {
  static Future<void>? _initFuture;
  static bool _initialized = false;

  /// Ensures `GoogleSignIn.instance.initialize()` is called at most once.
  static Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= GoogleSignIn.instance.initialize().then((_) {
      _initialized = true;
    }).catchError((Object error) {
      _initFuture = null;
      throw error;
    });
  }

  /// Signs out from Google (if initialized on mobile) and Firebase Auth.
  static Future<void> signOut({FirebaseAuth? auth}) async {
    if (!kIsWeb && _initialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    try {
      await (auth ?? FirebaseAuth.instance).signOut();
    } catch (_) {}
  }
}
