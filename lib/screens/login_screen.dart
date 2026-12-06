import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/google_auth_helper.dart';
import '../services/user_profile_service.dart';
import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'lobby_screen.dart';

/// Screen 2 — Login screen on the `844 x 390` notebook stage.
class LoginScreen extends StatefulWidget {
  final Future<void> Function()? onGuestSignIn;
  final Future<String?> Function()? onGoogleSignIn;

  const LoginScreen({
    super.key,
    this.onGuestSignIn,
    this.onGoogleSignIn,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _underlineController;
  late final Animation<double> _underlineProgress;
  bool _isGoogleSigningIn = false;
  bool _isGuestSigningIn = false;

  bool get _isBusy => _isGoogleSigningIn || _isGuestSigningIn;

  @override
  void initState() {
    super.initState();
    _underlineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _underlineProgress = CurvedAnimation(
      parent: _underlineController,
      curve: Curves.easeOutCubic,
    );
    _underlineController.forward();
  }

  @override
  void dispose() {
    _underlineController.dispose();
    super.dispose();
  }

  Future<String?> _signInWithGoogleWeb() async {
    final auth = FirebaseAuth.instance;
    final provider = GoogleAuthProvider();
    final currentUser = auth.currentUser;
    late final UserCredential userCredential;

    if (currentUser != null && currentUser.isAnonymous) {
      try {
        userCredential = await currentUser.linkWithPopup(provider);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'credential-already-in-use' ||
            e.code == 'email-already-in-use') {
          if (e.credential != null) {
            userCredential = await auth.signInWithCredential(e.credential!);
          } else {
            userCredential = await auth.signInWithPopup(provider);
          }
        } else {
          rethrow;
        }
      }
    } else {
      userCredential = await auth.signInWithPopup(provider);
    }

    return userCredential.user?.displayName;
  }

  Future<String?> _signInWithGoogleMobile() async {
    await GoogleAuthHelper.ensureInitialized();
    const scopes = <String>['email', 'profile', 'openid'];
    final GoogleSignInAccount googleUser = await GoogleSignIn.instance
        .authenticate(scopeHint: const <String>['email', 'profile']);
    final String? idToken = googleUser.authentication.idToken;
    GoogleSignInClientAuthorization? authorization = await googleUser
        .authorizationClient
        .authorizationForScopes(scopes);
    authorization ??= await googleUser.authorizationClient.authorizeScopes(
      scopes,
    );
    final String accessToken = authorization.accessToken;

    if (idToken == null || idToken.isEmpty) {
      throw FirebaseAuthException(
        code: 'missing-id-token',
        message: 'Google account did not return an ID token.',
      );
    }

    final credential = GoogleAuthProvider.credential(
      idToken: idToken,
      accessToken: accessToken,
    );

    final auth = FirebaseAuth.instance;
    final currentUser = auth.currentUser;
    late final UserCredential userCredential;

    if (currentUser != null && currentUser.isAnonymous) {
      try {
        userCredential = await currentUser.linkWithCredential(credential);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'credential-already-in-use' ||
            e.code == 'email-already-in-use') {
          userCredential = await auth.signInWithCredential(credential);
        } else {
          rethrow;
        }
      }
    } else {
      userCredential = await auth.signInWithCredential(credential);
    }

    return userCredential.user?.displayName ?? googleUser.displayName;
  }

  String? _messageForFirebaseAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'user-cancelled':
        return null;
      case 'popup-blocked':
        return 'Popup was blocked by your browser. Please allow popups and try again.';
      case 'network-request-failed':
        return 'Network error. Check your internet connection and try again.';
      case 'operation-not-allowed':
        return 'Google sign-in is not enabled yet in Firebase.';
      case 'unauthorized-domain':
        return 'This domain is not authorized for Google sign-in.';
      case 'user-disabled':
        return 'This Google account has been disabled.';
      default:
        return 'Google sign-in failed (${e.code}). Please try again.';
    }
  }

  String? _messageForGoogleSignInException(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
        return null;
      case GoogleSignInExceptionCode.interrupted:
        return 'Google sign-in was interrupted. Please try again.';
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Google sign-in is not configured for this build.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Unable to open Google sign-in prompt right now.';
      default:
        return 'Google sign-in failed (${e.code.name}). Please try again.';
    }
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isBusy) return;
    setState(() => _isGoogleSigningIn = true);
    try {
      final String? rawDisplayName;
      if (widget.onGoogleSignIn != null) {
        rawDisplayName = await widget.onGoogleSignIn!();
      } else if (kIsWeb) {
        rawDisplayName = await _signInWithGoogleWeb();
      } else {
        rawDisplayName = await _signInWithGoogleMobile();
      }

      if (widget.onGoogleSignIn == null) {
        final profile = await UserProfileService().ensureProfile(
          preferredDisplayName: rawDisplayName,
          isGuest: false,
        );
        if (profile != null) {
          PlayerSessionStore.updateFromProfile(profile);
        }
      } else if (!PlayerSessionStore.hasCustomName && rawDisplayName != null) {
        final trimmed = rawDisplayName.trim();
        if (trimmed.isNotEmpty) {
          PlayerSessionStore.setPlayerName(trimmed);
        }
      }

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LobbyScreen()),
      );
    } on GoogleSignInException catch (e) {
      if (!mounted) return;
      final msg = _messageForGoogleSignInException(e);
      if (msg != null) {
        showNotebookSnackBar(context, msg, isError: true);
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final msg = _messageForFirebaseAuthException(e);
      if (msg != null) {
        showNotebookSnackBar(context, msg, isError: true);
      }
    } catch (_) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        'Could not complete Google sign-in. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isGoogleSigningIn = false);
    }
  }

  Future<void> _handleGuestSignIn() async {
    if (_isBusy) return;
    setState(() => _isGuestSigningIn = true);
    try {
      if (widget.onGuestSignIn != null) {
        await widget.onGuestSignIn!();
      } else {
        await FirebaseAuth.instance.signInAnonymously();
        final profile = await UserProfileService().ensureProfile(isGuest: true);
        if (profile != null) {
          PlayerSessionStore.updateFromProfile(profile);
        }
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LobbyScreen()),
      );
    } catch (_) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        'Could not sign in as guest. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isGuestSigningIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotebookStage(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 96,
          child: Center(
            child: Text(
              'login',
              style: GoogleFonts.kalam(
                fontSize: 48,
                fontWeight: FontWeight.w800,
                color: AppColors.inkNavy,
                height: 1.0,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 152,
          child: Center(
            child: AnimatedBuilder(
              animation: _underlineProgress,
              builder: (context, _) => CustomPaint(
                size: const Size(100, 8),
                painter: _AnimatedRedUnderlinePainter(_underlineProgress.value),
              ),
            ),
          ),
        ),
        Positioned(
          left: 262,
          top: 184,
          width: 320,
          height: 60,
          child: NotebookCard(
            width: 320,
            height: 60,
            backgroundColor: AppColors.cardWhite,
            rotationDegrees: -0.6,
            enabled: !_isBusy,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onTap: _handleGoogleSignIn,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isGoogleSigningIn)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.inkNavy,
                    ),
                  )
                else
                  const CustomPaint(
                    size: Size(22, 22),
                    painter: GoogleMarkPainter(),
                  ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _isGoogleSigningIn
                          ? 'Signing in...'
                          : 'Continue with Google',
                      style: GoogleFonts.kalam(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkNavy,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 302,
          top: 262,
          width: 240,
          height: 52,
          child: NotebookCard(
            width: 240,
            height: 52,
            hatch: NotebookHatchStyle.blue,
            rotationDegrees: 0.6,
            enabled: !_isBusy,
            onTap: _handleGuestSignIn,
            child: Center(
              child: Text(
                _isGuestSigningIn ? 'Signing in...' : 'Play as guest',
                style: GoogleFonts.kalam(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.inkNavy,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedRedUnderlinePainter extends CustomPainter {
  final double progress;

  const _AnimatedRedUnderlinePainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * progress.clamp(0.0, 1.0);
    if (width <= 0) return;

    final startX = (size.width - width) / 2;
    final paint = Paint()
      ..color = AppColors.marginCrimson
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..moveTo(startX, size.height * 0.55)
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 0.25,
        startX + width,
        size.height * 0.58,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AnimatedRedUnderlinePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
