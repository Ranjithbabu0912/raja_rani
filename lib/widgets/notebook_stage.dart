import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/economy.dart';
import '../models/user_profile.dart';
import '../models/voice_config.dart';
import '../screens/login_screen.dart';
import '../services/google_auth_helper.dart';
import '../services/user_profile_service.dart';
import '../services/voice_service.dart';
import '../services/wallet_service.dart';
import '../utils/app_theme.dart';
import '../utils/dev_mode.dart';

/// Thin in-memory cache of the active user's persisted profile (`users/{uid}`).
class PlayerSessionStore {
  static final ValueNotifier<String?> uid = ValueNotifier<String?>(null);
  static final ValueNotifier<String> playerName = ValueNotifier<String>('');
  static final ValueNotifier<int> balance = ValueNotifier<int>(
    kWelcomeBalance,
  );
  static final ValueNotifier<String> coinsText = ValueNotifier<String>(
    '$kWelcomeBalance',
  );
  static final ValueNotifier<String?> activeRoomId = ValueNotifier<String?>(
    null,
  );

  static bool get hasName => playerName.value.trim().isNotEmpty;

  static bool get hasCustomName {
    final trimmed = playerName.value.trim();
    return trimmed.isNotEmpty && trimmed != 'Guest';
  }

  static String get effectiveName {
    final trimmed = playerName.value.trim();
    return trimmed.isEmpty ? 'Guest' : trimmed;
  }

  static void setPlayerName(String name) {
    playerName.value = name.trim();
  }

  static void setBalance(int value) {
    balance.value = value;
    coinsText.value = '$value';
  }

  static void setActiveRoomId(String? roomId) {
    activeRoomId.value = roomId;
  }

  static void updateFromProfile(UserProfile profile) {
    if (uid.value != profile.uid) uid.value = profile.uid;
    if (playerName.value != profile.displayName) {
      playerName.value = profile.displayName;
    }
    if (balance.value != profile.balance) {
      balance.value = profile.balance;
    }
    final nextCoins = '${profile.balance}';
    if (coinsText.value != nextCoins) coinsText.value = nextCoins;
    if (activeRoomId.value != profile.activeRoomId) {
      activeRoomId.value = profile.activeRoomId;
    }
  }

  static void clear() {
    uid.value = null;
    playerName.value = '';
    balance.value = kWelcomeBalance;
    coinsText.value = '$kWelcomeBalance';
    activeRoomId.value = null;
  }
}

/// Backwards-compatible alias to session-scoped [DevMode].
typedef DevModeStore = DevMode;

/// Hatched pencil-fill color styles defined by the notebook design tokens.
enum NotebookHatchStyle { none, green, blue, yellow }

/// Logical dimensions of the landscape notebook canvas.
const double kNotebookStageWidth = 844.0;
const double kNotebookStageHeight = 390.0;

/// Fullscreen landscape notebook stage scaled inside `FittedBox(fit: BoxFit.contain)`
/// on an `844 x 390` logical canvas over the `#E5DFD3` desk backdrop.
class NotebookStage extends StatelessWidget {
  final List<Widget> children;
  final Widget? floatingDebugChip;
  final bool debugChipAtBottomLeft;
  final Widget? modalOverlay;
  final bool resizeToAvoidBottomInset;

  const NotebookStage({
    super.key,
    required this.children,
    this.floatingDebugChip,
    this.debugChipAtBottomLeft = false,
    this.modalOverlay,
    this.resizeToAvoidBottomInset = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.deskBackdrop,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: SafeArea(
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: Container(
              width: kNotebookStageWidth,
              height: kNotebookStageHeight,
              decoration: const BoxDecoration(
                color: AppColors.notebookPaper,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x28000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    const Positioned.fill(
                      child: CustomPaint(painter: _NotebookStagePaperPainter()),
                    ),
                    ...children,
                    if (floatingDebugChip != null)
                      ValueListenableBuilder<bool>(
                        valueListenable: DevMode.enabled,
                        builder: (context, isDevOn, _) {
                          if (!isDevOn) return const SizedBox.shrink();
                          return debugChipAtBottomLeft
                              ? Positioned(
                                  left: 56,
                                  bottom: 10,
                                  child: floatingDebugChip!,
                                )
                              : Positioned(
                                  top: 8,
                                  left: 266,
                                  right: 256,
                                  child: Center(child: floatingDebugChip!),
                                );
                        },
                      ),
                    if (modalOverlay != null) Positioned.fill(child: modalOverlay!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotebookStagePaperPainter extends CustomPainter {
  const _NotebookStagePaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = AppColors.notebookPaper;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final rulePaint = Paint()
      ..color = AppColors.notebookLine
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    for (double y = 32.0; y < size.height; y += 32.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rulePaint);
    }

    final marginPaint = Paint()
      ..color = AppColors.marginCrimson
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    canvas.drawLine(const Offset(40, 0), Offset(40, size.height), marginPaint);
    canvas.drawLine(const Offset(45, 0), Offset(45, size.height), marginPaint);
  }

  @override
  bool shouldRepaint(covariant _NotebookStagePaperPainter oldDelegate) => false;
}

/// 45-degree diagonal 4px hatched pencil fill painter.
class HatchedFillPainter extends CustomPainter {
  final Color stripeColor;
  final Color baseColor;

  const HatchedFillPainter({
    required this.stripeColor,
    required this.baseColor,
  });

  factory HatchedFillPainter.fromStyle(NotebookHatchStyle style) {
    switch (style) {
      case NotebookHatchStyle.green:
        return const HatchedFillPainter(
          stripeColor: AppColors.hatchGreenDark,
          baseColor: AppColors.hatchGreenLight,
        );
      case NotebookHatchStyle.blue:
        return const HatchedFillPainter(
          stripeColor: AppColors.hatchBlueDark,
          baseColor: AppColors.hatchBlueLight,
        );
      case NotebookHatchStyle.yellow:
        return const HatchedFillPainter(
          stripeColor: AppColors.hatchYellowDark,
          baseColor: AppColors.hatchYellowLight,
        );
      case NotebookHatchStyle.none:
        return const HatchedFillPainter(
          stripeColor: AppColors.cardWhite,
          baseColor: AppColors.cardWhite,
        );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = baseColor);

    if (stripeColor != baseColor) {
      final stripePaint = Paint()
        ..color = stripeColor
        ..strokeWidth = 4.0
        ..style = PaintingStyle.stroke;

      const double step = 8.0;
      for (double x = -size.height; x < size.width + size.height; x += step) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          stripePaint,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HatchedFillPainter oldDelegate) {
    return oldDelegate.stripeColor != stripeColor ||
        oldDelegate.baseColor != baseColor;
  }
}

/// Notebook card with 2.5px navy border, alternating irregular corners,
/// 3px/4px hard offset shadow at 15% navy, optional rotation, and press scale.
class NotebookCard extends StatefulWidget {
  final Widget child;
  final double? width;
  final double? height;
  final NotebookHatchStyle hatch;
  final Color? backgroundColor;
  final Color borderColor;
  final double borderWidth;
  final BorderRadius? borderRadius;
  final Offset shadowOffset;
  final double rotationDegrees;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;

  const NotebookCard({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.hatch = NotebookHatchStyle.none,
    this.backgroundColor,
    this.borderColor = AppColors.inkNavy,
    this.borderWidth = 2.5,
    this.borderRadius,
    this.shadowOffset = const Offset(3, 4),
    this.rotationDegrees = 0.0,
    this.padding = EdgeInsets.zero,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
  });

  static const BorderRadius irregularCorners = BorderRadius.only(
    topLeft: Radius.circular(14),
    topRight: Radius.circular(8),
    bottomRight: Radius.circular(16),
    bottomLeft: Radius.circular(10),
  );

  @override
  State<NotebookCard> createState() => _NotebookCardState();
}

class _NotebookCardState extends State<NotebookCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius =
        widget.borderRadius ?? NotebookCard.irregularCorners;
    final bool interactive =
        (widget.onTap != null || widget.onLongPress != null) && widget.enabled;

    Widget cardBody = AnimatedScale(
      scale: _pressed ? 0.96 : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Container(
        width: widget.width,
        height: widget.height,
        constraints: interactive
            ? const BoxConstraints(minWidth: 44, minHeight: 44)
            : null,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: AppColors.navyShadow15,
              blurRadius: 0,
              spreadRadius: 0,
              offset: _pressed
                  ? Offset(
                      widget.shadowOffset.dx * 0.5,
                      widget.shadowOffset.dy * 0.5,
                    )
                  : widget.shadowOffset,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: widget.backgroundColor != null
                    ? ColoredBox(color: widget.backgroundColor!)
                    : widget.hatch == NotebookHatchStyle.none
                    ? const ColoredBox(color: AppColors.cardWhite)
                    : CustomPaint(
                        painter: HatchedFillPainter.fromStyle(widget.hatch),
                      ),
              ),
              Padding(padding: widget.padding, child: widget.child),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: widget.borderColor,
                        width: widget.borderWidth,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.rotationDegrees != 0.0) {
      cardBody = Transform.rotate(
        angle: widget.rotationDegrees * math.pi / 180.0,
        child: cardBody,
      );
    }

    if (!interactive) {
      return cardBody;
    }

    return Semantics(
      button: true,
      enabled: widget.enabled,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onTapCancel: () => setState(() => _pressed = false),
          child: cardBody,
        ),
      ),
    );
  }
}

/// Custom-painted hand-drawn UI icon types (no emoji).
enum NotebookIconType {
  settings,
  bell,
  help,
  back,
  close,
  plus,
  minus,
  edit,
  micOn,
  micOff,
  speakerOn,
  speakerOff,
}

/// 44x44 minimum hand-drawn notebook icon button.
class NotebookIconButton extends StatelessWidget {
  final NotebookIconType icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool showRedDot;
  final bool showGreenDot;
  final double size;
  final NotebookHatchStyle hatch;
  final Color? backgroundColor;
  final Color borderColor;
  final String? tooltip;

  const NotebookIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.onLongPress,
    this.showRedDot = false,
    this.showGreenDot = false,
    this.size = 44,
    this.hatch = NotebookHatchStyle.none,
    this.backgroundColor,
    this.borderColor = AppColors.inkNavy,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final button = NotebookCard(
      width: size,
      height: size,
      hatch: hatch,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(11),
        topRight: Radius.circular(8),
        bottomRight: Radius.circular(12),
        bottomLeft: Radius.circular(9),
      ),
      shadowOffset: const Offset(2, 3),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Center(
            child: icon == NotebookIconType.help
                ? Text(
                    '?',
                    style: GoogleFonts.kalam(
                      fontSize: size * 0.52,
                      fontWeight: FontWeight.w900,
                      color: AppColors.inkNavy,
                      height: 1.0,
                    ),
                  )
                : CustomPaint(
                    size: Size(size * 0.54, size * 0.54),
                    painter: _NotebookIconPainter(icon),
                  ),
          ),
          if (showRedDot || showGreenDot)
            Positioned(
              top: 5,
              right: 5,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: showGreenDot
                      ? AppColors.penGreen
                      : AppColors.marginCrimson,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.inkNavy, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

class _NotebookIconPainter extends CustomPainter {
  final NotebookIconType type;

  const _NotebookIconPainter(this.type);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = AppColors.inkNavy
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy);

    switch (type) {
      case NotebookIconType.settings:
        canvas.drawCircle(Offset(cx, cy), r * 0.34, stroke);
        canvas.drawCircle(Offset(cx, cy), r * 0.62, stroke);
        for (int i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(
            Offset(cx + math.cos(a) * r * 0.62, cy + math.sin(a) * r * 0.62),
            Offset(cx + math.cos(a) * r * 0.90, cy + math.sin(a) * r * 0.90),
            stroke,
          );
        }
      case NotebookIconType.bell:
        final bellPath = Path()
          ..moveTo(cx - r * 0.62, cy + r * 0.38)
          ..lineTo(cx + r * 0.62, cy + r * 0.38)
          ..quadraticBezierTo(
            cx + r * 0.50,
            cy + r * 0.10,
            cx + r * 0.44,
            cy - r * 0.28,
          )
          ..arcToPoint(
            Offset(cx - r * 0.44, cy - r * 0.28),
            radius: Radius.circular(r * 0.46),
            clockwise: false,
          )
          ..quadraticBezierTo(
            cx - r * 0.50,
            cy + r * 0.10,
            cx - r * 0.62,
            cy + r * 0.38,
          )
          ..close();
        canvas.drawPath(bellPath, stroke);
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx, cy + r * 0.42),
            width: r * 0.44,
            height: r * 0.42,
          ),
          0,
          math.pi,
          false,
          stroke,
        );
        canvas.drawLine(
          Offset(cx, cy - r * 0.74),
          Offset(cx, cy - r * 0.90),
          stroke,
        );
      case NotebookIconType.help:
        break;
      case NotebookIconType.back:
        canvas.drawLine(
          Offset(cx + r * 0.65, cy),
          Offset(cx - r * 0.60, cy),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - r * 0.10, cy - r * 0.50),
          Offset(cx - r * 0.62, cy),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - r * 0.10, cy + r * 0.50),
          Offset(cx - r * 0.62, cy),
          stroke,
        );
      case NotebookIconType.close:
        canvas.drawLine(
          Offset(cx - r * 0.52, cy - r * 0.52),
          Offset(cx + r * 0.52, cy + r * 0.52),
          stroke,
        );
        canvas.drawLine(
          Offset(cx + r * 0.52, cy - r * 0.52),
          Offset(cx - r * 0.52, cy + r * 0.52),
          stroke,
        );
      case NotebookIconType.plus:
        canvas.drawLine(
          Offset(cx - r * 0.52, cy),
          Offset(cx + r * 0.52, cy),
          stroke,
        );
        canvas.drawLine(
          Offset(cx, cy - r * 0.52),
          Offset(cx, cy + r * 0.52),
          stroke,
        );
      case NotebookIconType.minus:
        canvas.drawLine(
          Offset(cx - r * 0.52, cy),
          Offset(cx + r * 0.52, cy),
          stroke,
        );
      case NotebookIconType.edit:
        final pencil = Path()
          ..moveTo(cx - r * 0.55, cy + r * 0.55)
          ..lineTo(cx - r * 0.40, cy + r * 0.10)
          ..lineTo(cx + r * 0.35, cy - r * 0.65)
          ..lineTo(cx + r * 0.65, cy - r * 0.35)
          ..lineTo(cx - r * 0.10, cy + r * 0.40)
          ..close();
        canvas.drawPath(pencil, stroke);
      case NotebookIconType.micOn:
      case NotebookIconType.micOff:
        final micBody = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy - r * 0.16),
            width: r * 0.58,
            height: r * 0.88,
          ),
          Radius.circular(r * 0.29),
        );
        canvas.drawRRect(micBody, stroke);
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx, cy - r * 0.08),
            width: r * 1.02,
            height: r * 0.96,
          ),
          0.12,
          math.pi - 0.24,
          false,
          stroke,
        );
        canvas.drawLine(
          Offset(cx, cy + r * 0.40),
          Offset(cx, cy + r * 0.72),
          stroke,
        );
        canvas.drawLine(
          Offset(cx - r * 0.34, cy + r * 0.72),
          Offset(cx + r * 0.34, cy + r * 0.72),
          stroke,
        );
        if (type == NotebookIconType.micOff) {
          final slash = Paint()
            ..color = AppColors.warningRed
            ..strokeWidth = 2.3
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          canvas.drawLine(
            Offset(cx - r * 0.68, cy + r * 0.68),
            Offset(cx + r * 0.68, cy - r * 0.68),
            slash,
          );
        }
      case NotebookIconType.speakerOn:
      case NotebookIconType.speakerOff:
        final body = Path()
          ..moveTo(cx - r * 0.68, cy - r * 0.24)
          ..lineTo(cx - r * 0.34, cy - r * 0.24)
          ..lineTo(cx + r * 0.06, cy - r * 0.60)
          ..lineTo(cx + r * 0.06, cy + r * 0.60)
          ..lineTo(cx - r * 0.34, cy + r * 0.24)
          ..lineTo(cx - r * 0.68, cy + r * 0.24)
          ..close();
        canvas.drawPath(body, stroke);
        if (type == NotebookIconType.speakerOn) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(cx + r * 0.08, cy),
              width: r * 0.68,
              height: r * 0.80,
            ),
            -0.65,
            1.30,
            false,
            stroke,
          );
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(cx + r * 0.08, cy),
              width: r * 1.12,
              height: r * 1.24,
            ),
            -0.65,
            1.30,
            false,
            stroke,
          );
        } else {
          final slash = Paint()
            ..color = AppColors.warningRed
            ..strokeWidth = 2.3
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          canvas.drawLine(
            Offset(cx + r * 0.24, cy - r * 0.32),
            Offset(cx + r * 0.76, cy + r * 0.32),
            slash,
          );
          canvas.drawLine(
            Offset(cx + r * 0.76, cy - r * 0.32),
            Offset(cx + r * 0.24, cy + r * 0.32),
            slash,
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant _NotebookIconPainter oldDelegate) =>
      oldDelegate.type != type;
}

/// Custom-painted Google 'G' mark for the Sign-In button (zero asset/emoji).
class GoogleMarkPainter extends CustomPainter {
  const GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy) * 0.85;
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: r);
    final w = r * 0.36;

    Paint arcPaint(Color c) => Paint()
      ..color = c
      ..strokeWidth = w
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, -0.55, 1.15, false, arcPaint(const Color(0xFF4285F4)));
    canvas.drawArc(rect, 0.55, 1.55, false, arcPaint(const Color(0xFF34A853)));
    canvas.drawArc(rect, 2.05, 1.45, false, arcPaint(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, 3.45, 2.15, false, arcPaint(const Color(0xFFEA4335)));

    canvas.drawLine(
      Offset(cx, cy),
      Offset(cx + r * 0.92, cy),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = w
        ..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(covariant GoogleMarkPainter oldDelegate) => false;
}

/// Role emblem painted cleanly in navy/role ink for Screen 7 & Screen 10.
class RoleEmblemIcon extends StatelessWidget {
  final String role;
  final double size;

  const RoleEmblemIcon({super.key, required this.role, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _RoleEmblemPainter(role.toUpperCase()),
    );
  }
}

class _RoleEmblemPainter extends CustomPainter {
  final String role;

  const _RoleEmblemPainter(this.role);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = AppColors.inkNavy
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final fill = Paint()
      ..color = AppColors.hatchYellowLight
      ..style = PaintingStyle.fill;

    final w = size.width;
    final h = size.height;

    if (role == 'RAJA' || role == 'RANI') {
      final path = Path()
        ..moveTo(w * 0.14, h * 0.74)
        ..lineTo(w * 0.10, h * 0.30)
        ..lineTo(w * 0.33, h * 0.50)
        ..lineTo(w * 0.50, h * 0.18)
        ..lineTo(w * 0.67, h * 0.50)
        ..lineTo(w * 0.90, h * 0.30)
        ..lineTo(w * 0.86, h * 0.74)
        ..close();
      canvas.drawPath(path, fill);
      canvas.drawPath(path, stroke);
      if (role == 'RANI') {
        canvas.drawCircle(
          Offset(w * 0.50, h * 0.58),
          w * 0.08,
          Paint()..color = AppColors.marginCrimson,
        );
      }
    } else if (role == 'MANTHIRI') {
      final scroll = Rect.fromLTWH(w * 0.20, h * 0.18, w * 0.60, h * 0.64);
      canvas.drawRRect(
        RRect.fromRectAndRadius(scroll, const Radius.circular(6)),
        fill,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(scroll, const Radius.circular(6)),
        stroke,
      );
      canvas.drawLine(
        Offset(w * 0.32, h * 0.38),
        Offset(w * 0.68, h * 0.38),
        stroke,
      );
      canvas.drawLine(
        Offset(w * 0.32, h * 0.54),
        Offset(w * 0.68, h * 0.54),
        stroke,
      );
    } else if (role == 'SIPPAI') {
      final shield = Path()
        ..moveTo(w * 0.20, h * 0.20)
        ..lineTo(w * 0.80, h * 0.20)
        ..lineTo(w * 0.80, h * 0.56)
        ..quadraticBezierTo(w * 0.50, h * 0.86, w * 0.50, h * 0.86)
        ..quadraticBezierTo(w * 0.50, h * 0.86, w * 0.20, h * 0.56)
        ..close();
      canvas.drawPath(shield, fill);
      canvas.drawPath(shield, stroke);
      canvas.drawLine(
        Offset(w * 0.50, h * 0.26),
        Offset(w * 0.50, h * 0.74),
        stroke,
      );
    } else if (role == 'POLICE') {
      final star = Path()
        ..moveTo(w * 0.50, h * 0.12)
        ..lineTo(w * 0.61, h * 0.36)
        ..lineTo(w * 0.88, h * 0.38)
        ..lineTo(w * 0.67, h * 0.56)
        ..lineTo(w * 0.74, h * 0.84)
        ..lineTo(w * 0.50, h * 0.68)
        ..lineTo(w * 0.26, h * 0.84)
        ..lineTo(w * 0.33, h * 0.56)
        ..lineTo(w * 0.12, h * 0.38)
        ..lineTo(w * 0.39, h * 0.36)
        ..close();
      canvas.drawPath(star, fill);
      canvas.drawPath(star, stroke);
    } else {
      // Thirudan
      final hood = Path()
        ..moveTo(w * 0.16, h * 0.55)
        ..quadraticBezierTo(w * 0.50, h * 0.15, w * 0.84, h * 0.55)
        ..lineTo(w * 0.78, h * 0.76)
        ..lineTo(w * 0.22, h * 0.76)
        ..close();
      canvas.drawPath(hood, Paint()..color = AppColors.hatchBlueLight);
      canvas.drawPath(hood, stroke);
      canvas.drawCircle(
        Offset(w * 0.38, h * 0.52),
        w * 0.06,
        Paint()..color = AppColors.inkNavy,
      );
      canvas.drawCircle(
        Offset(w * 0.62, h * 0.52),
        w * 0.06,
        Paint()..color = AppColors.inkNavy,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoleEmblemPainter oldDelegate) =>
      oldDelegate.role != role;
}

/// Shared modal helper that scales dialogs identically to the `844 x 390` notebook stage.
Future<T?> showNotebookStageDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: AppColors.modalBarrier,
    builder: (dialogContext) {
      return Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: kNotebookStageWidth,
            height: kNotebookStageHeight,
            child: Material(
              type: MaterialType.transparency,
              child: builder(dialogContext),
            ),
          ),
        ),
      );
    },
  );
}

/// Prompts the user to enter or update their player display name,
/// and optionally allows signing out or dev top-up from Settings.
Future<String?> showPlayerNameDialog(
  BuildContext context, {
  String title = 'YOUR NAME',
  String confirmLabel = 'SAVE NAME',
  bool showSignOut = false,
  Future<void> Function(String)? onSaveName,
  Future<void> Function()? onSignOut,
  Future<void> Function()? onDevTopUp,
  Future<void> Function()? onLeaveVoice,
}) {
  final current = PlayerSessionStore.playerName.value.trim();
  final controller = TextEditingController(
    text: current == 'Guest' && !showSignOut ? '' : current,
  );
  final ValueNotifier<int> versionTapCount = ValueNotifier<int>(0);
  return showNotebookStageDialog<String>(
    context: context,
    builder: (ctx) => Stack(
      children: [
        Positioned(
          left: showSignOut ? 202 : 232,
          top: showSignOut ? 34 : 90,
          width: showSignOut ? 440 : 380,
          height: showSignOut ? 322 : 210,
          child: NotebookCard(
            backgroundColor: AppColors.cardWhite,
            shadowOffset: const Offset(4, 6),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: GoogleFonts.kalam(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                    height: 1.0,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showSignOut)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          'Change name',
                          style: GoogleFonts.caveat(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.captionGrey,
                            height: 1.0,
                          ),
                        ),
                      ),
                    Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.notebookPaper,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.inkNavy,
                          width: 2.2,
                        ),
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        controller: controller,
                        autofocus: !showSignOut,
                        textAlign: TextAlign.center,
                        maxLength: 16,
                        style: GoogleFonts.caveat(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkNavy,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          counterText: '',
                          hintText: 'Enter your name...',
                          hintStyle: GoogleFonts.caveat(
                            fontSize: 20,
                            color: AppColors.captionGrey,
                          ),
                        ),
                        onSubmitted: (val) async {
                          final trimmed = val.trim();
                          if (trimmed.isEmpty) return;
                          PlayerSessionStore.setPlayerName(trimmed);
                          try {
                            await (onSaveName ??
                                (n) => UserProfileService().updateDisplayName(
                                  n,
                                ))(trimmed);
                          } catch (_) {}
                          if (ctx.mounted) Navigator.of(ctx).pop(trimmed);
                        },
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    NotebookCard(
                      width: 110,
                      height: 44,
                      backgroundColor: AppColors.cardWhite,
                      onTap: () => Navigator.of(ctx).pop(),
                      child: Center(
                        child: Text(
                          'CANCEL',
                          style: GoogleFonts.kalam(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.captionGrey,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    NotebookCard(
                      width: 150,
                      height: 44,
                      hatch: NotebookHatchStyle.green,
                      onTap: () async {
                        final trimmed = controller.text.trim();
                        if (trimmed.isEmpty) return;
                        PlayerSessionStore.setPlayerName(trimmed);
                        try {
                          await (onSaveName ??
                              (n) => UserProfileService().updateDisplayName(n))(
                            trimmed,
                          );
                        } catch (_) {}
                        if (ctx.mounted) Navigator.of(ctx).pop(trimmed);
                      },
                      child: Center(
                        child: Text(
                          confirmLabel,
                          style: GoogleFonts.kalam(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkNavy,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (showSignOut) ...[
                  ValueListenableBuilder<bool>(
                    valueListenable: DevMode.unlocked,
                    builder: (context, isUnlocked, _) {
                      if (!isUnlocked) return const SizedBox.shrink();
                      return ValueListenableBuilder<bool>(
                        valueListenable: DevMode.enabled,
                        builder: (context, isDevOn, _) {
                          return Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: AppColors.notebookPaper,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDevOn
                                    ? AppColors.warningRed
                                    : AppColors.inkNavy.withValues(alpha: 0.35),
                                width: 1.6,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Developer mode',
                                  style: GoogleFonts.kalam(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: isDevOn
                                        ? AppColors.warningRed
                                        : AppColors.inkNavy,
                                  ),
                                ),
                                Switch(
                                  value: isDevOn,
                                  activeThumbColor: AppColors.warningRed,
                                  onChanged: DevMode.setEnabled,
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      NotebookCard(
                        width: 120,
                        height: 44,
                        backgroundColor: AppColors.cardWhite,
                        borderColor: AppColors.warningRed,
                        borderWidth: 2.0,
                        shadowOffset: const Offset(2, 2),
                        onTap: () async {
                          final navigator = Navigator.of(context);
                          Navigator.of(ctx).pop();
                          if (onLeaveVoice != null) {
                            await onLeaveVoice();
                          } else if (VoiceService.instance.isJoined) {
                            await VoiceService.instance.leaveVoice();
                          }
                          PlayerSessionStore.clear();
                          await (onSignOut ?? GoogleAuthHelper.signOut)();
                          if (!navigator.mounted) return;
                          navigator.pushAndRemoveUntil(
                            MaterialPageRoute(
                              builder: (_) => const LoginScreen(),
                            ),
                            (route) => false,
                          );
                        },
                        child: Center(
                          child: Text(
                            'Sign out',
                            style: GoogleFonts.kalam(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.warningRed,
                            ),
                          ),
                        ),
                      ),
                      if (kDebugMode) ...[
                        const SizedBox(width: 10),
                        NotebookCard(
                          width: 148,
                          height: 44,
                          hatch: NotebookHatchStyle.yellow,
                          borderColor: AppColors.warningRed,
                          borderWidth: 2.0,
                          shadowOffset: const Offset(2, 2),
                          onTap: () async {
                            try {
                              await (onDevTopUp ??
                                  () => FirestoreWalletService().devTopUp(
                                    amount: 10000,
                                  ))();
                              if (context.mounted) {
                                showNotebookSnackBar(
                                  context,
                                  'DEV: Added +10000 pts!',
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showNotebookSnackBar(
                                  context,
                                  e.toString().replaceFirst('Exception: ', ''),
                                  isError: true,
                                );
                              }
                            }
                          },
                          child: Center(
                            child: Text(
                              'DEV: +10000 PTS',
                              style: GoogleFonts.kalam(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: AppColors.warningRed,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final unlockedNow = DevMode.registerVersionTap(
                        versionTapCount,
                      );
                      if (unlockedNow && context.mounted) {
                        showNotebookSnackBar(
                          context,
                          'Developer options unlocked',
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 2,
                      ),
                      child: Text(
                        kAppVersionLabel,
                        style: GoogleFonts.caveat(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.captionGrey,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Top utility bar positioned at `(left: 56, top: 6, right: 14, height: 48)` on `NotebookStage`.
class TopBar extends StatelessWidget {
  final String? coinsText;
  final String? playerName;
  final Stream<UserProfile?>? profileStream;
  final Stream<List<LedgerEntry>>? ledgerStream;
  final VoidCallback? onBack;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onBellTap;
  final VoidCallback? onHelpTap;
  final Future<void> Function(String)? onSaveName;
  final Future<void> Function()? onSignOut;
  final Future<void> Function()? onDevTopUp;
  final bool showBellDot;
  final bool flashLowBalance;
  final String? voiceRoomId;
  final VoiceService? voiceService;
  final bool showVoiceControls;

  const TopBar({
    super.key,
    this.coinsText,
    this.playerName,
    this.profileStream,
    this.ledgerStream,
    this.onBack,
    this.onSettingsTap,
    this.onBellTap,
    this.onHelpTap,
    this.onSaveName,
    this.onSignOut,
    this.onDevTopUp,
    this.showBellDot = true,
    this.flashLowBalance = false,
    this.voiceRoomId,
    this.voiceService,
    this.showVoiceControls = false,
  });

  Stream<UserProfile?>? _resolveProfileStream() {
    if (profileStream != null) return profileStream;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return null;
      return UserProfileService().streamProfile(uid);
    } catch (_) {
      return null;
    }
  }

  Stream<List<LedgerEntry>>? _resolveLedgerStream() {
    if (ledgerStream != null) return ledgerStream;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return null;
      return UserProfileService().streamLedger(uid, limit: 20);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 56,
      top: 6,
      right: 14,
      height: 48,
      child: StreamBuilder<UserProfile?>(
        stream: _resolveProfileStream(),
        builder: (context, profileSnapshot) {
          final liveProfile = profileSnapshot.data;
          if (liveProfile != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              PlayerSessionStore.updateFromProfile(liveProfile);
            });
          }

          return ValueListenableBuilder<String>(
            valueListenable: PlayerSessionStore.playerName,
            builder: (context, storedName, _) {
              return ValueListenableBuilder<int>(
                valueListenable: PlayerSessionStore.balance,
                builder: (context, storedBalance, _) {
                  final String displayName =
                      (liveProfile?.displayName.trim().isNotEmpty == true)
                      ? liveProfile!.displayName.trim()
                      : ((playerName != null && playerName!.trim().isNotEmpty)
                            ? playerName!.trim()
                            : (storedName.isNotEmpty ? storedName : 'Player'));
                  final String initial =
                      displayName.characters.first.toUpperCase();
                  final String coins =
                      coinsText ?? '${liveProfile?.balance ?? storedBalance}';

                  return Row(
                    children: [
                      if (onBack != null) ...[
                        NotebookIconButton(
                          icon: NotebookIconType.back,
                          tooltip: 'Back',
                          onTap: onBack!,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Semantics(
                        button: true,
                        label: 'Player profile: $displayName',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => _openSettings(context),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.hatchYellowDark,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.inkNavy,
                                  width: 2.5,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: AppColors.navyShadow15,
                                    blurRadius: 0,
                                    offset: Offset(2, 3),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: GoogleFonts.kalam(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.inkNavy,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _CoinBalanceBadge(
                        coins: coins,
                        flashLowBalance: flashLowBalance,
                        onTap: () => _openLedger(context, liveProfile),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: DevMode.enabled,
                        builder: (context, isDevOn, _) {
                          if (!isDevOn) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: NotebookCard(
                              height: 30,
                              hatch: NotebookHatchStyle.yellow,
                              borderColor: AppColors.warningRed,
                              borderWidth: 1.8,
                              shadowOffset: const Offset(1, 2),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Center(
                                child: Text(
                                  'DEV',
                                  style: GoogleFonts.kalam(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.warningRed,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const Spacer(),
                      if (showVoiceControls || voiceRoomId != null)
                        _TopBarVoiceButtons(
                          roomId: voiceRoomId,
                          playerName: displayName,
                          voiceService: voiceService ?? VoiceService.instance,
                        ),
                      NotebookIconButton(
                        icon: NotebookIconType.settings,
                        tooltip: 'Settings',
                        onTap: onSettingsTap ?? () => _openSettings(context),
                      ),
                      const SizedBox(width: 8),
                      NotebookIconButton(
                        icon: NotebookIconType.bell,
                        showRedDot: showBellDot,
                        tooltip: 'Notifications',
                        onTap:
                            onBellTap ?? () => _openNotifications(context),
                      ),
                      const SizedBox(width: 8),
                      NotebookIconButton(
                        icon: NotebookIconType.help,
                        tooltip: 'How to play',
                        onTap: onHelpTap ?? () => _openHelp(context),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  void _openSettings(BuildContext context) {
    showPlayerNameDialog(
      context,
      title: 'PLAYER SETTINGS',
      confirmLabel: 'SAVE',
      showSignOut: true,
      onSaveName: onSaveName,
      onSignOut: onSignOut,
      onDevTopUp: onDevTopUp,
    );
  }

  String _formatLedgerTime(DateTime? dt) {
    if (dt == null) return 'now';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month} $hh:$mm';
  }

  void _openLedger(BuildContext context, UserProfile? liveProfile) {
    showNotebookStageDialog<void>(
      context: context,
      builder: (ctx) => Stack(
        children: [
          Positioned(
            left: 142,
            top: 44,
            width: 560,
            height: 302,
            child: NotebookCard(
              backgroundColor: AppColors.cardWhite,
              shadowOffset: const Offset(4, 6),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'POINTS WALLET LEDGER',
                          style: GoogleFonts.kalam(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkNavy,
                          ),
                        ),
                      ),
                      NotebookIconButton(
                        icon: NotebookIconType.close,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  if (liveProfile != null) ...[
                    const SizedBox(height: 6),
                    NotebookCard(
                      hatch: NotebookHatchStyle.yellow,
                      borderWidth: 1.8,
                      shadowOffset: const Offset(2, 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          Text(
                            'Bal: ${liveProfile.balance}',
                            style: GoogleFonts.kalam(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.inkNavy,
                            ),
                          ),
                          Text(
                            'Games: ${liveProfile.gamesPlayed}',
                            style: GoogleFonts.kalam(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkNavy,
                            ),
                          ),
                          Text(
                            'Wins: ${liveProfile.wins}',
                            style: GoogleFonts.kalam(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.penGreen,
                            ),
                          ),
                          Text(
                            'Net: ${liveProfile.netPoints >= 0 ? '+${liveProfile.netPoints}' : '${liveProfile.netPoints}'}',
                            style: GoogleFonts.kalam(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: liveProfile.netPoints >= 0
                                  ? AppColors.penGreen
                                  : AppColors.warningRed,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: StreamBuilder<List<LedgerEntry>>(
                      stream: _resolveLedgerStream(),
                      builder: (context, snapshot) {
                        final entries = snapshot.data ?? const <LedgerEntry>[];
                        if (entries.isEmpty) {
                          return Center(
                            child: Text(
                              'No wallet transactions yet.',
                              style: GoogleFonts.caveat(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.captionGrey,
                              ),
                            ),
                          );
                        }
                        return ListView.separated(
                          padding: EdgeInsets.zero,
                          itemCount: entries.length,
                          separatorBuilder: (context, index) => const Divider(
                            height: 1,
                            color: AppColors.notebookLine,
                          ),
                          itemBuilder: (context, index) {
                            final item = entries[index];
                            final bool positive = item.amount >= 0;
                            final String amountStr = positive
                                ? '+${item.amount}'
                                : '${item.amount}';
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 5,
                                horizontal: 4,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 110,
                                    child: Text(
                                      item.type.toUpperCase(),
                                      style: GoogleFonts.kalam(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.inkNavy,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 96,
                                    child: Text(
                                      amountStr,
                                      style: GoogleFonts.kalam(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: positive
                                            ? AppColors.penGreen
                                            : AppColors.warningRed,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      item.roomId ?? '—',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.patrickHand(
                                        fontSize: 13,
                                        color: AppColors.captionGrey,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatLedgerTime(item.createdAt),
                                    style: GoogleFonts.caveat(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.captionGrey,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openNotifications(BuildContext context) {
    showNotebookStageDialog<void>(
      context: context,
      builder: (ctx) => Stack(
        children: [
          Positioned(
            left: 202,
            top: 76,
            width: 440,
            height: 238,
            child: NotebookCard(
              backgroundColor: AppColors.cardWhite,
              shadowOffset: const Offset(4, 6),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'NOTIFICATIONS',
                        style: GoogleFonts.kalam(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkNavy,
                        ),
                      ),
                      NotebookIconButton(
                        icon: NotebookIconType.close,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  NotebookCard(
                    hatch: NotebookHatchStyle.yellow,
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '6-Player Table Ready',
                          style: GoogleFonts.kalam(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkNavy,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Host a room and share the 6-character code. Everyone unfolds one folded paper chit each round!',
                          style: GoogleFonts.patrickHand(
                            fontSize: 14,
                            color: AppColors.captionGrey,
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
      ),
    );
  }

  void _openHelp(BuildContext context) {
    const roles = [
      ('Raja', '5000 pts', 'Finds Rani'),
      ('Rani', '3000 pts', 'Finds Manthiri'),
      ('Manthiri', '2000 pts', 'Finds Sippai'),
      ('Sippai', '1000 pts', 'Finds Police'),
      ('Police', '500 pts', 'Finds Thirudan'),
      ('Thirudan', '0 pts', 'Stay hidden!'),
    ];
    showNotebookStageDialog<void>(
      context: context,
      builder: (ctx) => Stack(
        children: [
          Positioned(
            left: 142,
            top: 30,
            width: 560,
            height: 330,
            child: NotebookCard(
              backgroundColor: AppColors.cardWhite,
              shadowOffset: const Offset(4, 6),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'HOW TO PLAY — ROLE HIERARCHY',
                            style: GoogleFonts.kalam(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.inkNavy,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      NotebookIconButton(
                        icon: NotebookIconType.close,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GridView.count(
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.1,
                      children: [
                        for (final item in roles)
                          NotebookCard(
                            hatch: NotebookHatchStyle.yellow,
                            borderWidth: 1.8,
                            shadowOffset: const Offset(2, 2),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '${item.$1} (${item.$2})',
                                      style: GoogleFonts.kalam(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.inkNavy,
                                      ),
                                    ),
                                    Text(
                                      item.$3,
                                      style: GoogleFonts.caveat(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.captionGrey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Chain: Raja -> Rani -> Manthiri -> Sippai -> Police -> Thirudan. Correct guess locks your role; wrong guess swaps roles!',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.patrickHand(
                      fontSize: 13,
                      color: AppColors.inkNavy,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The 6 fixed seat slots around the central table (`120 x 62` each).
enum TableSeatSlot {
  bottom,
  lowerLeft,
  upperLeft,
  top,
  upperRight,
  lowerRight,
}

extension TableSeatSlotRect on TableSeatSlot {
  Rect get rect {
    switch (this) {
      case TableSeatSlot.top:
        return const Rect.fromLTWH(362, 58, 120, 58);
      case TableSeatSlot.upperLeft:
        return const Rect.fromLTWH(106, 132, 122, 60);
      case TableSeatSlot.upperRight:
        return const Rect.fromLTWH(616, 132, 122, 60);
      case TableSeatSlot.lowerLeft:
        return const Rect.fromLTWH(106, 234, 122, 60);
      case TableSeatSlot.lowerRight:
        return const Rect.fromLTWH(616, 234, 122, 60);
      case TableSeatSlot.bottom:
        return const Rect.fromLTWH(362, 320, 120, 58);
    }
  }
}

/// Clockwise seat order around the table with current player always at `bottom`,
/// followed by up to 5 remaining players clockwise starting from `lowerLeft`.
const List<TableSeatSlot> kClockwiseTableSeats = [
  TableSeatSlot.bottom,
  TableSeatSlot.lowerLeft,
  TableSeatSlot.upperLeft,
  TableSeatSlot.top,
  TableSeatSlot.upperRight,
  TableSeatSlot.lowerRight,
];

/// Maps ordered players to the 6 table seat slots with [currentPlayerId] at [TableSeatSlot.bottom]
/// and the other 5 placed clockwise starting from [TableSeatSlot.lowerLeft] by `joinedAt` order.
Map<TableSeatSlot, T?> assignPlayersToTableSeats<T>({
  required List<T> players,
  required String Function(T) getId,
  required String? currentPlayerId,
}) {
  final result = <TableSeatSlot, T?>{
    for (final slot in kClockwiseTableSeats) slot: null,
  };
  if (players.isEmpty) return result;

  T? selfPlayer;
  final others = <T>[];
  for (final p in players) {
    if (selfPlayer == null &&
        currentPlayerId != null &&
        getId(p) == currentPlayerId) {
      selfPlayer = p;
    } else {
      others.add(p);
    }
  }

  if (selfPlayer == null && others.isNotEmpty) {
    selfPlayer = others.removeAt(0);
  }

  result[TableSeatSlot.bottom] = selfPlayer;
  for (int i = 0; i < others.length && i < 5; i++) {
    result[kClockwiseTableSeats[i + 1]] = others[i];
  }
  return result;
}

/// Shared 6-seat multiplayer table layout (Screens 5, 6, 8, 9).
/// Renders non-overlapping central table at `(left: 242, top: 124, width: 360, height: 186)`
/// with 6 seats spaced cleanly around it (`>= 8px` gap on every edge).
class TableLayout extends StatelessWidget {
  final NotebookHatchStyle tableHatch;
  final double tableRotationDegrees;
  final Widget tableChild;
  final Map<TableSeatSlot, Widget> seatWidgets;

  const TableLayout({
    super.key,
    required this.tableHatch,
    this.tableRotationDegrees = 0.0,
    required this.tableChild,
    required this.seatWidgets,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 242,
            top: 124,
            width: 360,
            height: 186,
            child: NotebookCard(
              width: 360,
              height: 186,
              hatch: tableHatch,
              rotationDegrees: tableRotationDegrees,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: tableChild,
            ),
          ),
          for (final slot in kClockwiseTableSeats)
            Positioned(
              left: slot.rect.left,
              top: slot.rect.top,
              width: slot.rect.width,
              height: slot.rect.height,
              child: seatWidgets[slot] ?? const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}

/// Standardized seat card used around `TableLayout`.
class TableSeatCard extends StatefulWidget {
  final String name;
  final String? badgeText;
  final Color badgeColor;
  final String? subtitle;
  final NotebookHatchStyle hatch;
  final Color? backgroundColor;
  final Color borderColor;
  final double borderWidth;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool isEmpty;
  final bool isSpeaking;
  final SeatVoiceStatus voiceStatus;

  const TableSeatCard({
    super.key,
    required this.name,
    this.badgeText,
    this.badgeColor = AppColors.inkNavy,
    this.subtitle,
    this.hatch = NotebookHatchStyle.none,
    this.backgroundColor,
    this.borderColor = AppColors.inkNavy,
    this.borderWidth = 2.5,
    this.onTap,
    this.onLongPress,
    this.isEmpty = false,
    this.isSpeaking = false,
    this.voiceStatus = SeatVoiceStatus.notInVoice,
  });

  @override
  State<TableSeatCard> createState() => _TableSeatCardState();
}

class _TableSeatCardState extends State<TableSeatCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    if (widget.isSpeaking) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant TableSeatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSpeaking != oldWidget.isSpeaking) {
      if (widget.isSpeaking) {
        _pulseController.repeat(reverse: true);
      } else {
        _pulseController.stop();
        _pulseController.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isEmpty) {
      return NotebookCard(
        backgroundColor: AppColors.notebookPaper.withValues(alpha: 0.72),
        borderColor: AppColors.inkNavy.withValues(alpha: 0.35),
        borderWidth: 1.8,
        shadowOffset: const Offset(2, 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Center(
          child: Text(
            widget.name,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.caveat(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.captionGrey.withValues(alpha: 0.7),
            ),
          ),
        ),
      );
    }

    final Widget card = NotebookCard(
      hatch: widget.hatch,
      backgroundColor: widget.backgroundColor,
      borderColor: widget.isSpeaking
          ? AppColors.penGreen
          : widget.borderColor,
      borderWidth: widget.isSpeaking ? 3.0 : widget.borderWidth,
      shadowOffset: const Offset(2, 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.badgeText != null && widget.badgeText!.isNotEmpty) ...[
              Text(
                widget.badgeText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: GoogleFonts.kalam(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: widget.badgeColor,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 1),
            ],
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    widget.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.patrickHand(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkNavy,
                      height: 1.05,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                VoiceMicStatusIcon(status: widget.voiceStatus, size: 16),
              ],
            ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: GoogleFonts.caveat(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.captionGrey,
                  height: 1.0,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (!widget.isSpeaking) return card;

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        final double glowAlpha = 0.28 + (_pulseController.value * 0.45);
        return Container(
          decoration: BoxDecoration(
            borderRadius: NotebookCard.irregularCorners,
            boxShadow: [
              BoxShadow(
                color: AppColors.penGreen.withValues(alpha: glowAlpha),
                blurRadius: 6 + (_pulseController.value * 5),
                spreadRadius: 2 + (_pulseController.value * 2),
              ),
            ],
          ),
          child: child,
        );
      },
      child: card,
    );
  }
}

/// Top-center or bottom-left floating debug pill shown when [DevMode.enabled] is true.
class FloatingDebugChip extends StatelessWidget {
  final Widget child;

  const FloatingDebugChip({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: DevMode.enabled,
      builder: (context, isDevOn, _) {
        if (!isDevOn) return const SizedBox.shrink();
        return Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: AppColors.warningRed, width: 2.0),
            boxShadow: const [
              BoxShadow(
                color: AppColors.navyShadow15,
                blurRadius: 0,
                offset: Offset(2, 3),
              ),
            ],
          ),
          child: child,
        );
      },
    );
  }
}

/// Clickable `DEV: ON / OFF` pill shown when [DevMode.unlocked] is true.
class DevToggleChip extends StatelessWidget {
  final String? suffix;
  final Widget? trailing;

  const DevToggleChip({super.key, this.suffix, this.trailing});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: DevMode.enabled,
      builder: (context, isDevOn, _) {
        if (!isDevOn) return const SizedBox.shrink();
        return FloatingDebugChip(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: DevModeStore.toggle,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isDevOn
                          ? AppColors.hatchYellowDark
                          : AppColors.deskBackdrop,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: AppColors.inkNavy, width: 1.5),
                    ),
                    child: Text(
                      isDevOn ? 'DEV: ON' : 'DEV: OFF',
                      style: GoogleFonts.kalam(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: isDevOn
                            ? AppColors.warningRed
                            : AppColors.captionGrey,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
              if (suffix != null && suffix!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  suffix!,
                  style: GoogleFonts.kalam(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                    height: 1.1,
                  ),
                ),
              ],
              if (isDevOn && trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
        );
      },
    );
  }
}

class _CoinBalanceBadge extends StatefulWidget {
  final String coins;
  final bool flashLowBalance;
  final VoidCallback onTap;

  const _CoinBalanceBadge({
    required this.coins,
    required this.flashLowBalance,
    required this.onTap,
  });

  @override
  State<_CoinBalanceBadge> createState() => _CoinBalanceBadgeState();
}

class _CoinBalanceBadgeState extends State<_CoinBalanceBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flashController;
  int _cycles = 0;

  @override
  void initState() {
    super.initState();
    _flashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _flashController.addStatusListener((status) {
      if (!widget.flashLowBalance || !mounted) return;
      if (status == AnimationStatus.completed && _cycles < 3) {
        _flashController.reverse();
      } else if (status == AnimationStatus.dismissed && _cycles < 2) {
        _cycles++;
        _flashController.forward();
      }
    });
    if (widget.flashLowBalance) {
      _flashController.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _CoinBalanceBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.flashLowBalance && !oldWidget.flashLowBalance) {
      _cycles = 0;
      _flashController.forward(from: 0);
    } else if (!widget.flashLowBalance && oldWidget.flashLowBalance) {
      _flashController.stop();
      _flashController.value = 0;
    }
  }

  @override
  void dispose() {
    _flashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _flashController,
      builder: (context, _) {
        final bool flashHigh =
            widget.flashLowBalance && _flashController.value > 0.45;
        return NotebookCard(
          height: 44,
          hatch: flashHigh
              ? NotebookHatchStyle.none
              : NotebookHatchStyle.yellow,
          backgroundColor: flashHigh ? const Color(0xFFFFD6D4) : null,
          borderColor: widget.flashLowBalance
              ? AppColors.warningRed
              : AppColors.inkNavy,
          borderRadius: BorderRadius.circular(20),
          shadowOffset: const Offset(2, 3),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          onTap: widget.onTap,
          child: Center(
            child: Text(
              '★ ${widget.coins}',
              style: GoogleFonts.kalam(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: widget.flashLowBalance
                    ? AppColors.warningRed
                    : AppColors.inkNavy,
                height: 1.1,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shows a consistent notebook-styled SnackBar message.
void showNotebookSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.patrickHand(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.cardWhite,
          ),
        ),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: AppColors.hatchYellowDark,
                onPressed: onAction,
              )
            : null,
        backgroundColor: isError ? AppColors.warningRed : AppColors.inkNavy,
        behavior: SnackBarBehavior.fixed,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        duration: Duration(seconds: actionLabel != null ? 5 : 3),
      ),
    );
}

class _TopBarVoiceButtons extends StatelessWidget {
  final String? roomId;
  final String playerName;
  final VoiceService voiceService;

  const _TopBarVoiceButtons({
    required this.roomId,
    required this.playerName,
    required this.voiceService,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: voiceService,
      builder: (context, _) {
        final bool joined = voiceService.isJoined;
        final bool micOn = joined && voiceService.micEnabled;
        final bool speakerOn = voiceService.speakerEnabled;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NotebookIconButton(
              icon: micOn ? NotebookIconType.micOn : NotebookIconType.micOff,
              hatch: micOn
                  ? NotebookHatchStyle.green
                  : (joined
                        ? NotebookHatchStyle.yellow
                        : NotebookHatchStyle.none),
              borderColor: (joined && !micOn)
                  ? AppColors.warningRed
                  : AppColors.inkNavy,
              showGreenDot: micOn,
              tooltip: !joined
                  ? 'Join voice chat'
                  : (micOn
                        ? 'Mic live (tap to mute, hold for peers)'
                        : 'Mic muted (tap to unmute, hold for peers)'),
              onTap: () async {
                if (voiceService.isJoining) return;
                if (!voiceService.isJoined) {
                  await _joinVoiceWithFeedback(
                    context,
                    voiceService,
                    roomId,
                    playerName,
                  );
                } else {
                  await voiceService.setMicEnabled(!voiceService.micEnabled);
                }
              },
              onLongPress: joined
                  ? () => showVoiceParticipantsDialog(
                      context,
                      voiceService: voiceService,
                      roomId: roomId,
                      selfDisplayName: playerName,
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            NotebookIconButton(
              icon: speakerOn
                  ? NotebookIconType.speakerOn
                  : NotebookIconType.speakerOff,
              hatch: (joined && speakerOn)
                  ? NotebookHatchStyle.blue
                  : NotebookHatchStyle.none,
              borderColor: speakerOn ? AppColors.inkNavy : AppColors.warningRed,
              tooltip: speakerOn
                  ? 'Speaker on (tap to mute)'
                  : 'Speaker muted (tap to unmute)',
              onTap: () async {
                await voiceService.setSpeakerEnabled(
                  !voiceService.speakerEnabled,
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        );
      },
    );
  }
}

/// Player entry passed to the "Voice" participants dialog and "Voice N/6" chip.
class RoomVoicePlayer {
  final String uid;
  final String name;

  const RoomVoicePlayer({required this.uid, required this.name});
}

/// Hand-drawn 3-state mic icon (`live` green, `muted` navy+red slash,
/// `notInVoice` faded grey). No emoji.
class VoiceMicStatusIcon extends StatelessWidget {
  final SeatVoiceStatus status;
  final double size;

  const VoiceMicStatusIcon({
    super.key,
    required this.status,
    this.size = 16,
  });

  String get _semanticLabel {
    switch (status) {
      case SeatVoiceStatus.live:
        return 'Mic live';
      case SeatVoiceStatus.muted:
        return 'Mic muted';
      case SeatVoiceStatus.notInVoice:
        return 'Not in voice';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _semanticLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: VoiceMicStatusPainter(status)),
      ),
    );
  }
}

/// Painter for [VoiceMicStatusIcon], exposed so widget tests can verify the
/// rendered state color/slash cleanly.
class VoiceMicStatusPainter extends CustomPainter {
  final SeatVoiceStatus status;

  const VoiceMicStatusPainter(this.status);

  @override
  void paint(Canvas canvas, Size size) {
    final Color color;
    switch (status) {
      case SeatVoiceStatus.live:
        color = AppColors.penGreen;
      case SeatVoiceStatus.muted:
        color = AppColors.inkNavy;
      case SeatVoiceStatus.notInVoice:
        color = AppColors.captionGrey.withValues(alpha: 0.45);
    }

    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy);

    final micBody = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy - r * 0.16),
        width: r * 0.56,
        height: r * 0.86,
      ),
      Radius.circular(r * 0.28),
    );
    canvas.drawRRect(micBody, stroke);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(cx, cy - r * 0.08),
        width: r * 1.00,
        height: r * 0.94,
      ),
      0.12,
      math.pi - 0.24,
      false,
      stroke,
    );
    canvas.drawLine(
      Offset(cx, cy + r * 0.39),
      Offset(cx, cy + r * 0.72),
      stroke,
    );
    canvas.drawLine(
      Offset(cx - r * 0.34, cy + r * 0.72),
      Offset(cx + r * 0.34, cy + r * 0.72),
      stroke,
    );

    if (status == SeatVoiceStatus.muted) {
      final slash = Paint()
        ..color = AppColors.warningRed
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(cx - r * 0.66, cy + r * 0.66),
        Offset(cx + r * 0.66, cy - r * 0.66),
        slash,
      );
    }
  }

  @override
  bool shouldRepaint(covariant VoiceMicStatusPainter oldDelegate) =>
      oldDelegate.status != status;
}

Future<void> _joinVoiceWithFeedback(
  BuildContext context,
  VoiceService voiceService,
  String? roomId,
  String playerName,
) async {
  if (voiceService.isJoining) return;
  if (roomId == null || roomId.isEmpty) return;
  try {
    await voiceService.joinVoice(roomId, playerName: playerName);
    await voiceService.setMicEnabled(true);
  } on VoicePermissionException catch (e) {
    if (context.mounted) {
      showNotebookSnackBar(
        context,
        e.message,
        isError: true,
        actionLabel: (!kIsWeb && e.permanentlyDenied) ? 'Open Settings' : null,
        onAction: (!kIsWeb && e.permanentlyDenied)
            ? () => voiceService.openMicrophoneSettings()
            : null,
      );
    }
  } catch (e) {
    if (context.mounted) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      showNotebookSnackBar(context, msg, isError: true);
    }
  }
}

/// Dialog titled "Voice" listing all 6 players, mic statuses, per-player local
/// mute toggles, Join/Leave voice button, and DevMode debug details.
Future<void> showVoiceParticipantsDialog(
  BuildContext context, {
  required VoiceService voiceService,
  String? roomId,
  List<RoomVoicePlayer> players = const <RoomVoicePlayer>[],
  String? currentUid,
  String selfDisplayName = 'Player',
}) {
  return showNotebookStageDialog<void>(
    context: context,
    builder: (ctx) => Stack(
      children: [
        Positioned(
          left: 182,
          top: 22,
          width: 480,
          height: 346,
          child: NotebookCard(
            backgroundColor: AppColors.cardWhite,
            shadowOffset: const Offset(4, 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: AnimatedBuilder(
              animation: voiceService,
              builder: (context, _) {
                final String? effectiveSelfUid =
                    currentUid ?? voiceService.myUid;
                final List<RoomVoicePlayer> list = players.isNotEmpty
                    ? players
                    : <RoomVoicePlayer>[
                        if (voiceService.isJoined && effectiveSelfUid != null)
                          RoomVoicePlayer(
                            uid: effectiveSelfUid,
                            name: selfDisplayName,
                          ),
                        for (final p in voiceService.peers.values)
                          RoomVoicePlayer(uid: p.uid, name: p.name),
                      ];

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Voice',
                          style: GoogleFonts.kalam(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkNavy,
                            height: 1.0,
                          ),
                        ),
                        NotebookIconButton(
                          icon: NotebookIconType.close,
                          size: 36,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: list.isEmpty
                          ? Center(
                              child: Text(
                                'No players in room yet.',
                                style: GoogleFonts.caveat(
                                  fontSize: 18,
                                  color: AppColors.captionGrey,
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: list.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 4),
                              itemBuilder: (context, idx) {
                                final player = list[idx];
                                final bool isSelf =
                                    effectiveSelfUid != null &&
                                    player.uid == effectiveSelfUid;
                                final SeatVoiceStatus micStatus = voiceService
                                    .seatVoiceStatus(
                                      player.uid,
                                      selfUidOverride: effectiveSelfUid,
                                    );
                                final String statusWord = voiceService
                                    .seatVoiceStatusWord(
                                      player.uid,
                                      selfUidOverride: effectiveSelfUid,
                                    );
                                final bool inVoice =
                                    micStatus != SeatVoiceStatus.notInVoice;
                                final bool peerMuted =
                                    !isSelf &&
                                    voiceService.isPeerMuted(player.uid);

                                return Container(
                                  height: 32,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: inVoice
                                        ? AppColors.notebookPaper
                                        : AppColors.cardWhite,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: AppColors.inkNavy.withValues(
                                        alpha: inVoice ? 0.85 : 0.35,
                                      ),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      VoiceMicStatusIcon(
                                        status: micStatus,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          isSelf
                                              ? '${player.name} (you)'
                                              : player.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.patrickHand(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.inkNavy,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        statusWord,
                                        style: GoogleFonts.caveat(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: statusWord == 'speaking'
                                              ? AppColors.penGreen
                                              : (statusWord == 'muted'
                                                    ? AppColors.warningRed
                                                    : AppColors.captionGrey),
                                        ),
                                      ),
                                      if (!isSelf && inVoice) ...[
                                        const SizedBox(width: 8),
                                        Semantics(
                                          button: true,
                                          excludeSemantics: true,
                                          label: peerMuted
                                              ? 'Unmute ${player.name}'
                                              : 'Mute ${player.name}',
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              key: ValueKey<String>(
                                                'voice_mute_${player.uid}',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => voiceService
                                                  .togglePeerMuted(player.uid),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: peerMuted
                                                      ? const Color(0xFFFFD6D4)
                                                      : AppColors.hatchBlueLight,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color: peerMuted
                                                        ? AppColors.warningRed
                                                        : AppColors.inkNavy,
                                                    width: 1.4,
                                                  ),
                                                ),
                                                child: Text(
                                                  peerMuted ? 'Muted' : 'Mute',
                                                  style: GoogleFonts.kalam(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: peerMuted
                                                        ? AppColors.warningRed
                                                        : AppColors.inkNavy,
                                                    height: 1.1,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: DevMode.enabled,
                      builder: (context, isDevOn, _) {
                        if (!isDevOn) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.notebookPaper,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.warningRed,
                                width: 1.2,
                              ),
                            ),
                            child: Text(
                              voiceService.peerDebugSummary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.patrickHand(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkNavy,
                                height: 1.1,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    NotebookCard(
                      height: 44,
                      hatch: voiceService.isJoined
                          ? NotebookHatchStyle.none
                          : NotebookHatchStyle.green,
                      backgroundColor: voiceService.isJoined
                          ? AppColors.cardWhite
                          : null,
                      borderColor: voiceService.isJoined
                          ? AppColors.warningRed
                          : AppColors.inkNavy,
                      borderWidth: 2.0,
                      onTap: () async {
                        if (voiceService.isJoined) {
                          await voiceService.leaveVoice();
                        } else {
                          await _joinVoiceWithFeedback(
                            context,
                            voiceService,
                            roomId ?? voiceService.activeRoomId,
                            selfDisplayName,
                          );
                        }
                      },
                      child: Center(
                        child: Text(
                          voiceService.isJoined ? 'Leave voice' : 'Join voice',
                          style: GoogleFonts.kalam(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: voiceService.isJoined
                                ? AppColors.warningRed
                                : AppColors.inkNavy,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

/// Hand-drawn bottom-right `"Voice N/6"` chip visible to everyone on every room screen.
class RoomVoiceChip extends StatelessWidget {
  final String roomId;
  final List<RoomVoicePlayer> players;
  final VoiceService? voiceService;
  final String? currentUid;
  final String selfDisplayName;

  const RoomVoiceChip({
    super.key,
    required this.roomId,
    required this.players,
    this.voiceService,
    this.currentUid,
    this.selfDisplayName = 'Player',
  });

  @override
  Widget build(BuildContext context) {
    final service = voiceService ?? VoiceService.instance;
    return Positioned(
      right: 14,
      bottom: 8,
      child: AnimatedBuilder(
        animation: service,
        builder: (context, _) {
          final int count = service.activeVoiceCount(
            players.map((p) => p.uid),
          );
          final SeatVoiceStatus myStatus = currentUid != null
              ? service.seatVoiceStatus(
                  currentUid!,
                  selfUidOverride: currentUid,
                )
              : (service.isJoined
                    ? (service.micEnabled
                          ? SeatVoiceStatus.live
                          : SeatVoiceStatus.muted)
                    : SeatVoiceStatus.notInVoice);
          return NotebookCard(
            height: 44,
            hatch: service.isJoined
                ? NotebookHatchStyle.green
                : NotebookHatchStyle.none,
            backgroundColor: service.isJoined ? null : AppColors.cardWhite,
            borderColor: AppColors.inkNavy,
            borderWidth: 2.0,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(10),
              bottomRight: Radius.circular(14),
              bottomLeft: Radius.circular(10),
            ),
            shadowOffset: const Offset(2, 3),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onTap: () => showVoiceParticipantsDialog(
              context,
              voiceService: service,
              roomId: roomId,
              players: players,
              currentUid: currentUid,
              selfDisplayName: selfDisplayName,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VoiceMicStatusIcon(status: myStatus, size: 16),
                const SizedBox(width: 6),
                Text(
                  'Voice $count/6',
                  style: GoogleFonts.kalam(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                    height: 1.0,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
