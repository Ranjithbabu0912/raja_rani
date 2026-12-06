import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/room_service.dart';
import '../services/user_profile_service.dart';
import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'room_lobby_screen.dart';

const String _kAllowedRoomCodeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

class _RoomCodeInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final buffer = StringBuffer();
    for (final rune in newValue.text.toUpperCase().runes) {
      final ch = String.fromCharCode(rune);
      if (_kAllowedRoomCodeChars.contains(ch) && buffer.length < 6) {
        buffer.write(ch);
      }
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Screen 4 — Join Game screen on the `844 x 390` notebook stage.
class JoinGameScreen extends StatefulWidget {
  final RoomService? roomService;

  const JoinGameScreen({super.key, this.roomService});

  @override
  State<JoinGameScreen> createState() => _JoinGameScreenState();
}

class _JoinGameScreenState extends State<JoinGameScreen> {
  final TextEditingController _roomCodeController = TextEditingController();
  RoomService? _lazyRoomService;
  bool _isJoining = false;

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  @override
  void dispose() {
    _roomCodeController.dispose();
    super.dispose();
  }

  Future<void> _joinRoom() async {
    if (_isJoining) return;

    final code = _roomCodeController.text.trim().toUpperCase();
    if (code.length != 6) {
      showNotebookSnackBar(
        context,
        'Enter the 6-character room code.',
        isError: true,
      );
      return;
    }

    String playerName = PlayerSessionStore.playerName.value.trim();
    if (!PlayerSessionStore.hasCustomName) {
      final entered = await showPlayerNameDialog(
        context,
        title: 'ENTER YOUR NAME',
        confirmLabel: 'JOIN ROOM',
      );
      if (!mounted || entered == null || entered.trim().isEmpty) return;
      playerName = entered.trim();
    }

    setState(() => _isJoining = true);
    try {
      await _roomService.joinRoom(roomId: code, playerName: playerName);
      try {
        await UserProfileService().setActiveRoomId(code);
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => RoomLobbyScreen(roomId: code)),
      );
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceFirst('Exception: ', '');
      showNotebookSnackBar(context, cleanMsg, isError: true);
    } finally {
      if (mounted) setState(() => _isJoining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotebookStage(
      children: [
        TopBar(onBack: () => Navigator.of(context).pop()),
        Positioned(
          left: 262,
          top: 112,
          width: 320,
          height: 60,
          child: NotebookCard(
            width: 320,
            height: 60,
            backgroundColor: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(30),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Center(
              child: TextField(
                controller: _roomCodeController,
                textAlign: TextAlign.center,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [_RoomCodeInputFormatter()],
                style: GoogleFonts.caveat(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                  color: AppColors.inkNavy,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  isDense: true,
                  hintText: 'ENTER CODE',
                  hintStyle: GoogleFonts.caveat(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 4,
                    color: AppColors.captionGrey.withValues(alpha: 0.65),
                  ),
                ),
                onSubmitted: (_) => _joinRoom(),
              ),
            ),
          ),
        ),
        Positioned(
          left: 312,
          top: 206,
          width: 220,
          height: 64,
          child: NotebookCard(
            width: 220,
            height: 64,
            hatch: NotebookHatchStyle.blue,
            rotationDegrees: -0.4,
            enabled: !_isJoining,
            onTap: _joinRoom,
            child: Center(
              child: Text(
                _isJoining ? 'Joining...' : 'Join game',
                style: GoogleFonts.kalam(
                  fontSize: 24,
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
