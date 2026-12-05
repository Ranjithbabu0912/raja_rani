import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/room_service.dart';
import '../utils/app_theme.dart';
import '../widgets/notebook_stage.dart';
import 'game_screen.dart';

/// Screen 5 — Room Lobby on the `844 x 390` notebook stage.
class RoomLobbyScreen extends StatefulWidget {
  final String roomId;
  final RoomService? roomService;
  final Stream<DocumentSnapshot<Map<String, dynamic>>>? roomStream;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? playersStream;
  final String? currentUserIdOverride;

  const RoomLobbyScreen({
    super.key,
    required this.roomId,
    this.roomService,
    this.roomStream,
    this.playersStream,
    this.currentUserIdOverride,
  });

  @override
  State<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends State<RoomLobbyScreen> {
  RoomService? _lazyRoomService;
  bool _navigatedToGame = false;
  bool _isStarting = false;
  bool _isTogglingReady = false;
  bool _isAddingSamples = false;
  int? _optimisticRoundsTotal;

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  String? get _currentUserId {
    if (widget.currentUserIdOverride != null) {
      return widget.currentUserIdOverride;
    }
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> get _roomStream {
    return widget.roomStream ??
        FirebaseFirestore.instance
            .collection('rooms')
            .doc(widget.roomId)
            .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> get _playersStream {
    return widget.playersStream ??
        FirebaseFirestore.instance
            .collection('rooms')
            .doc(widget.roomId)
            .collection('players')
            .orderBy('joinedAt', descending: false)
            .snapshots();
  }

  Future<void> _updateRounds(int newRounds, int previousRounds) async {
    if (newRounds < 1 || newRounds > 10 || newRounds == previousRounds) return;
    setState(() => _optimisticRoundsTotal = newRounds);
    try {
      await _roomService.updateRoundsTotal(
        roomId: widget.roomId,
        roundsTotal: newRounds,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _optimisticRoundsTotal = null);
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  Future<void> _toggleReady(bool currentlyReady) async {
    if (_isTogglingReady) return;
    setState(() => _isTogglingReady = true);
    try {
      await _roomService.toggleReady(
        roomId: widget.roomId,
        isReady: !currentlyReady,
      );
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isTogglingReady = false);
    }
  }

  Future<void> _startGame() async {
    if (_isStarting) return;
    setState(() => _isStarting = true);
    try {
      await _roomService.startGame(roomId: widget.roomId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isStarting = false);
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  Future<void> _addSamplePlayers() async {
    if (!kDebugMode || _isAddingSamples) return;
    setState(() => _isAddingSamples = true);
    try {
      await _roomService.addSamplePlayers(roomId: widget.roomId);
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isAddingSamples = false);
    }
  }

  void _copyRoomCode() {
    Clipboard.setData(ClipboardData(text: widget.roomId));
    showNotebookSnackBar(context, 'Room code ${widget.roomId} copied!');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roomStream,
      builder: (context, roomSnapshot) {
        if (roomSnapshot.hasError) {
          return NotebookStage(
            children: [
              TopBar(onBack: () => Navigator.of(context).pop()),
              Center(
                child: Text(
                  'Failed to load room.',
                  style: GoogleFonts.kalam(
                    fontSize: 22,
                    color: AppColors.warningRed,
                  ),
                ),
              ),
            ],
          );
        }

        final roomData = roomSnapshot.data?.data();
        final String status = (roomData?['status'] as String?) ?? 'waiting';

        if ((status == 'roleSelection' ||
                status == 'playing' ||
                status == 'round_result' ||
                status == 'completed') &&
            !_navigatedToGame) {
          _navigatedToGame = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => GameScreen(roomId: widget.roomId),
              ),
            );
          });
        }

        final String? hostId = roomData?['hostId'] as String?;
        final int roundsTotalFromDb =
            (roomData?['roundsTotal'] as num?)?.toInt() ?? 3;
        if (_optimisticRoundsTotal != null &&
            _optimisticRoundsTotal == roundsTotalFromDb) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _optimisticRoundsTotal == roundsTotalFromDb) {
              setState(() => _optimisticRoundsTotal = null);
            }
          });
        }
        final int roundsTotal = _optimisticRoundsTotal ?? roundsTotalFromDb;
        final String? myUid = _currentUserId;
        final bool isHost = hostId != null && myUid != null && hostId == myUid;

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _playersStream,
          builder: (context, playersSnapshot) {
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs =
                playersSnapshot.data?.docs ?? const [];

            final seats =
                assignPlayersToTableSeats<
                  QueryDocumentSnapshot<Map<String, dynamic>>
                >(
                  players: playerDocs,
                  getId: (doc) => doc.id,
                  currentPlayerId: myUid,
                );

            bool myReady = false;
            int readyCount = 0;
            for (final doc in playerDocs) {
              final data = doc.data();
              final bool r = data['isReady'] == true;
              if (r) readyCount++;
              if (myUid != null && doc.id == myUid) {
                myReady = r;
              }
            }

            final bool sixJoined = playerDocs.length == 6;
            final bool allReady = sixJoined && readyCount == 6;
            final String statusText = sixJoined
                ? (allReady
                      ? '6/6 players ready!'
                      : 'waiting for ready ($readyCount/6)')
                : 'waiting for players (${playerDocs.length}/6)';

            final seatWidgets = <TableSeatSlot, Widget>{};
            for (final slot in kClockwiseTableSeats) {
              final doc = seats[slot];
              if (doc == null) {
                seatWidgets[slot] = const TableSeatCard(
                  name: 'EMPTY',
                  isEmpty: true,
                );
              } else {
                final data = doc.data();
                final String pName = (data['name'] as String?) ?? 'Player';
                final bool pReady = data['isReady'] == true;
                final bool pIsHost = hostId != null && doc.id == hostId;
                final bool pIsMe = myUid != null && doc.id == myUid;

                String? badge;
                Color badgeColor = AppColors.inkNavy;
                if (pIsHost && pReady) {
                  badge = 'HOST · READY ✓';
                  badgeColor = AppColors.penGreen;
                } else if (pIsHost) {
                  badge = 'HOST';
                  badgeColor = AppColors.inkNavy;
                } else if (pReady) {
                  badge = 'READY ✓';
                  badgeColor = AppColors.penGreen;
                } else if (pIsMe) {
                  badge = 'YOU';
                  badgeColor = AppColors.inkNavy;
                } else {
                  badge = 'JOINED';
                  badgeColor = AppColors.captionGrey;
                }

                seatWidgets[slot] = TableSeatCard(
                  name: pName,
                  badgeText: badge,
                  badgeColor: badgeColor,
                  subtitle: pIsMe
                      ? (pReady ? 'Tap to unready' : 'Tap to ready')
                      : null,
                  hatch: pReady
                      ? NotebookHatchStyle.green
                      : (pIsMe
                            ? NotebookHatchStyle.blue
                            : NotebookHatchStyle.none),
                  onTap: pIsMe ? () => _toggleReady(pReady) : null,
                );
              }
            }

            return NotebookStage(
              floatingDebugChip: kDebugMode
                  ? FloatingDebugChip(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'DEBUG · ${playerDocs.length}/6',
                            style: GoogleFonts.kalam(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.cardWhite,
                            ),
                          ),
                          if (playerDocs.length < 6) ...[
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _addSamplePlayers,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.hatchYellowDark,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _isAddingSamples
                                      ? 'Adding...'
                                      : 'DEV: ADD 5 SAMPLE PLAYERS',
                                  style: GoogleFonts.kalam(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.inkNavy,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : null,
              children: [
                TopBar(onBack: () => Navigator.of(context).pop()),
                TableLayout(
                  tableHatch: NotebookHatchStyle.yellow,
                  tableChild: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'ROOM CODE',
                        style: GoogleFonts.kalam(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          color: AppColors.inkNavy,
                          height: 1.0,
                        ),
                      ),
                      NotebookCard(
                        width: 158,
                        height: 36,
                        backgroundColor: AppColors.hatchYellowLight,
                        borderWidth: 2.0,
                        shadowOffset: const Offset(2, 3),
                        rotationDegrees: -2.0,
                        onTap: _copyRoomCode,
                        child: Center(
                          child: Text(
                            widget.roomId,
                            style: GoogleFonts.kalam(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 3,
                              color: AppColors.inkNavy,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (isHost) ...[
                            NotebookIconButton(
                              icon: NotebookIconType.minus,
                              size: 44,
                              tooltip: 'Decrease rounds',
                              onTap: () =>
                                  _updateRounds(roundsTotal - 1, roundsTotal),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Text(
                            'rounds: $roundsTotal',
                            style: GoogleFonts.caveat(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkNavy,
                            ),
                          ),
                          if (isHost) ...[
                            const SizedBox(width: 10),
                            NotebookIconButton(
                              icon: NotebookIconType.plus,
                              size: 44,
                              tooltip: 'Increase rounds',
                              onTap: () =>
                                  _updateRounds(roundsTotal + 1, roundsTotal),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              statusText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.caveat(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: allReady
                                    ? AppColors.penGreen
                                    : AppColors.captionGrey,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (isHost)
                            NotebookCard(
                              width: 120,
                              height: 44,
                              hatch: allReady
                                  ? NotebookHatchStyle.blue
                                  : NotebookHatchStyle.none,
                              backgroundColor: allReady
                                  ? null
                                  : AppColors.cardWhite,
                              enabled: sixJoined && !_isStarting,
                              onTap: () {
                                if (!allReady) {
                                  showNotebookSnackBar(
                                    context,
                                    'Waiting for all 6 players to tap Ready!',
                                  );
                                  return;
                                }
                                _startGame();
                              },
                              child: Center(
                                child: Text(
                                  _isStarting ? 'STARTING...' : 'START',
                                  style: GoogleFonts.kalam(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: allReady
                                        ? AppColors.inkNavy
                                        : AppColors.captionGrey,
                                  ),
                                ),
                              ),
                            )
                          else
                            NotebookCard(
                              width: 120,
                              height: 44,
                              hatch: myReady
                                  ? NotebookHatchStyle.green
                                  : NotebookHatchStyle.blue,
                              enabled: !_isTogglingReady,
                              onTap: () => _toggleReady(myReady),
                              child: Center(
                                child: Text(
                                  myReady ? 'READY ✓' : 'TAP READY',
                                  style: GoogleFonts.kalam(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.inkNavy,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  seatWidgets: seatWidgets,
                ),
                if (kDebugMode && playerDocs.length < 6)
                  Positioned(
                    left: 56,
                    bottom: 10,
                    child: NotebookCard(
                      width: 210,
                      height: 44,
                      backgroundColor: AppColors.cardWhite,
                      borderColor: AppColors.warningRed,
                      onTap: _isAddingSamples ? null : _addSamplePlayers,
                      child: Center(
                        child: Text(
                          _isAddingSamples
                              ? 'ADDING SAMPLES...'
                              : 'DEV: ADD 5 SAMPLE PLAYERS',
                          style: GoogleFonts.kalam(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.warningRed,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
