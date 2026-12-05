import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'lobby_screen.dart';
import 'login_screen.dart';

/// Screen 1 — Start screen on the `844 x 390` notebook stage.
class SplashScreen extends StatelessWidget {
  final bool Function()? hasActiveSessionOverride;

  const SplashScreen({super.key, this.hasActiveSessionOverride});

  bool _hasActiveSession() {
    if (hasActiveSessionOverride != null) {
      return hasActiveSessionOverride!();
    }
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  void _handleStart(BuildContext context) {
    final Widget destination = _hasActiveSession()
        ? const LobbyScreen()
        : const LoginScreen();
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => destination));
  }

  @override
  Widget build(BuildContext context) {
    return NotebookStage(
      children: [
        Positioned(
          left: 222,
          top: 84,
          width: 400,
          height: 84,
          child: Transform.rotate(
            angle: -1.2 * math.pi / 180.0,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Positioned.fill(
                  child: CustomPaint(painter: _HighlighterBandPainter()),
                ),
                Text(
                  'RAJA RANI',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.kalam(
                    fontSize: 54,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: AppColors.inkNavy,
                    height: 1.0,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 186,
          child: Text(
            'Six chits. One secret court.',
            textAlign: TextAlign.center,
            style: GoogleFonts.caveat(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
              color: AppColors.captionGrey,
              height: 1.1,
            ),
          ),
        ),
        Positioned(
          left: 322,
          top: 268,
          width: 200,
          height: 60,
          child: NotebookCard(
            width: 200,
            height: 60,
            hatch: NotebookHatchStyle.green,
            rotationDegrees: -1.0,
            onTap: () => _handleStart(context),
            child: Center(
              child: Text(
                'Start',
                style: GoogleFonts.kalam(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.inkNavy,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HighlighterBandPainter extends CustomPainter {
  const _HighlighterBandPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = AppColors.hatchYellowDark
      ..style = PaintingStyle.fill;

    final innerFill = Paint()
      ..color = AppColors.hatchYellowLight.withValues(alpha: 0.6)
      ..style = PaintingStyle.fill;

    final w = size.width;
    final h = size.height;

    final path = Path()
      ..moveTo(8, 10)
      ..quadraticBezierTo(w * 0.45, 2, w - 6, 8)
      ..quadraticBezierTo(w, h * 0.50, w - 10, h - 8)
      ..quadraticBezierTo(w * 0.52, h - 2, 10, h - 10)
      ..quadraticBezierTo(2, h * 0.48, 8, 10)
      ..close();

    canvas.drawPath(path, fill);

    final innerRect = RRect.fromLTRBR(
      14,
      14,
      w - 14,
      h - 14,
      const Radius.circular(8),
    );
    canvas.drawRRect(innerRect, innerFill);
  }

  @override
  bool shouldRepaint(covariant _HighlighterBandPainter oldDelegate) => false;
}
