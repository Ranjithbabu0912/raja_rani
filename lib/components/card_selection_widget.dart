import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/game_role.dart';
import '../services/room_service.dart';
import '../services/voice_service.dart';
import '../utils/app_theme.dart';
import '../widgets/handdrawn_components.dart';

/// Screen 6 — Pick a Chit on the `844 x 390` notebook stage (`TableLayout` + blue table).
class CardSelectionWidget extends StatefulWidget {
  final String roomId;
  final Map<String, dynamic> roomData;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs;
  final String? currentUserId;
  final Widget? floatingDebugChip;
  final RoomService? roomService;
  final VoiceService? voiceService;
  final VoidCallback? onBack;
  final void Function(String playerName, String role, int points)? onRevealRole;

  const CardSelectionWidget({
    super.key,
    required this.roomId,
    required this.roomData,
    required this.playerDocs,
    required this.currentUserId,
    this.floatingDebugChip,
    this.roomService,
    this.voiceService,
    this.onBack,
    this.onRevealRole,
  });

  @override
  State<CardSelectionWidget> createState() => _CardSelectionWidgetState();
}

class _CardSelectionWidgetState extends State<CardSelectionWidget> {
  RoomService? _lazyRoomService;
  int? _selectingIndex;
  String? _revealedForPlayerAndRound;

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  VoiceService get _voiceService =>
      widget.voiceService ?? VoiceService.instance;

  Map<String, dynamic> get _cardSelections {
    final raw = widget.roomData['cardSelections'];
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return const {};
  }

  String _roundKey() {
    final round =
        ((widget.roomData['currentRound'] ?? widget.roomData['round']) as num?)
            ?.toInt() ??
        1;
    return '${widget.currentUserId ?? ''}:$round';
  }

  String? _selectionPlayerId(dynamic entry) {
    if (entry is String) return entry;
    if (entry is Map) {
      final pid = entry['playerId'] ?? entry['uid'] ?? entry['id'];
      return pid?.toString();
    }
    return null;
  }

  QueryDocumentSnapshot<Map<String, dynamic>>? _findPlayerDoc(String? uid) {
    if (uid == null) return null;
    for (final doc in widget.playerDocs) {
      if (doc.id == uid) return doc;
    }
    return null;
  }

  bool _playerHasPicked(
    String playerId,
    Map<String, dynamic> data,
    Map<String, dynamic> selections,
  ) {
    if (data['selectedCardIndex'] != null) return true;
    if (data['hasSelectedCard'] == true) return true;
    final String? role = data['role'] as String?;
    if (role != null && role.isNotEmpty) return true;
    for (final val in selections.values) {
      if (_selectionPlayerId(val) == playerId) return true;
    }
    return false;
  }

  GameRole? _parseRole(String? roleStr) {
    if (roleStr == null || roleStr.isEmpty) return null;
    final lower = roleStr.toLowerCase();
    for (final r in GameRole.values) {
      if (r.name.toLowerCase() == lower ||
          r.displayName.toLowerCase() == lower) {
        return r;
      }
    }
    return null;
  }

  @override
  void didUpdateWidget(covariant CardSelectionWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldRound =
        oldWidget.roomData['currentRound'] ?? oldWidget.roomData['round'];
    final newRound =
        widget.roomData['currentRound'] ?? widget.roomData['round'];
    if (oldRound != newRound ||
        oldWidget.currentUserId != widget.currentUserId) {
      _revealedForPlayerAndRound = null;
      _selectingIndex = null;
    }
  }

  Future<void> _onChitTap(int cardIndex) async {
    final String? playerId = widget.currentUserId;
    if (playerId == null || _selectingIndex != null) return;

    final selections = _cardSelections;
    if (selections['$cardIndex'] != null) {
      showNotebookSnackBar(context, 'This paper chit is already taken!');
      return;
    }

    final myDoc = _findPlayerDoc(playerId);
    final myData = myDoc?.data() ?? const <String, dynamic>{};
    if (_playerHasPicked(playerId, myData, selections)) {
      _openSecretRoleModal(playerId);
      return;
    }

    setState(() => _selectingIndex = cardIndex);
    try {
      await _roomService.selectRoleCard(
        roomId: widget.roomId,
        playerId: playerId,
        cardIndex: cardIndex,
      );
      await _openSecretRoleModalAfterPick(playerId, cardIndex);
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _selectingIndex = null);
    }
  }

  Future<void> _openSecretRoleModalAfterPick(
    String playerId,
    int cardIndex,
  ) async {
    String? roleStr;
    String playerName = 'Player';

    final doc = _findPlayerDoc(playerId);
    if (doc != null) {
      final data = doc.data();
      playerName = (data['name'] as String?) ?? 'Player';
      roleStr = data['role'] as String?;
    }

    if (roleStr == null || roleStr.isEmpty) {
      final secretCards = widget.roomData['secretCards'];
      if (secretCards is Map) {
        final cardInfo = secretCards['$cardIndex'];
        if (cardInfo is Map) {
          roleStr = cardInfo['role']?.toString();
        }
      }
    }

    if ((roleStr == null || roleStr.isEmpty) && mounted) {
      try {
        final fetched = await FirebaseFirestore.instance
            .collection('rooms')
            .doc(widget.roomId)
            .collection('players')
            .doc(playerId)
            .get();
        final data = fetched.data();
        if (data != null) {
          playerName = (data['name'] as String?) ?? playerName;
          roleStr = data['role'] as String?;
        }
      } catch (_) {}
    }

    if (roleStr == null || roleStr.isEmpty) return;
    final parsed = _parseRole(roleStr);
    final int points = parsed?.points ?? 0;
    final String displayRole = (parsed?.displayName ?? roleStr).toUpperCase();

    if (widget.onRevealRole != null) {
      widget.onRevealRole!(playerName, displayRole, points);
      return;
    }
    if (!mounted) return;
    _showRoleDialogOnce(playerName: playerName, roleStr: roleStr);
  }

  void _openSecretRoleModal(String playerId) {
    final doc = _findPlayerDoc(playerId);
    if (doc == null) return;
    final data = doc.data();
    final String? roleStr = data['role'] as String?;
    final String playerName = (data['name'] as String?) ?? 'Player';
    if (roleStr == null || roleStr.isEmpty) return;
    _showRoleDialog(playerName: playerName, roleStr: roleStr);
  }

  void _showRoleDialogOnce({
    required String playerName,
    required String roleStr,
  }) {
    final key = _roundKey();
    if (_revealedForPlayerAndRound == key) return;
    _revealedForPlayerAndRound = key;
    _showRoleDialog(playerName: playerName, roleStr: roleStr);
  }

  void _showRoleDialog({required String playerName, required String roleStr}) {
    final parsed = _parseRole(roleStr);
    final int points = parsed?.points ?? 0;
    final String displayRole = (parsed?.displayName ?? roleStr).toUpperCase();

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: AppColors.modalBarrier,
      builder: (_) => SecretRoleRevealDialog(
        playerName: playerName,
        role: displayRole,
        points: points,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selections = _cardSelections;
    final myUid = widget.currentUserId;
    final seats =
        assignPlayersToTableSeats<QueryDocumentSnapshot<Map<String, dynamic>>>(
          players: widget.playerDocs,
          getId: (d) => d.id,
          currentPlayerId: myUid,
        );

    final seatWidgets = <TableSeatSlot, Widget>{};
    for (final slot in kClockwiseTableSeats) {
      final doc = seats[slot];
      if (doc == null) {
        seatWidgets[slot] = const TableSeatCard(name: 'EMPTY', isEmpty: true);
      } else {
        final data = doc.data();
        final String name = (data['name'] as String?) ?? 'Player';
        final bool picked = _playerHasPicked(doc.id, data, selections);
        final bool isMe = myUid != null && doc.id == myUid;

        seatWidgets[slot] = AnimatedBuilder(
          animation: _voiceService,
          builder: (context, _) {
            final bool isSpeaking =
                _voiceService.isSpeaking[doc.id] == true;
            final SeatVoiceStatus voiceStatus = _voiceService.seatVoiceStatus(
              doc.id,
              selfUidOverride: myUid,
            );
            final bool canMutePeer =
                !isMe &&
                _voiceService.isJoined &&
                _voiceService.isPeerInVoice(doc.id);
            return TableSeatCard(
              name: name,
              badgeText: picked ? 'PICKED ✓' : (isMe ? 'PICK CHIT' : 'READY'),
              badgeColor: picked ? AppColors.penGreen : AppColors.inkNavy,
              subtitle: picked ? 'picked' : 'player ready',
              hatch: picked
                  ? NotebookHatchStyle.green
                  : (isMe ? NotebookHatchStyle.blue : NotebookHatchStyle.none),
              isSpeaking: isSpeaking,
              voiceStatus: voiceStatus,
              onTap: (isMe && picked) ? () => _openSecretRoleModal(doc.id) : null,
              onLongPress: canMutePeer
                  ? () {
                      unawaited(_voiceService.togglePeerMuted(doc.id));
                      final nowMuted = !_voiceService.isPeerMuted(doc.id);
                      showNotebookSnackBar(
                        context,
                        nowMuted ? 'Muted $name' : 'Unmuted $name',
                      );
                    }
                  : null,
            );
          },
        );
      }
    }

    const chitPlacements = [
      (left: 16.0, top: 4.0, angle: -18.0),
      (left: 126.0, top: 2.0, angle: 11.0),
      (left: 244.0, top: 6.0, angle: -9.0),
      (left: 28.0, top: 52.0, angle: 16.0),
      (left: 140.0, top: 50.0, angle: -20.0),
      (left: 252.0, top: 48.0, angle: 8.0),
    ];

    return NotebookStage(
      floatingDebugChip: widget.floatingDebugChip,
      debugChipAtBottomLeft: true,
      children: [
        TopBar(
          voiceRoomId: widget.roomId,
          voiceService: _voiceService,
          onBack:
              widget.onBack ??
              () {
                unawaited(_voiceService.leaveVoice());
                Navigator.of(context).pop();
              },
        ),
        TableLayout(
          tableHatch: NotebookHatchStyle.blue,
          tableChild: Column(
            children: [
              Text(
                'pick a paper chit',
                textAlign: TextAlign.center,
                style: GoogleFonts.kalam(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.inkNavy,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '(tap or choose a folded chit below!)',
                textAlign: TextAlign.center,
                style: GoogleFonts.caveat(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.captionGrey,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: SizedBox(
                  width: 316,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (int i = 0; i < 6; i++)
                        Positioned(
                          left: chitPlacements[i].left,
                          top: chitPlacements[i].top,
                          width: 48,
                          height: 44,
                          child: Builder(
                            builder: (context) {
                              final int cardNumber = i + 1;
                              final pickerId = _selectionPlayerId(
                                selections['$cardNumber'],
                              );
                              return _FoldedCreamChit(
                                index: i,
                                angleDegrees: chitPlacements[i].angle,
                                takenBy: pickerId,
                                isMine: myUid != null && pickerId == myUid,
                                isLoading: _selectingIndex == cardNumber,
                                onTap: () => _onChitTap(cardNumber),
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
          seatWidgets: seatWidgets,
        ),
        RoomVoiceChip(
          roomId: widget.roomId,
          voiceService: _voiceService,
          currentUid: myUid,
          selfDisplayName: PlayerSessionStore.effectiveName,
          players: [
            for (final d in widget.playerDocs)
              RoomVoicePlayer(
                uid: d.id,
                name: (d.data()['name'] as String?) ?? 'Player',
              ),
          ],
        ),
      ],
    );
  }
}

class _FoldedCreamChit extends StatelessWidget {
  final int index;
  final double angleDegrees;
  final String? takenBy;
  final bool isMine;
  final bool isLoading;
  final VoidCallback onTap;

  const _FoldedCreamChit({
    required this.index,
    required this.angleDegrees,
    required this.takenBy,
    required this.isMine,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bool isTaken = takenBy != null;

    return Semantics(
      button: true,
      label: isTaken
          ? (isMine ? 'Your picked chit ${index + 1}' : 'Taken chit')
          : 'Folded chit ${index + 1}',
      child: MouseRegion(
        cursor: isTaken && !isMine
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Opacity(
              opacity: isTaken && !isMine ? 0.42 : 1.0,
              child: Transform.rotate(
                angle: angleDegrees * math.pi / 180.0,
                child: Container(
                  width: 46,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.chitCream,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isMine ? AppColors.penGreen : AppColors.inkNavy,
                      width: 2.0,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: AppColors.navyShadow15,
                        blurRadius: 0,
                        offset: Offset(2, 2),
                      ),
                    ],
                  ),
                  child: CustomPaint(
                    painter: _FoldedChitCreasePainter(
                      isTaken: isTaken,
                      isMine: isMine,
                    ),
                    child: isLoading
                        ? Center(
                            child: Text(
                              '...',
                              style: GoogleFonts.kalam(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppColors.inkNavy,
                              ),
                            ),
                          )
                        : (isTaken
                              ? Center(
                                  child: Text(
                                    isMine ? 'YOU ✓' : '✓',
                                    style: GoogleFonts.kalam(
                                      fontSize: isMine ? 10 : 14,
                                      fontWeight: FontWeight.w900,
                                      color: isMine
                                          ? AppColors.penGreen
                                          : AppColors.inkNavy,
                                    ),
                                  ),
                                )
                              : null),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FoldedChitCreasePainter extends CustomPainter {
  final bool isTaken;
  final bool isMine;

  const _FoldedChitCreasePainter({
    required this.isTaken,
    required this.isMine,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final creasePaint = Paint()
      ..color = AppColors.chitCrease
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    // Horizontal and vertical paper fold creases
    canvas.drawLine(
      Offset(2, size.height * 0.5),
      Offset(size.width - 2, size.height * 0.5),
      creasePaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.5, 2),
      Offset(size.width * 0.5, size.height - 2),
      creasePaint,
    );

    // Subtle folded flap triangle corner
    final flapPaint = Paint()
      ..color = AppColors.chitCrease.withValues(alpha: 0.45)
      ..style = PaintingStyle.fill;
    final flap = Path()
      ..moveTo(size.width - 10, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, 10)
      ..close();
    canvas.drawPath(flap, flapPaint);
  }

  @override
  bool shouldRepaint(covariant _FoldedChitCreasePainter oldDelegate) =>
      oldDelegate.isTaken != isTaken || oldDelegate.isMine != isMine;
}
