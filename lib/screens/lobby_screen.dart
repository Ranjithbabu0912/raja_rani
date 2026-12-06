import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/room_service.dart';
import '../services/user_profile_service.dart';
import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'custom_rules_screen.dart';
import 'join_game_screen.dart';
import 'room_lobby_screen.dart';

/// Screen 3 — Home Hub on the `844 x 390` notebook stage.
class LobbyScreen extends StatefulWidget {
  final RoomService? roomService;

  const LobbyScreen({super.key, this.roomService});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  RoomService? _lazyRoomService;
  bool _isCreating = false;

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  Future<void> _createRoom() async {
    if (_isCreating) return;

    String playerName = PlayerSessionStore.playerName.value.trim();
    if (!PlayerSessionStore.hasCustomName) {
      final entered = await showPlayerNameDialog(
        context,
        title: 'HOST NAME',
        confirmLabel: 'CREATE ROOM',
      );
      if (!mounted || entered == null || entered.trim().isEmpty) return;
      playerName = entered.trim();
    }

    setState(() => _isCreating = true);
    try {
      final roomId = await _roomService.createRoom(playerName: playerName);
      try {
        await UserProfileService().setActiveRoomId(roomId);
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => RoomLobbyScreen(roomId: roomId)),
      );
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceFirst('Exception: ', '');
      showNotebookSnackBar(context, 'Failed to create room: $cleanMsg', isError: true);
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  void _openJoinGame() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const JoinGameScreen()));
  }

  void _openCustomGame() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CustomRulesScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return NotebookStage(
      children: [
        const TopBar(),
        Positioned(
          left: 250,
          top: 84,
          width: 190,
          height: 240,
          child: NotebookCard(
            width: 190,
            height: 240,
            hatch: NotebookHatchStyle.green,
            rotationDegrees: -1.0,
            enabled: !_isCreating,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            onTap: _createRoom,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _isCreating ? 'Creating...' : 'Create new\ngame',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.kalam(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '(HOST)',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.kalam(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.captionGrey,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 462,
          top: 84,
          width: 190,
          height: 112,
          child: NotebookCard(
            width: 190,
            height: 112,
            hatch: NotebookHatchStyle.blue,
            rotationDegrees: 0.8,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onTap: _openJoinGame,
            child: Center(
              child: Text(
                'Join game',
                textAlign: TextAlign.center,
                style: GoogleFonts.kalam(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.inkNavy,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 462,
          top: 212,
          width: 190,
          height: 112,
          child: NotebookCard(
            width: 190,
            height: 112,
            hatch: NotebookHatchStyle.yellow,
            rotationDegrees: -0.6,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onTap: _openCustomGame,
            child: Center(
              child: Text(
                'Custom game',
                textAlign: TextAlign.center,
                style: GoogleFonts.kalam(
                  fontSize: 22,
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
