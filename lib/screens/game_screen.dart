import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../components/card_selection_widget.dart';
import '../models/economy.dart';
import '../models/game_role.dart';
import '../models/user_profile.dart';
import '../services/room_service.dart';
import '../services/user_profile_service.dart';
import '../services/voice_service.dart';
import '../services/wallet_service.dart';
import '../utils/app_theme.dart';
import '../utils/dev_mode.dart';
import '../widgets/handdrawn_components.dart';
import 'lobby_screen.dart';
import 'room_lobby_screen.dart';

/// Screens 8, 9, and 10 — Active Gameplay, Waiting Turn, Round Result, and Score Board.
class GameScreen extends StatefulWidget {
  final String roomId;
  final RoomService? roomService;
  final WalletService? walletService;
  final Stream<DocumentSnapshot<Map<String, dynamic>>>? roomStream;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? playersStream;
  final Stream<UserProfile?>? profileStream;
  final String? currentUserIdOverride;
  final VoiceService? voiceService;

  const GameScreen({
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
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  RoomService? _lazyRoomService;
  WalletService? _lazyWalletService;
  bool _isDevTestMode = DevMode.isEnabled;
  String? _selectedPlayerId;
  bool _isGuessing = false;
  bool _isStartingNextRound = false;
  bool _isCreatingPlayAgain = false;
  bool _isAutoPicking = false;
  bool _claimAttempted = false;
  bool _isClaiming = false;
  bool _claimFailed = false;

  WalletService get _walletService =>
      widget.walletService ?? (_lazyWalletService ??= FirestoreWalletService());

  VoiceService get _voiceService =>
      widget.voiceService ?? VoiceService.instance;

  @override
  void initState() {
    super.initState();
    DevMode.enabled.addListener(_handleDevModeChanged);
    _voiceService.observeRoom(widget.roomId);
  }

  @override
  void didUpdateWidget(covariant GameScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      unawaited(_voiceService.stopObservingRoom(oldWidget.roomId));
      _voiceService.observeRoom(widget.roomId);
    }
  }

  @override
  void dispose() {
    DevMode.enabled.removeListener(_handleDevModeChanged);
    unawaited(_voiceService.stopObservingRoom(widget.roomId));
    unawaited(_voiceService.leaveVoice());
    super.dispose();
  }

  void _handleDevModeChanged() {
    if (!mounted) return;
    setState(() {
      _isDevTestMode = DevMode.isEnabled;
      if (!_isDevTestMode) {
        _selectedPlayerId = _authUserId;
      }
    });
  }

  RoomService get _roomService =>
      widget.roomService ?? (_lazyRoomService ??= RoomService());

  String? get _authUserId {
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

  QueryDocumentSnapshot<Map<String, dynamic>>? _findPlayerDoc(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String? id,
  ) {
    if (id == null) return null;
    for (final doc in docs) {
      if (doc.id == id) return doc;
    }
    return null;
  }

  String _resolveActivePlayerId(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    if (_isDevTestMode && _selectedPlayerId != null) {
      if (_findPlayerDoc(docs, _selectedPlayerId) != null) {
        return _selectedPlayerId!;
      }
    }
    final authUid = _authUserId;
    if (authUid != null && _findPlayerDoc(docs, authUid) != null) {
      return authUid;
    }
    if (docs.isNotEmpty) return docs.first.id;
    return authUid ?? '';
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

  bool _isRoleCompleted(List<String> completedRoles, String? role) {
    if (role == null || role.isEmpty) return false;
    final lower = role.toLowerCase();
    for (final done in completedRoles) {
      if (done.toLowerCase() == lower) return true;
    }
    return false;
  }

  Future<void> _autoPickRemaining(
    Map<String, dynamic> roomData,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs,
  ) async {
    if (!_isDevTestMode || _isAutoPicking) return;
    setState(() => _isAutoPicking = true);
    try {
      final rawSelections = roomData['cardSelections'];
      final selections = rawSelections is Map
          ? Map<String, dynamic>.from(rawSelections)
          : <String, dynamic>{};

      final takenCardIndices = <int>{};
      final pickedPlayers = <String>{};
      for (final entry in selections.entries) {
        final idx = int.tryParse(entry.key.toString());
        if (idx != null) takenCardIndices.add(idx);
        final val = entry.value;
        if (val is String) {
          pickedPlayers.add(val);
        } else if (val is Map && val['playerId'] != null) {
          pickedPlayers.add(val['playerId'].toString());
        }
      }

      final availableCards = [
        for (int c = 1; c <= 6; c++)
          if (!takenCardIndices.contains(c)) c,
      ];

      int cardCursor = 0;
      for (final doc in playerDocs) {
        if (pickedPlayers.contains(doc.id)) continue;
        if (cardCursor >= availableCards.length) break;
        await _roomService.selectRoleCard(
          roomId: widget.roomId,
          playerId: doc.id,
          cardIndex: availableCards[cardCursor],
        );
        cardCursor++;
      }
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isAutoPicking = false);
    }
  }

  Widget? _buildDebugChip(
    Map<String, dynamic> roomData,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs,
    String activePlayerId, {
    bool isRoleSelection = false,
    bool isScoreBoard = false,
  }) {
    if (!_isDevTestMode || isScoreBoard) return null;
    if (playerDocs.isEmpty && !isRoleSelection) return null;

    return FloatingDebugChip(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (playerDocs.isNotEmpty)
              DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value:
                      activePlayerId.isNotEmpty &&
                          _findPlayerDoc(playerDocs, activePlayerId) != null
                      ? activePlayerId
                      : playerDocs.first.id,
                  dropdownColor: AppColors.cardWhite,
                  isDense: true,
                  iconEnabledColor: AppColors.inkNavy,
                  style: GoogleFonts.patrickHand(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                  ),
                  items: [
                    for (final doc in playerDocs)
                      DropdownMenuItem<String>(
                        value: doc.id,
                        child: Text(
                          _formatDevPlayerOption(doc.data()),
                          style: GoogleFonts.patrickHand(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkNavy,
                          ),
                        ),
                      ),
                  ],
                  onChanged: (newId) {
                    if (newId != null) {
                      setState(() => _selectedPlayerId = newId);
                    }
                  },
                ),
              ),
            if (isRoleSelection) ...[
              const SizedBox(width: 6),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: _isAutoPicking
                      ? null
                      : () => _autoPickRemaining(roomData, playerDocs),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.hatchGreenLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.inkNavy, width: 1.5),
                    ),
                    child: Text(
                      _isAutoPicking ? 'PICKING...' : 'AUTO-PICK ALL',
                      style: GoogleFonts.kalam(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkNavy,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _handleGuess(
    String targetPlayerId,
    String guessingPlayerId,
  ) async {
    if (_isGuessing || guessingPlayerId.isEmpty) return;
    setState(() => _isGuessing = true);
    try {
      final result = await _roomService.makeGuess(
        roomId: widget.roomId,
        guessingPlayerId: guessingPlayerId,
        targetPlayerId: targetPlayerId,
      );
      if (!mounted) return;
      final bool isCorrect = result['isCorrect'] == true;
      final String guesserName =
          (result['guessingPlayerName'] as String?) ?? 'You';
      final String targetName =
          (result['targetPlayerName'] as String?) ?? 'Player';
      final String targetRole = (result['targetRole'] as String?) ?? '';
      final String message = (result['message'] as String?) ?? '';

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: AppColors.modalBarrier,
        builder: (dialogContext) => GuessResultDialog(
          isCorrect: isCorrect,
          guesserName: guesserName,
          targetName: targetName,
          targetRole: targetRole,
          message: message,
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isGuessing = false);
    }
  }

  Future<void> _handleStartNextRound() async {
    if (_isStartingNextRound) return;
    setState(() => _isStartingNextRound = true);
    try {
      await _roomService.startNextRound(roomId: widget.roomId);
    } catch (e) {
      if (!mounted) return;
      showNotebookSnackBar(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isStartingNextRound = false);
    }
  }

  Future<void> _claimSettlementOnce() async {
    if (_isClaiming) return;
    setState(() {
      _isClaiming = true;
      _claimFailed = false;
    });
    try {
      await _walletService.claimPayout(roomId: widget.roomId);
      PlayerSessionStore.setActiveRoomId(null);
    } catch (_) {
      if (mounted) {
        setState(() => _claimFailed = true);
      }
    } finally {
      if (mounted) {
        setState(() => _isClaiming = false);
      }
    }
  }

  String _formatDevPlayerOption(Map<String, dynamic> data) {
    final String name = (data['name'] as String?) ?? 'Player';
    final String role = (data['role'] as String?) ?? '';
    return role.isNotEmpty ? '$name ($role)' : name;
  }

  Future<void> _handlePlayAgain(String fallbackName) async {
    if (_isCreatingPlayAgain) return;
    setState(() => _isCreatingPlayAgain = true);
    try {
      await _voiceService.leaveVoice();
      final name = PlayerSessionStore.playerName.value.trim().isNotEmpty
          ? PlayerSessionStore.playerName.value.trim()
          : fallbackName;
      final newRoomId = await _roomService.createRoom(playerName: name);
      try {
        await UserProfileService().setActiveRoomId(newRoomId);
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              RoomLobbyScreen(roomId: newRoomId, voiceService: _voiceService),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      await _handleBackToLobby();
    } finally {
      if (mounted) setState(() => _isCreatingPlayAgain = false);
    }
  }

  Future<void> _handleBackToLobby() async {
    await _voiceService.leaveVoice();
    try {
      await UserProfileService().setActiveRoomId(null);
    } catch (_) {}
    PlayerSessionStore.setActiveRoomId(null);
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const LobbyScreen()));
    }
  }

  void _openMySecretChit(String myName, String myRole) {
    final parsed = _parseRole(myRole);
    final int points = parsed?.points ?? 0;
    final String upperRole = (parsed?.displayName ?? myRole).toUpperCase();

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: AppColors.modalBarrier,
      builder: (_) => SecretRoleRevealDialog(
        playerName: myName,
        role: upperRole,
        points: points,
      ),
    );
  }

  List<Map<String, dynamic>> _buildPlayerScoreData(
    Map<String, dynamic> roomData,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs,
  ) {
    final Map<String, Map<int, int>> roundScoresByPlayer = {};
    final dynamic rawHistory = roomData['roundHistory'];

    if (rawHistory is Map) {
      for (final entry in rawHistory.entries) {
        final dynamic roundVal = entry.value;
        if (roundVal is! Map) continue;

        final int rNum =
            (roundVal['roundNumber'] as num?)?.toInt() ??
            int.tryParse(entry.key.toString().replaceFirst('round_', '')) ??
            1;
        final dynamic roundPlayers = roundVal['players'];
        if (roundPlayers is List) {
          for (final rp in roundPlayers) {
            if (rp is! Map) continue;
            final String? pid = rp['playerId']?.toString();
            final int rScore = (rp['roundScore'] as num?)?.toInt() ?? 0;
            if (pid != null) {
              roundScoresByPlayer.putIfAbsent(pid, () => {})[rNum] = rScore;
            }
          }
        }
      }
    }

    final int currentRound =
        ((roomData['currentRound'] ?? roomData['round']) as num?)?.toInt() ?? 1;
    final int entryFee = (roomData['entryFee'] as num?)?.toInt() ?? kEntryFee;
    final Map<String, dynamic>? settlementMap = roomData['settlement'] is Map
        ? Map<String, dynamic>.from(roomData['settlement'] as Map)
        : null;
    final Map<String, dynamic>? payoutsMap = settlementMap?['payouts'] is Map
        ? Map<String, dynamic>.from(settlementMap!['payouts'] as Map)
        : null;

    final list = <Map<String, dynamic>>[];
    for (final doc in playerDocs) {
      final data = doc.data();
      final String name = (data['name'] as String?) ?? 'Player';
      final int totalPts = (data['score'] as num?)?.toInt() ?? 0;
      final int liveRoundPts = (data['roundScore'] as num?)?.toInt() ?? 0;
      final rMap = Map<int, int>.from(roundScoresByPlayer[doc.id] ?? const {});
      if (!rMap.containsKey(currentRound) && liveRoundPts > 0) {
        rMap[currentRound] = liveRoundPts;
      }

      final int? payout = payoutsMap != null && payoutsMap.containsKey(doc.id)
          ? (payoutsMap[doc.id] as num?)?.toInt()
          : null;
      final int? net = payout != null ? payout - entryFee : null;

      list.add({
        'id': doc.id,
        'name': name,
        'roundPoints': liveRoundPts,
        'roundScores': rMap,
        'totalPoints': totalPts,
        'payout': payout,
        'net': net,
      });
    }

    list.sort((a, b) {
      final cmp = (b['totalPoints'] as int).compareTo(a['totalPoints'] as int);
      if (cmp != 0) return cmp;
      return (a['name'] as String).compareTo(b['name'] as String);
    });
    return list;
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
                voiceRoomId: widget.roomId,
                voiceService: _voiceService,
                onBack: _handleBackToLobby,
              ),
              Center(
                child: Text(
                  'Error loading game state.',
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
        if (roomData == null) {
          return NotebookStage(
            children: [
              TopBar(
                voiceRoomId: widget.roomId,
                voiceService: _voiceService,
                onBack: _handleBackToLobby,
              ),
              Center(
                child: Text(
                  'Loading table...',
                  style: GoogleFonts.kalam(
                    fontSize: 22,
                    color: AppColors.inkNavy,
                  ),
                ),
              ),
            ],
          );
        }

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _playersStream,
          builder: (context, playersSnapshot) {
            final playerDocs = playersSnapshot.data?.docs ?? const [];
            if (playerDocs.isEmpty) {
              return NotebookStage(
                children: [
                  TopBar(
                    voiceRoomId: widget.roomId,
                    voiceService: _voiceService,
                    onBack: _handleBackToLobby,
                  ),
                  Center(
                    child: Text(
                      'Waiting for players...',
                      style: GoogleFonts.kalam(
                        fontSize: 22,
                        color: AppColors.inkNavy,
                      ),
                    ),
                  ),
                ],
              );
            }

            final String status =
                (roomData['status'] as String?) ?? 'roleSelection';
            final String activePlayerId = _resolveActivePlayerId(playerDocs);
            final debugChip = _buildDebugChip(
              roomData,
              playerDocs,
              activePlayerId,
              isRoleSelection: status == 'roleSelection',
              isScoreBoard: status == 'round_result' || status == 'completed',
            );

            if (status == 'roleSelection') {
              return CardSelectionWidget(
                roomId: widget.roomId,
                roomData: roomData,
                playerDocs: playerDocs,
                currentUserId: activePlayerId,
                floatingDebugChip: debugChip,
                roomService: widget.roomService,
                voiceService: _voiceService,
                onBack: _handleBackToLobby,
                onRevealRole: (playerName, role, points) {
                  if (!mounted) return;
                  showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    barrierColor: AppColors.modalBarrier,
                    builder: (_) => SecretRoleRevealDialog(
                      playerName: playerName,
                      role: role,
                      points: points,
                    ),
                  );
                },
              );
            }

            if (status == 'round_result' || status == 'completed') {
              return _buildScoreBoardScreen(
                roomData: roomData,
                playerDocs: playerDocs,
                activePlayerId: activePlayerId,
                isFinalScore: status == 'completed',
                debugChip: debugChip,
              );
            }

            return _buildActiveTurnScreen(
              roomData: roomData,
              playerDocs: playerDocs,
              activePlayerId: activePlayerId,
              debugChip: debugChip,
            );
          },
        );
      },
    );
  }

  Widget _buildActiveTurnScreen({
    required Map<String, dynamic> roomData,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs,
    required String activePlayerId,
    required Widget? debugChip,
  }) {
    final String currentTurnPlayerId =
        (roomData['currentTurnPlayerId'] as String?) ?? '';
    final String currentRole = (roomData['currentRole'] as String?) ?? 'Raja';
    final String currentTargetRole =
        (roomData['currentTargetRole'] as String?) ?? 'Rani';
    final List<String> completedRoles = List<String>.from(
      (roomData['completedRoles'] as List<dynamic>?)?.map(
            (e) => e.toString(),
          ) ??
          const [],
    );

    final bool isMyTurn = currentTurnPlayerId == activePlayerId;
    final myDoc = _findPlayerDoc(playerDocs, activePlayerId);
    final myData = myDoc?.data() ?? const <String, dynamic>{};
    final String myName = (myData['name'] as String?) ?? 'Player';
    final String myRole = (myData['role'] as String?) ?? '';

    final turnDoc = _findPlayerDoc(playerDocs, currentTurnPlayerId);
    final String turnPlayerName =
        (turnDoc?.data()['name'] as String?) ?? 'Player';

    final seats =
        assignPlayersToTableSeats<QueryDocumentSnapshot<Map<String, dynamic>>>(
          players: playerDocs,
          getId: (doc) => doc.id,
          currentPlayerId: activePlayerId,
        );

    final seatWidgets = <TableSeatSlot, Widget>{};
    for (final slot in kClockwiseTableSeats) {
      final doc = seats[slot];
      if (doc == null) {
        seatWidgets[slot] = const TableSeatCard(name: 'EMPTY', isEmpty: true);
        continue;
      }

      final data = doc.data();
      final String name = (data['name'] as String?) ?? 'Player';
      final String role = (data['role'] as String?) ?? '';
      final bool isSelf = doc.id == activePlayerId;
      final bool isTurnHolder = doc.id == currentTurnPlayerId;
      final bool completed = _isRoleCompleted(completedRoles, role);

      final String devRoleSuffix =
          (_isDevTestMode && role.isNotEmpty) ? ' · $role' : '';

      Widget buildSeat({
        required String? badgeText,
        required Color badgeColor,
        required String? subtitle,
        NotebookHatchStyle hatch = NotebookHatchStyle.none,
        Color? backgroundColor,
        VoidCallback? onTap,
      }) {
        return AnimatedBuilder(
          animation: _voiceService,
          builder: (context, _) {
            final bool isSpeaking = _voiceService.isSpeaking[doc.id] == true;
            final SeatVoiceStatus voiceStatus = _voiceService.seatVoiceStatus(
              doc.id,
              selfUidOverride: activePlayerId,
            );
            final bool canMutePeer =
                !isSelf &&
                _voiceService.isJoined &&
                _voiceService.isPeerInVoice(doc.id);
            return TableSeatCard(
              name: name,
              badgeText: badgeText,
              badgeColor: badgeColor,
              subtitle: subtitle,
              hatch: hatch,
              backgroundColor: backgroundColor,
              isSpeaking: isSpeaking,
              voiceStatus: voiceStatus,
              onTap: onTap,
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

      if (isSelf) {
        seatWidgets[slot] = buildSeat(
          badgeText: isMyTurn ? 'YOUR TURN' : 'YOU',
          badgeColor: isMyTurn ? AppColors.warningRed : AppColors.inkNavy,
          subtitle: isMyTurn ? 'Tap GUESS card$devRoleSuffix' : 'Bottom seat$devRoleSuffix',
          hatch: NotebookHatchStyle.blue,
        );
      } else if (completed) {
        seatWidgets[slot] = buildSeat(
          badgeText: 'COMPLETED ✓',
          badgeColor: AppColors.penGreen,
          subtitle: role.isNotEmpty ? role : 'Done',
          backgroundColor: AppColors.cardWhite,
        );
      } else if (isMyTurn) {
        seatWidgets[slot] = buildSeat(
          badgeText: 'GUESS',
          badgeColor: AppColors.warningRed,
          subtitle: 'Find $currentTargetRole$devRoleSuffix',
          hatch: NotebookHatchStyle.green,
          onTap: _isGuessing
              ? null
              : () => _handleGuess(doc.id, activePlayerId),
        );
      } else if (isTurnHolder) {
        seatWidgets[slot] = buildSeat(
          badgeText: 'TURN',
          badgeColor: AppColors.warningRed,
          subtitle: 'Finding $currentTargetRole$devRoleSuffix',
          hatch: NotebookHatchStyle.yellow,
        );
      } else {
        seatWidgets[slot] = buildSeat(
          badgeText: 'IN PLAY',
          badgeColor: AppColors.captionGrey,
          subtitle: 'Waiting$devRoleSuffix',
          backgroundColor: AppColors.cardWhite,
        );
      }
    }

    return NotebookStage(
      floatingDebugChip: debugChip,
      debugChipAtBottomLeft: true,
      children: [
        TopBar(
          voiceRoomId: widget.roomId,
          voiceService: _voiceService,
          onBack: _handleBackToLobby,
        ),
        TableLayout(
          tableHatch: NotebookHatchStyle.yellow,
          tableChild: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoleChainBar(
                currentRole: currentRole,
                completedRoles: completedRoles,
              ),
              if (isMyTurn) ...[
                Transform.rotate(
                  angle: -0.6 * math.pi / 180.0,
                  child: Text(
                    "IT'S YOUR TURN!",
                    textAlign: TextAlign.center,
                    style: GoogleFonts.kalam(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: AppColors.inkNavy,
                      height: 1.0,
                    ),
                  ),
                ),
                Text(
                  'Tap a player card marked GUESS to find $currentTargetRole!',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.caveat(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warningRed,
                    height: 1.0,
                  ),
                ),
              ] else ...[
                Text(
                  "$turnPlayerName's turn to find $currentTargetRole!",
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.kalam(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                    height: 1.05,
                  ),
                ),
                Text(
                  "WAIT FOR OTHER PLAYERS' GUESS...",
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.caveat(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.captionGrey,
                    height: 1.0,
                  ),
                ),
              ],
              NotebookCard(
                width: 262,
                height: 44,
                backgroundColor: AppColors.cardWhite,
                rotationDegrees: 1.5,
                shadowOffset: const Offset(2, 3),
                onTap: () => _openMySecretChit(myName, myRole),
                child: Center(
                  child: Text(
                    'YOUR SECRET CHIT – TAP TO UNFOLD',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.kalam(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkNavy,
                    ),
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
          currentUid: activePlayerId,
          selfDisplayName: myName,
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
  }

  Widget _buildScoreBoardScreen({
    required Map<String, dynamic> roomData,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> playerDocs,
    required String activePlayerId,
    required bool isFinalScore,
    required Widget? debugChip,
  }) {
    final int currentRound =
        ((roomData['currentRound'] ?? roomData['round']) as num?)?.toInt() ?? 1;
    final int roundsTotal = (roomData['roundsTotal'] as num?)?.toInt() ?? 3;
    final String? hostId = roomData['hostId'] as String?;
    final String? authUid = _authUserId;
    final bool isHost =
        hostId != null &&
        ((authUid != null && hostId == authUid) ||
            (_isDevTestMode && hostId == activePlayerId));

    final playerScores = _buildPlayerScoreData(roomData, playerDocs);
    final activeDoc = _findPlayerDoc(playerDocs, activePlayerId);
    final String activeName =
        (activeDoc?.data()['name'] as String?) ??
        PlayerSessionStore.effectiveName;

    if (isFinalScore && roomData['settlement'] != null && !_claimAttempted) {
      _claimAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _claimSettlementOnce();
      });
    }

    return NotebookStage(
      floatingDebugChip: debugChip,
      debugChipAtBottomLeft: true,
      children: [
        TopBar(
          profileStream: widget.profileStream,
          voiceRoomId: widget.roomId,
          voiceService: _voiceService,
          onBack: _handleBackToLobby,
        ),
        Positioned(
          left: 262,
          top: 10,
          width: 320,
          height: 62,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isFinalScore
                      ? '★ GOOD GAME!'
                      : 'ROUND $currentRound COMPLETE',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.kalam(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: AppColors.inkNavy,
                    height: 1.0,
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: isFinalScore
                    ? ValueListenableBuilder<int>(
                        valueListenable: PlayerSessionStore.balance,
                        builder: (context, liveBal, _) => Text(
                          'Final score card · Your balance: $liveBal',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.caveat(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.captionGrey,
                            height: 1.05,
                          ),
                        ),
                      )
                    : Text(
                        'Round $currentRound of $roundsTotal standings:',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.caveat(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.captionGrey,
                          height: 1.05,
                        ),
                      ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 122,
          top: 76,
          width: 600,
          height: 248,
          child: NotebookScoreTable(
            playerScores: playerScores,
            isFinalScore: isFinalScore,
          ),
        ),
        if (isFinalScore) ...[
          if (_claimFailed)
            Positioned(
              left: 102,
              top: 336,
              width: 140,
              height: 44,
              child: NotebookCard(
                width: 140,
                height: 44,
                hatch: NotebookHatchStyle.yellow,
                borderColor: AppColors.warningRed,
                enabled: !_isClaiming,
                onTap: _claimSettlementOnce,
                child: Center(
                  child: Text(
                    _isClaiming ? 'CLAIMING...' : 'RETRY CLAIM',
                    style: GoogleFonts.kalam(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: AppColors.warningRed,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 258,
            top: 336,
            width: 150,
            height: 44,
            child: NotebookCard(
              width: 150,
              height: 44,
              hatch: NotebookHatchStyle.green,
              enabled: !_isCreatingPlayAgain,
              onTap: () => _handlePlayAgain(activeName),
              child: Center(
                child: Text(
                  _isCreatingPlayAgain ? 'CREATING...' : 'PLAY AGAIN',
                  style: GoogleFonts.kalam(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 436,
            top: 336,
            width: 150,
            height: 44,
            child: NotebookCard(
              width: 150,
              height: 44,
              hatch: NotebookHatchStyle.blue,
              onTap: _handleBackToLobby,
              child: Center(
                child: Text(
                  'BACK TO LOBBY',
                  style: GoogleFonts.kalam(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkNavy,
                  ),
                ),
              ),
            ),
          ),
        ] else ...[
          if (isHost)
            Positioned(
              left: 302,
              top: 336,
              width: 240,
              height: 44,
              child: NotebookCard(
                width: 240,
                height: 44,
                hatch: NotebookHatchStyle.green,
                enabled: !_isStartingNextRound,
                onTap: _handleStartNextRound,
                child: Center(
                  child: Text(
                    _isStartingNextRound
                        ? 'STARTING...'
                        : 'START ROUND ${currentRound + 1}',
                    style: GoogleFonts.kalam(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: AppColors.inkNavy,
                    ),
                  ),
                ),
              ),
            )
          else
            Positioned(
              left: 130,
              top: 340,
              width: 600,
              child: Text(
                'Waiting for host to start Round ${currentRound + 1}...',
                textAlign: TextAlign.center,
                style: GoogleFonts.caveat(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkNavy,
                ),
              ),
            ),
        ],
        RoomVoiceChip(
          roomId: widget.roomId,
          voiceService: _voiceService,
          currentUid: activePlayerId,
          selfDisplayName: activeName,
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
  }
}

/// Horizontal 6-step role chain bar (`24px` circles + red completed rings + 8-9px Kalam labels).
class _RoleChainBar extends StatelessWidget {
  final String currentRole;
  final List<String> completedRoles;

  const _RoleChainBar({
    required this.currentRole,
    required this.completedRoles,
  });

  static const _shortMarks = {
    GameRole.raja: 'Rj',
    GameRole.rani: 'Rn',
    GameRole.manthiri: 'M',
    GameRole.sippai: 'S',
    GameRole.police: 'P',
    GameRole.thirudan: 'T',
  };

  @override
  Widget build(BuildContext context) {
    final completedLower = {for (final r in completedRoles) r.toLowerCase()};
    final currentLower = currentRole.toLowerCase();

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (int i = 0; i < GameRole.values.length; i++) ...[
          if (i > 0)
            Container(
              width: 8,
              height: 2,
              margin: const EdgeInsets.only(bottom: 11),
              color: AppColors.inkNavy.withValues(alpha: 0.45),
            ),
          Builder(
            builder: (context) {
              final role = GameRole.values[i];
              final lower = role.displayName.toLowerCase();
              final bool isDone = completedLower.contains(lower);
              final bool isCurrent = currentLower == lower;

              return SizedBox(
                width: 46,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isDone
                            ? AppColors.hatchGreenLight
                            : (isCurrent
                                  ? AppColors.hatchBlueDark
                                  : AppColors.cardWhite),
                        border: Border.all(
                          color: isDone
                              ? AppColors.marginCrimson
                              : AppColors.inkNavy,
                          width: isDone ? 2.4 : (isCurrent ? 2.4 : 1.6),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _shortMarks[role] ?? role.displayName[0],
                        style: GoogleFonts.kalam(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: isDone
                              ? AppColors.marginCrimson
                              : AppColors.inkNavy,
                          height: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      role.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.kalam(
                        fontSize: 8.5,
                        fontWeight: isCurrent || isDone
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isDone
                            ? AppColors.marginCrimson
                            : AppColors.inkNavy,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
