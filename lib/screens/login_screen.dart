import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'lobby_screen.dart';

/// Screen 2 — Login screen on the `844 x 390` notebook stage.
class LoginScreen extends StatefulWidget {
  final Future<void> Function()? onGuestSignIn;

  const LoginScreen({super.key, this.onGuestSignIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _underlineController;
  late final Animation<double> _underlineProgress;
  bool _isSigningIn = false;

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

  void _handleGoogleSignIn() {
    // TODO: Wire Firebase Google Sign-In
    showNotebookSnackBar(context, 'Google sign-in coming soon');
  }

  Future<void> _handleGuestSignIn() async {
    if (_isSigningIn) return;
    setState(() => _isSigningIn = true);
    try {
      if (widget.onGuestSignIn != null) {
        await widget.onGuestSignIn!();
      } else {
        await FirebaseAuth.instance.signInAnonymously();
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LobbyScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        'Could not sign in as guest: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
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
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onTap: _handleGoogleSignIn,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CustomPaint(
                  size: Size(22, 22),
                  painter: GoogleMarkPainter(),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Continue with Google',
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
            enabled: !_isSigningIn,
            onTap: _handleGuestSignIn,
            child: Center(
              child: Text(
                _isSigningIn ? 'Signing in...' : 'Play as guest',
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
