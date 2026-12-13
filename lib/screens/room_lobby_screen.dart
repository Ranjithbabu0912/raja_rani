import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/economy.dart';
import '../models/user_profile.dart';
import '../services/room_service.dart';
import '../services/voice_service.dart';
import '../services/wallet_service.dart';
import '../utils/app_theme.dart';
import '../utils/dev_mode.dart';
import '../widgets/notebook_stage.dart';
import 'game_screen.dart';

/// Screen 5 — Room Lobby on the `844 x 390` notebook stage.
class RoomLobbyScreen extends StatefulWidget {
  final String roomId;
  final RoomService? roomService;
  final WalletService? walletService;
  final Stream<DocumentSnapshot<Map<String, dynamic>>>? roomStream;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? playersStream;
  final Stream<UserProfile?>? profileStream;
  final String? currentUserIdOverride;
  final VoiceService? voiceService;

  const RoomLobbyScreen({
    super.key,
    required this.roomId,
    this.roomService,
    this.walletService,
    this.roomStream,
    this.playersStream,
    this.profileStream,
    this.currentUserIdOverride,
    this.voiceService,
  });

  @override
  State<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends State<RoomLobbyScreen> {
  RoomService? _lazyRoomService;
  WalletService? _lazyWalletService;
  bool _navigatedToGame = false;
  bool _isStarting = false;
  bool _isTogglingReady = false;
  bool _isAddingSamples = false;
  int? _optimisticRoundsTotal;

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  WalletService get _walletService =>
      widget.walletService ?? (_lazyWalletService ??= FirestoreWalletService());

  VoiceService get _voiceService =>
      widget.voiceService ?? VoiceService.instance;

  @override
  void initState() {
    super.initState();
    _voiceService.observeRoom(widget.roomId);
  }

  @override
  void didUpdateWidget(covariant RoomLobbyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      unawaited(_voiceService.stopObservingRoom(oldWidget.roomId));
      _voiceService.observeRoom(widget.roomId);
    }
  }

  @override
  void dispose() {
    if (!_navigatedToGame) {
      unawaited(_voiceService.stopObservingRoom(widget.roomId));
      unawaited(_voiceService.leaveVoice());
    }
    super.dispose();
  }

  void _leaveToLobby() {
    unawaited(_voiceService.stopObservingRoom(widget.roomId));
    unawaited(_voiceService.leaveVoice());
    Navigator.of(context).pop();
  }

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

  Future<void> _toggleReadyAndEscrow(bool currentlyPaidAndReady) async {
    if (_isTogglingReady) return;
    setState(() => _isTogglingReady = true);
    try {
      if (currentlyPaidAndReady) {
        await _walletService.refundEntryAndUnready(roomId: widget.roomId);
      } else {
        await _walletService.payEntryAndReady(roomId: widget.roomId);
      }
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
    if (!DevMode.isEnabled || _isAddingSamples) return;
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
              TopBar(
                profileStream: widget.profileStream,
                voiceRoomId: widget.roomId,
                voiceService: _voiceService,
                onBack: _leaveToLobby,
              ),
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
                builder: (_) => GameScreen(
                  roomId: widget.roomId,
                  voiceService: _voiceService,
                ),
              ),
            );
          });
        }

        final String? hostId = roomData?['hostId'] as String?;
        final int entryFee =
            (roomData?['entryFee'] as num?)?.toInt() ?? kEntryFee;
        final int pot = (roomData?['pot'] as num?)?.toInt() ?? kPot;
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

        return ValueListenableBuilder<int>(
          valueListenable: PlayerSessionStore.balance,
          builder: (context, liveBalance, _) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _playersStream,
              builder: (context, playersSnapshot) {
                final List<QueryDocumentSnapshot<Map<String, dynamic>>>
                playerDocs = playersSnapshot.data?.docs ?? const [];

                final seats =
                    assignPlayersToTableSeats<
                      QueryDocumentSnapshot<Map<String, dynamic>>
                    >(
                      players: playerDocs,
                      getId: (doc) => doc.id,
                      currentPlayerId: myUid,
                    );

                final bool devSamplePaid = DevMode.isEnabled;
                bool myReady = false;
                bool myPaid = false;
                int readyCount = 0;
                int paidCount = 0;
                for (final doc in playerDocs) {
                  final data = doc.data();
                  final bool r = data['isReady'] == true;
                  final bool p =
                      data['paid'] == true ||
                      (devSamplePaid && doc.id.startsWith('sample_'));
                  if (r) readyCount++;
                  if (p) paidCount++;
                  if (myUid != null && doc.id == myUid) {
                    myReady = r;
                    myPaid = p;
                  }
                }

                final bool myPaidAndReady = myPaid && myReady;
                final bool canAfford = liveBalance >= entryFee;
                final bool flashLow = !myPaid && !canAfford;

                final bool sixJoined = playerDocs.length == 6;
                final bool allReady = sixJoined && readyCount == 6;
                final bool allPaid = sixJoined && paidCount == 6;
                final bool canStart = allReady && allPaid;

                final String statusText = sixJoined
                    ? (canStart
                          ? '6/6 paid & ready!'
                          : 'waiting for paid ($paidCount/6)')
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
                    final bool pPaid =
                        data['paid'] == true ||
                        (DevMode.isEnabled && doc.id.startsWith('sample_'));
                    final bool pIsHost = hostId != null && doc.id == hostId;
                    final bool pIsMe = myUid != null && doc.id == myUid;
                    final bool pDone = pReady && pPaid;

                    String? badge;
                    Color badgeColor = AppColors.inkNavy;
                    if (pIsHost && pDone) {
                      badge = 'HOST · PAID ✓';
                      badgeColor = AppColors.penGreen;
                    } else if (pIsHost) {
                      badge = 'HOST';
                      badgeColor = AppColors.inkNavy;
                    } else if (pDone) {
                      badge = 'PAID ✓';
                      badgeColor = AppColors.penGreen;
                    } else if (pIsMe) {
                      badge = 'YOU';
                      badgeColor = AppColors.inkNavy;
                    } else {
                      badge = 'JOINED';
                      badgeColor = AppColors.captionGrey;
                    }

                    String? subtitle;
                    VoidCallback? seatOnTap;
                    if (pIsMe) {
                      if (pDone) {
                        subtitle = status == 'waiting'
                            ? 'Tap to refund'
                            : 'Locked in';
                        seatOnTap = status == 'waiting'
                            ? () => _toggleReadyAndEscrow(true)
                            : null;
                      } else if (!canAfford) {
                        subtitle = 'NOT ENOUGH POINTS';
                        seatOnTap = null;
                      } else {
                        subtitle = 'TAP READY ($entryFee)';
                        seatOnTap = () => _toggleReadyAndEscrow(false);
                      }
                    }

                    seatWidgets[slot] = AnimatedBuilder(
                      animation: _voiceService,
                      builder: (context, _) {
                        final bool isSpeaking =
                            _voiceService.isSpeaking[doc.id] == true;
                        final SeatVoiceStatus voiceStatus = _voiceService
                            .seatVoiceStatus(doc.id, selfUidOverride: myUid);
                        final bool canMutePeer =
                            !pIsMe &&
                            _voiceService.isJoined &&
                            _voiceService.isPeerInVoice(doc.id);
                        return TableSeatCard(
                          name: pName,
                          badgeText: badge,
                          badgeColor: badgeColor,
                          subtitle: subtitle,
                          hatch: pDone
                              ? NotebookHatchStyle.green
                              : (pIsMe
                                    ? NotebookHatchStyle.blue
                                    : NotebookHatchStyle.none),
                          isSpeaking: isSpeaking,
                          voiceStatus: voiceStatus,
                          onTap: seatOnTap,
                          onLongPress: canMutePeer
                              ? () {
                                  unawaited(
                                    _voiceService.togglePeerMuted(doc.id),
                                  );
                                  final nowMuted = !_voiceService.isPeerMuted(
                                    doc.id,
                                  );
                                  showNotebookSnackBar(
                                    context,
                                    nowMuted
                                        ? 'Muted $pName'
                                        : 'Unmuted $pName',
                                  );
                                }
                              : null,
                        );
                      },
                    );
                  }
                }

                return NotebookStage(
                  children: [
                    TopBar(
                      profileStream: widget.profileStream,
                      flashLowBalance: flashLow,
                      voiceRoomId: widget.roomId,
                      voiceService: _voiceService,
                      onBack: _leaveToLobby,
                    ),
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
                            height: 34,
                            backgroundColor: AppColors.hatchYellowLight,
                            borderWidth: 2.0,
                            shadowOffset: const Offset(2, 3),
                            rotationDegrees: -2.0,
                            onTap: _copyRoomCode,
                            child: Center(
                              child: Text(
                                widget.roomId,
                                style: GoogleFonts.kalam(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3,
                                  color: AppColors.inkNavy,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            'ENTRY $entryFee · POT $pot',
                            style: GoogleFonts.kalam(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: AppColors.inkNavy,
                              height: 1.0,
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
                                  fontSize: 17,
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
                                    color: canStart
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
                                  hatch: canStart
                                      ? NotebookHatchStyle.blue
                                      : NotebookHatchStyle.none,
                                  backgroundColor: canStart
                                      ? null
                                      : AppColors.cardWhite,
                                  enabled: canStart && !_isStarting,
                                  onTap: canStart && !_isStarting
                                      ? _startGame
                                      : null,
                                  child: Center(
                                    child: Text(
                                      _isStarting ? 'STARTING...' : 'START',
                                      style: GoogleFonts.kalam(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                        color: canStart
                                            ? AppColors.inkNavy
                                            : AppColors.captionGrey,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                NotebookCard(
                                  width: 138,
                                  height: 44,
                                  hatch: myPaidAndReady
                                      ? NotebookHatchStyle.green
                                      : (!canAfford
                                            ? NotebookHatchStyle.none
                                            : NotebookHatchStyle.blue),
                                  backgroundColor: !myPaidAndReady && !canAfford
                                      ? AppColors.cardWhite
                                      : null,
                                  borderColor: !myPaidAndReady && !canAfford
                                      ? AppColors.warningRed
                                      : AppColors.inkNavy,
                                  enabled:
                                      !_isTogglingReady &&
                                      (myPaidAndReady || canAfford),
                                  onTap:
                                      (!_isTogglingReady &&
                                          (myPaidAndReady || canAfford))
                                      ? () => _toggleReadyAndEscrow(
                                          myPaidAndReady,
                                        )
                                      : null,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        myPaidAndReady
                                            ? 'PAID ✓'
                                            : (!canAfford
                                                  ? 'NOT ENOUGH POINTS'
                                                  : 'TAP READY ($entryFee)'),
                                        style: GoogleFonts.kalam(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: !myPaidAndReady && !canAfford
                                              ? AppColors.warningRed
                                              : AppColors.inkNavy,
                                        ),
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
                    Positioned(
                      left: 56,
                      bottom: 10,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: DevMode.enabled,
                        builder: (context, isDevOn, _) {
                          if (!isDevOn) return const SizedBox.shrink();
                          if (playerDocs.length < 6) {
                            return NotebookCard(
                              width: 210,
                              height: 44,
                              backgroundColor: AppColors.cardWhite,
                              borderColor: AppColors.warningRed,
                              onTap: _isAddingSamples
                                  ? null
                                  : _addSamplePlayers,
                              child: Center(
                                child: Text(
                                  _isAddingSamples
                                      ? 'ADDING SAMPLES...'
                                      : 'ADD 5 SAMPLE PLAYERS',
                                  style: GoogleFonts.kalam(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.warningRed,
                                  ),
                                ),
                              ),
                            );
                          }
                          if (isHost && !myPaidAndReady) {
                            return NotebookCard(
                              width: 176,
                              height: 44,
                              backgroundColor: AppColors.cardWhite,
                              borderColor: AppColors.warningRed,
                              enabled: !_isTogglingReady && canAfford,
                              onTap: (!_isTogglingReady && canAfford)
                                  ? () => _toggleReadyAndEscrow(false)
                                  : null,
                              child: Center(
                                child: Text(
                                  canAfford
                                      ? 'MARK HOST READY'
                                      : 'NOT ENOUGH POINTS',
                                  style: GoogleFonts.kalam(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.warningRed,
                                  ),
                                ),
                              ),
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                    RoomVoiceChip(
                      roomId: widget.roomId,
                      voiceService: _voiceService,
                      currentUid: myUid,
                      selfDisplayName: PlayerSessionStore.effectiveName,
                      players: [
                        for (final d in playerDocs)
                          RoomVoicePlayer(
                            uid: d.id,
                            name: (d.data()['name'] as String?) ?? 'Player',
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
