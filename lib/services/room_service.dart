import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/economy.dart';
import '../models/game_role.dart';
import '../utils/dev_mode.dart';
import 'role_service.dart';

class RoomService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  RoomService({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  Future<String> createRoom({
    required String playerName,
    int roundsTotal = 3,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final roomId = _generateRoomId();

    final roomRef = _firestore.collection('rooms').doc(roomId);

    await roomRef.set({
      'hostId': user.uid,
      'status': 'waiting',
      'currentTurnPlayerId': '',
      'currentRajaId': '',
      'currentRole': '',
      'currentTargetRole': '',
      'completedRoles': [],
      'round': 1,
      'currentRound': 1,
      'roundsTotal': roundsTotal,
      'entryFee': kEntryFee,
      'pot': kPot,
      'createdAt': Timestamp.now(),
    });

    await roomRef.collection('players').doc(user.uid).set({
      'name': playerName,
      'role': '',
      'rolePoints': 0,
      'roundScore': 0,
      'score': 0,
      'isReady': false,
      'paid': false,
      'paymentSeq': 0,
      'joinedAt': Timestamp.now(),
      'isConnected': true,
    });

    return roomId;
  }

  Future<void> updateRoundsTotal({
    required String roomId,
    required int roundsTotal,
  }) async {
    if (roundsTotal < 1 || roundsTotal > 10) {
      throw Exception('Number of rounds must be between 1 and 10.');
    }

    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);
    await roomRef.update({'roundsTotal': roundsTotal});
  }

  Future<void> joinRoom({
    required String roomId,
    required String playerName,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);

    final roomSnapshot = await roomRef.get();

    if (!roomSnapshot.exists) {
      throw Exception('Room not found.');
    }

    final playerRef = roomRef.collection('players').doc(user.uid);

    final existingPlayer = await playerRef.get();

    if (existingPlayer.exists) {
      throw Exception('You are already in this room.');
    }

    final playersSnapshot = await roomRef.collection('players').get();

    if (playersSnapshot.docs.length >= 6) {
      throw Exception('Room is full. Maximum 6 players.');
    }

    await playerRef.set({
      'name': playerName,
      'role': '',
      'rolePoints': 0,
      'roundScore': 0,
      'score': 0,
      'isReady': false,
      'paid': false,
      'paymentSeq': 0,
      'joinedAt': Timestamp.now(),
      'isConnected': true,
    });
  }

  Future<void> toggleReady({
    required String roomId,
    required bool isReady,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final playerRef = _firestore
        .collection('rooms')
        .doc(roomId)
        .collection('players')
        .doc(user.uid);

    await playerRef.update({'isReady': isReady});
  }

  Future<void> addSamplePlayers({required String roomId}) async {
    if (!DevMode.isEnabled) {
      throw Exception('Developer mode must be enabled to add sample players.');
    }

    final user = _auth.currentUser;
    final roomRef = _firestore.collection('rooms').doc(roomId);
    final roomSnap = await roomRef.get();
    final roomData = roomSnap.data();
    if (!roomSnap.exists || roomData == null) {
      throw Exception('Room does not exist.');
    }
    if (user == null || roomData['hostId'] != user.uid) {
      throw Exception('Only the host can add sample players.');
    }

    final existingSnapshot = await roomRef.collection('players').get();
    final int freeSlots = 6 - existingSnapshot.docs.length;

    if (freeSlots <= 0) {
      throw Exception('Room is already full. No free slots available.');
    }

    final existingIds = existingSnapshot.docs.map((doc) => doc.id).toSet();

    final samplePlayers = [
      {'id': 'sample_arun', 'name': 'Arun'},
      {'id': 'sample_kumar', 'name': 'Kumar'},
      {'id': 'sample_suresh', 'name': 'Suresh'},
      {'id': 'sample_vijay', 'name': 'Vijay'},
      {'id': 'sample_praveen', 'name': 'Praveen'},
    ];

    int added = 0;
    for (final player in samplePlayers) {
      if (added >= freeSlots) break;
      final sampleId = player['id']!;
      if (existingIds.contains(sampleId)) continue;

      await roomRef.collection('players').doc(sampleId).set({
        'name': player['name'],
        'role': '',
        'rolePoints': 0,
        'roundScore': 0,
        'score': 0,
        'isReady': true,
        'paid': true,
        'paymentSeq': 0,
        'joinedAt': Timestamp.now(),
        'isConnected': true,
      });
      added++;
    }
  }

  String _generateRoomId() {
    const characters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random();

    return List.generate(
      6,
      (_) => characters[random.nextInt(characters.length)],
    ).join();
  }

  Future<List<String>> _playerIds(
    DocumentReference<Map<String, dynamic>> roomRef,
  ) async {
    final snap = await roomRef.collection('players').orderBy('joinedAt').get();
    return snap.docs.map((d) => d.id).toList();
  }

  Future<void> startGame({required String roomId}) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);

    // Get all players
    final playersSnapshot = await roomRef
        .collection('players')
        .orderBy('joinedAt')
        .get();

    final players = playersSnapshot.docs;

    // Requires exactly 6 players
    if (players.length != 6) {
      throw Exception('The game requires exactly 6 players.');
    }

    // Make sure everybody is ready
    final allReady = players.every((player) {
      final data = player.data();

      return data['isReady'] == true;
    });

    if (!allReady) {
      throw Exception('All players must be ready.');
    }

    final allPaid = players.every((player) {
      final data = player.data();
      if (DevMode.isEnabled && player.id.startsWith('sample_')) {
        return true;
      }
      return data['paid'] == true;
    });

    if (!allPaid) {
      throw Exception('All players must pay the entry fee before starting.');
    }

    // Generate random secret roles for Cards 1..6
    final roles = RoleService.generateRandomRoles();
    final Map<String, dynamic> secretCards = {};

    for (int i = 0; i < 6; i++) {
      final cardNum = i + 1;
      secretCards['$cardNum'] = {
        'role': roles[i].displayName,
        'rolePoints': roles[i].points,
      };
    }

    await _firestore.runTransaction((transaction) async {
      final roomSnapshot = await transaction.get(roomRef);
      if (!roomSnapshot.exists) {
        throw Exception('Room does not exist.');
      }

      final roomData = roomSnapshot.data() as Map<String, dynamic>;

      if (roomData['hostId'] != user.uid) {
        throw Exception('Only the host can start the game.');
      }

      final String status = roomData['status']?.toString() ?? '';
      if (status != 'waiting') {
        // Double-tap protection
        return;
      }

      final int roundsTotal = (roomData['roundsTotal'] is int)
          ? roomData['roundsTotal'] as int
          : int.tryParse(roomData['roundsTotal']?.toString() ?? '3') ?? 3;

      for (int i = 0; i < players.length; i++) {
        final playerRef = players[i].reference;

        transaction.update(playerRef, {
          'role': '',
          'rolePoints': 0,
          'roundScore': 0,
          'score': 0,
          'selectedCardIndex': null,
        });
      }

      final timestamp = FieldValue.serverTimestamp();

      // Start blind card selection phase
      transaction.update(roomRef, {
        'status': 'roleSelection',
        'currentTurnPlayerId': '',
        'currentRajaId': '',
        'currentRole': '',
        'currentTargetRole': '',
        'completedRoles': [],
        'round': 1,
        'currentRound': 1,
        'roundsTotal': roundsTotal,
        'secretCards': secretCards,
        'cardSelections': {},
        'selectedCardsCount': 0,
        'gameStartedAt': timestamp,
        'lastActionMessage': 'Round 1 / $roundsTotal: Select your secret card!',
        'lastActionTimestamp': timestamp,
        'lastAction': {
          'type': 'card_selection_start',
          'message': 'Round 1 / $roundsTotal: Select your secret card!',
          'timestamp': timestamp,
        },
      });
    });
  }

  Future<void> selectRoleCard({
    required String roomId,
    required String playerId,
    required int cardIndex,
  }) async {
    if (cardIndex < 1 || cardIndex > 6) {
      throw Exception('Invalid card selection.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);
    final playerRef = roomRef.collection('players').doc(playerId);
    final ids = await _playerIds(roomRef);

    await _firestore.runTransaction((transaction) async {
      final roomSnapshot = await transaction.get(roomRef);
      if (!roomSnapshot.exists) {
        throw Exception('Room does not exist.');
      }

      final roomData = roomSnapshot.data() as Map<String, dynamic>;
      final String status = roomData['status']?.toString() ?? '';

      if (status != 'roleSelection') {
        throw Exception('Card selection is not active.');
      }

      final Map<String, dynamic> cardSelections =
          (roomData['cardSelections'] is Map<String, dynamic>)
              ? Map<String, dynamic>.from(roomData['cardSelections'] as Map)
              : {};

      final String cardIndexKey = '$cardIndex';

      // Check if cardIndex is already selected by anyone
      if (cardSelections.containsKey(cardIndexKey)) {
        throw Exception('This card has already been selected. Please choose another card.');
      }

      // Check if this player has already selected a card
      for (final entry in cardSelections.entries) {
        final selection = entry.value;
        if (selection is Map<String, dynamic> && selection['playerId'] == playerId) {
          throw Exception('You have already selected a card.');
        }
      }

      // Fetch secret card assignment for cardIndex
      final Map<String, dynamic> secretCards =
          (roomData['secretCards'] is Map<String, dynamic>)
              ? roomData['secretCards'] as Map<String, dynamic>
              : {};

      final cardData = secretCards[cardIndexKey] as Map<String, dynamic>?;
      if (cardData == null) {
        throw Exception('Card configuration error.');
      }

      // Read all player docs transactionally before any writes
      final playerSnapshots = await Future.wait(
        ids.map((id) => transaction.get(roomRef.collection('players').doc(id))),
      );

      DocumentSnapshot<Map<String, dynamic>>? playerSnapshot;
      for (final snap in playerSnapshots) {
        if (snap.id == playerId) {
          playerSnapshot = snap;
          break;
        }
      }

      if (playerSnapshot == null || !playerSnapshot.exists) {
        throw Exception('Player not found in room.');
      }
      final playerData = playerSnapshot.data() as Map<String, dynamic>;
      final playerName = playerData['name']?.toString() ?? 'Player';

      final String assignedRole = cardData['role']?.toString() ?? '';
      final int assignedRolePoints = (cardData['rolePoints'] is int)
          ? cardData['rolePoints'] as int
          : int.tryParse(cardData['rolePoints']?.toString() ?? '0') ?? 0;

      final timestamp = FieldValue.serverTimestamp();

      // Record card selection
      cardSelections[cardIndexKey] = {
        'playerId': playerId,
        'playerName': playerName,
        'selectedAt': DateTime.now().toIso8601String(),
      };

      final int newSelectedCardsCount = cardSelections.length;

      // Update player doc with role and selected card
      transaction.update(playerRef, {
        'role': assignedRole,
        'rolePoints': assignedRolePoints,
        'selectedCardIndex': cardIndex,
      });

      // Update room doc
      if (newSelectedCardsCount == 6) {
        // All 6 players have selected their cards! Automatically start playing phase.
        String rajaPlayerId = '';

        for (final pDoc in playerSnapshots) {
          final pId = pDoc.id;
          final String pRole = (pId == playerId)
              ? assignedRole
              : (pDoc.data()?['role']?.toString() ?? '');

          if (pRole.toLowerCase() == GameRole.raja.displayName.toLowerCase()) {
            rajaPlayerId = pId;
          }
        }

        final int currentRound = (roomData['currentRound'] is int)
            ? roomData['currentRound'] as int
            : (roomData['round'] is int)
                ? roomData['round'] as int
                : int.tryParse(roomData['currentRound']?.toString() ?? '1') ?? 1;

        final int roundsTotal = (roomData['roundsTotal'] is int)
            ? roomData['roundsTotal'] as int
            : int.tryParse(roomData['roundsTotal']?.toString() ?? '3') ?? 3;

        transaction.update(roomRef, {
          'status': 'playing',
          'cardSelections': cardSelections,
          'selectedCardsCount': 6,
          'currentTurnPlayerId': rajaPlayerId,
          'currentRajaId': rajaPlayerId,
          'currentRole': GameRole.raja.displayName,
          'currentTargetRole': GameRole.rani.displayName,
          'completedRoles': [],
          'lastActionMessage':
              'All 6 cards selected! Round $currentRound / $roundsTotal started! Raja must find Rani.',
          'lastActionTimestamp': timestamp,
          'lastAction': {
            'type': 'game_start',
            'message':
                'All 6 cards selected! Round $currentRound / $roundsTotal started! Raja must find Rani.',
            'timestamp': timestamp,
          },
        });
      } else {
        transaction.update(roomRef, {
          'cardSelections': cardSelections,
          'selectedCardsCount': newSelectedCardsCount,
          'lastActionMessage': '$playerName selected Card $cardIndex ($newSelectedCardsCount / 6 selected)',
          'lastActionTimestamp': timestamp,
        });
      }
    });
  }

  Future<void> startNextRound({required String roomId}) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Player is not authenticated.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);
    final ids = await _playerIds(roomRef);

    await _firestore.runTransaction((transaction) async {
      final roomSnapshot = await transaction.get(roomRef);
      if (!roomSnapshot.exists) {
        throw Exception('Room does not exist.');
      }

      final roomData = roomSnapshot.data() as Map<String, dynamic>;
      final String status = roomData['status']?.toString() ?? '';

      if (status != 'round_result') {
        // Prevent duplicate invocation if already started
        return;
      }

      if (roomData['hostId'] != user.uid) {
        throw Exception('Only the host can start the next round.');
      }

      if (ids.length != 6) {
        throw Exception('The game requires exactly 6 players.');
      }

      final int currentRound = (roomData['currentRound'] is int)
          ? roomData['currentRound'] as int
          : (roomData['round'] is int)
              ? roomData['round'] as int
              : int.tryParse(roomData['currentRound']?.toString() ?? roomData['round']?.toString() ?? '1') ?? 1;

      final int roundsTotal = (roomData['roundsTotal'] is int)
          ? roomData['roundsTotal'] as int
          : int.tryParse(roomData['roundsTotal']?.toString() ?? '3') ?? 3;

      final int nextRound = currentRound + 1;

      if (nextRound > roundsTotal) {
        throw Exception('All rounds have already been completed.');
      }

      // Generate fresh random secret roles for Cards 1..6
      final roles = RoleService.generateRandomRoles();
      final Map<String, dynamic> secretCards = {};

      for (int i = 0; i < 6; i++) {
        final cardNum = i + 1;
        secretCards['$cardNum'] = {
          'role': roles[i].displayName,
          'rolePoints': roles[i].points,
        };
      }

      for (final id in ids) {
        final playerRef = roomRef.collection('players').doc(id);

        transaction.update(playerRef, {
          'role': '',
          'rolePoints': 0,
          'roundScore': 0, // Reset round score for new round
          'selectedCardIndex': null,
          // 'score' remains unchanged (accumulated score preserved!)
        });
      }

      final timestamp = FieldValue.serverTimestamp();

      transaction.update(roomRef, {
        'status': 'roleSelection',
        'currentTurnPlayerId': '',
        'currentRajaId': '',
        'currentRole': '',
        'currentTargetRole': '',
        'completedRoles': [],
        'round': nextRound,
        'currentRound': nextRound,
        'secretCards': secretCards,
        'cardSelections': {},
        'selectedCardsCount': 0,
        'lastActionMessage': 'Round $nextRound / $roundsTotal: Select your secret card!',
        'lastActionTimestamp': timestamp,
        'lastAction': {
          'type': 'round_start',
          'round': nextRound,
          'message': 'Round $nextRound / $roundsTotal: Select your secret card!',
          'timestamp': timestamp,
        },
      });
    });
  }

  Future<Map<String, dynamic>> makeGuess({
    required String roomId,
    required String guessingPlayerId,
    required String targetPlayerId,
  }) async {
    if (guessingPlayerId == targetPlayerId) {
      throw Exception('A player cannot guess themselves.');
    }

    final roomRef = _firestore.collection('rooms').doc(roomId);
    final guessingPlayerRef =
        roomRef.collection('players').doc(guessingPlayerId);
    final targetPlayerRef =
        roomRef.collection('players').doc(targetPlayerId);
    final ids = await _playerIds(roomRef);

    return await _firestore
        .runTransaction<Map<String, dynamic>>((transaction) async {
      final roomSnapshot = await transaction.get(roomRef);
      if (!roomSnapshot.exists) {
        throw Exception('Room does not exist.');
      }

      final roomData = roomSnapshot.data() as Map<String, dynamic>;
      if (roomData['status'] != 'playing') {
        throw Exception('Game is not currently playing.');
      }

      final String currentTurnPlayerId =
          roomData['currentTurnPlayerId']?.toString() ??
          roomData['currentRajaId']?.toString() ??
          '';

      if (currentTurnPlayerId != guessingPlayerId) {
        throw Exception('It is not this player\'s turn to guess.');
      }

      final playerSnapshots = await Future.wait(
        ids.map((id) => transaction.get(roomRef.collection('players').doc(id))),
      );

      DocumentSnapshot<Map<String, dynamic>>? guessingPlayerSnapshot;
      DocumentSnapshot<Map<String, dynamic>>? targetPlayerSnapshot;
      for (final snap in playerSnapshots) {
        if (snap.id == guessingPlayerId) {
          guessingPlayerSnapshot = snap;
        }
        if (snap.id == targetPlayerId) {
          targetPlayerSnapshot = snap;
        }
      }

      if (guessingPlayerSnapshot == null ||
          targetPlayerSnapshot == null ||
          !guessingPlayerSnapshot.exists ||
          !targetPlayerSnapshot.exists) {
        throw Exception('Player records not found in room.');
      }

      final guessingData =
          guessingPlayerSnapshot.data() as Map<String, dynamic>;
      final targetData = targetPlayerSnapshot.data() as Map<String, dynamic>;

      final List<String> completedRoles = List<String>.from(
        (roomData['completedRoles'] as List<dynamic>?)?.map((e) => e.toString()) ?? [],
      );

      final String targetActualRole = targetData['role']?.toString() ?? '';

      // Validate that target player's role has not already completed their turn
      if (completedRoles
          .map((r) => r.toLowerCase())
          .contains(targetActualRole.toLowerCase())) {
        throw Exception(
          'This player ($targetActualRole) has already completed their turn and cannot be guessed.',
        );
      }

      final String guessingPlayerName =
          guessingData['name']?.toString() ?? 'Player';
      final String targetPlayerName =
          targetData['name']?.toString() ?? 'Player';

      final String currentRoleStr =
          roomData['currentRole']?.toString() ??
          guessingData['role']?.toString() ??
          'Raja';
      final String currentTargetRoleStr =
          roomData['currentTargetRole']?.toString() ?? 'Rani';

      final bool isCorrect =
          targetActualRole.toLowerCase() == currentTargetRoleStr.toLowerCase();

      final timestamp = FieldValue.serverTimestamp();

      if (isCorrect) {
        final int earnedPoints = _getPointsForRoleName(currentRoleStr);

        final int oldRoundScore = (guessingData['roundScore'] is int)
            ? guessingData['roundScore'] as int
            : int.tryParse(guessingData['roundScore']?.toString() ?? '0') ?? 0;
        final int newRoundScore = oldRoundScore + earnedPoints;

        final int oldOverallScore = (guessingData['score'] is int)
            ? guessingData['score'] as int
            : int.tryParse(guessingData['score']?.toString() ?? '0') ?? 0;
        final int newOverallScore = oldOverallScore + earnedPoints;

        // Update guessing player roundScore and overall score
        transaction.update(guessingPlayerRef, {
          'roundScore': newRoundScore,
          'score': newOverallScore,
        });

        // Add currentRoleStr to completedRoles as this guessing role successfully completed its guess
        final updatedCompletedRoles = List<String>.from(completedRoles);
        if (!updatedCompletedRoles
            .map((r) => r.toLowerCase())
            .contains(currentRoleStr.toLowerCase())) {
          updatedCompletedRoles.add(currentRoleStr);
        }

        final String? nextTargetRole = _getNextTargetRole(currentTargetRoleStr);
        final String nextRole = currentTargetRoleStr;

        final int currentRound = (roomData['currentRound'] is int)
            ? roomData['currentRound'] as int
            : (roomData['round'] is int)
                ? roomData['round'] as int
                : int.tryParse(roomData['currentRound']?.toString() ?? roomData['round']?.toString() ?? '1') ?? 1;

        final int roundsTotal = (roomData['roundsTotal'] is int)
            ? roomData['roundsTotal'] as int
            : int.tryParse(roomData['roundsTotal']?.toString() ?? '3') ?? 3;

        if (nextTargetRole == null) {
          // Police found Thirudan - Round Finished!
          if (!updatedCompletedRoles
              .map((r) => r.toLowerCase())
              .contains(currentTargetRoleStr.toLowerCase())) {
            updatedCompletedRoles.add(currentTargetRoleStr);
          }

          // Build the round snapshot for history saving from transactional player snapshots
          final List<Map<String, dynamic>> roundPlayersSnapshot = [];

          for (final pDoc in playerSnapshots) {
            final pData = pDoc.data() ?? {};
            final pId = pDoc.id;
            final pName = pData['name']?.toString() ?? 'Player';
            final pRole = pData['role']?.toString() ?? '';

            final int pRoundScore = (pId == guessingPlayerId)
                ? newRoundScore
                : ((pData['roundScore'] is int)
                    ? pData['roundScore'] as int
                    : int.tryParse(pData['roundScore']?.toString() ?? '0') ?? 0);

            final int pOverallScore = (pId == guessingPlayerId)
                ? newOverallScore
                : ((pData['score'] is int)
                    ? pData['score'] as int
                    : int.tryParse(pData['score']?.toString() ?? '0') ?? 0);

            roundPlayersSnapshot.add({
              'playerId': pId,
              'name': pName,
              'role': pRole,
              'roundScore': pRoundScore,
              'overallScore': pOverallScore,
            });
          }

          // Save round result doc in Firestore under rooms/{roomId}/rounds/round_{currentRound}
          final roundDocRef = roomRef.collection('rounds').doc('round_$currentRound');
          transaction.set(roundDocRef, {
            'roundNumber': currentRound,
            'completedAt': timestamp,
            'players': roundPlayersSnapshot,
            'status': 'completed',
          });

          final Map<String, dynamic> existingRoundHistory =
              (roomData['roundHistory'] is Map<String, dynamic>)
                  ? Map<String, dynamic>.from(roomData['roundHistory'] as Map)
                  : {};

          existingRoundHistory['round_$currentRound'] = {
            'roundNumber': currentRound,
            'completedAt': timestamp,
            'players': roundPlayersSnapshot,
            'status': 'completed',
          };

          final bool isFinalRound = currentRound >= roundsTotal;

          final lastAction = {
            'type': 'guess_result',
            'result': 'correct',
            'guessingPlayerId': guessingPlayerId,
            'guessingPlayerName': guessingPlayerName,
            'selectedPlayerId': targetPlayerId,
            'selectedPlayerName': targetPlayerName,
            'guessingRole': currentRoleStr,
            'targetRole': currentTargetRoleStr,
            'message': isFinalRound
                ? '$guessingPlayerName ($currentRoleStr) correctly guessed $targetPlayerName as $currentTargetRoleStr! Game Completed!'
                : '$guessingPlayerName ($currentRoleStr) correctly guessed $targetPlayerName as $currentTargetRoleStr! Round $currentRound / $roundsTotal Completed!',
            'timestamp': timestamp,
          };

          final Map<String, dynamic> roomUpdates = {
            'status': isFinalRound ? 'completed' : 'round_result',
            'completedRoles': updatedCompletedRoles,
            'lastAction': lastAction,
            'lastActionMessage': isFinalRound
                ? '$guessingPlayerName ($currentRoleStr) guessed $targetPlayerName ($currentTargetRoleStr) — CORRECT! Game Completed!'
                : '$guessingPlayerName ($currentRoleStr) guessed $targetPlayerName ($currentTargetRoleStr) — CORRECT! Round $currentRound Completed!',
            'roundHistory': existingRoundHistory,
            'lastActionTimestamp': timestamp,
          };

          if (isFinalRound) {
            roomUpdates['gameCompletedAt'] = timestamp;
            final scoreEntries = <PlayerScore>[];
            for (int i = 0; i < roundPlayersSnapshot.length; i++) {
              final p = roundPlayersSnapshot[i];
              scoreEntries.add(
                PlayerScore(
                  playerId: p['playerId'].toString(),
                  totalScore: (p['overallScore'] as num?)?.toInt() ?? 0,
                  joinedAtOrder: i,
                ),
              );
            }
            final settlementResult = computeSettlement(scoreEntries);
            roomUpdates['settlement'] = <String, dynamic>{
              'computedAt': timestamp,
              'ranks': settlementResult.ranks.map((r) => r.toMap()).toList(),
              'payouts': settlementResult.payouts,
            };
          }

          transaction.update(roomRef, roomUpdates);

          return {
            'isCorrect': true,
            'isGameCompleted': isFinalRound,
            'isRoundCompleted': true,
            'currentRound': currentRound,
            'roundsTotal': roundsTotal,
            'message': isFinalRound
                ? '$guessingPlayerName correctly guessed $targetPlayerName! Game Completed!'
                : '$guessingPlayerName correctly guessed $targetPlayerName! Round $currentRound / $roundsTotal Completed!',
          };
        } else {
          // Intermediate correct guess in current round
          final lastAction = {
            'type': 'guess_result',
            'result': 'correct',
            'guessingPlayerId': guessingPlayerId,
            'guessingPlayerName': guessingPlayerName,
            'selectedPlayerId': targetPlayerId,
            'selectedPlayerName': targetPlayerName,
            'guessingRole': currentRoleStr,
            'targetRole': currentTargetRoleStr,
            'message':
                '$guessingPlayerName ($currentRoleStr) correctly guessed $targetPlayerName as $currentTargetRoleStr! +$earnedPoints pts.',
            'timestamp': timestamp,
          };

          final Map<String, dynamic> roomUpdates = {
            'currentTurnPlayerId': targetPlayerId,
            'currentRole': nextRole,
            'currentTargetRole': nextTargetRole,
            'completedRoles': updatedCompletedRoles,
            'lastAction': lastAction,
            'lastActionMessage':
                '$guessingPlayerName ($currentRoleStr) guessed $targetPlayerName ($currentTargetRoleStr) — CORRECT! Next: $nextRole finds $nextTargetRole.',
            'lastActionTimestamp': timestamp,
          };

          if (nextRole.toLowerCase() == 'raja') {
            roomUpdates['currentRajaId'] = targetPlayerId;
          }

          transaction.update(roomRef, roomUpdates);

          return {
            'isCorrect': true,
            'isGameCompleted': false,
            'isRoundCompleted': false,
            'message':
                '$guessingPlayerName correctly guessed $targetPlayerName!',
          };
        }
      } else {
        // Wrong Guess: Exchange roles and rolePoints
        final guessingRole = guessingData['role'];
        final guessingRolePoints = guessingData['rolePoints'];
        final targetRole = targetData['role'];
        final targetRolePoints = targetData['rolePoints'];

        transaction.update(guessingPlayerRef, {
          'role': targetRole,
          'rolePoints': targetRolePoints,
        });

        transaction.update(targetPlayerRef, {
          'role': guessingRole,
          'rolePoints': guessingRolePoints,
        });

        final String newCurrentTurnPlayerId = targetPlayerId;

        final lastAction = {
          'type': 'guess_result',
          'result': 'wrong',
          'guessingPlayerId': guessingPlayerId,
          'guessingPlayerName': guessingPlayerName,
          'selectedPlayerId': targetPlayerId,
          'selectedPlayerName': targetPlayerName,
          'guessingRole': currentRoleStr,
          'targetRole': currentTargetRoleStr,
          'message':
              '$guessingPlayerName ($currentRoleStr) guessed $targetPlayerName — WRONG! Roles exchanged. $targetPlayerName is now $currentRoleStr.',
          'timestamp': timestamp,
        };

        final Map<String, dynamic> roomUpdates = {
          'currentTurnPlayerId': newCurrentTurnPlayerId,
          'lastAction': lastAction,
          'lastActionMessage':
              '$guessingPlayerName ($currentRoleStr) guessed $targetPlayerName — WRONG! Roles exchanged.',
          'lastActionTimestamp': timestamp,
        };

        if (currentRoleStr.toLowerCase() == 'raja') {
          roomUpdates['currentRajaId'] = newCurrentTurnPlayerId;
        }

        transaction.update(roomRef, roomUpdates);

        return {
          'isCorrect': false,
          'isGameCompleted': false,
          'isRoundCompleted': false,
          'message':
              '$guessingPlayerName guessed $targetPlayerName — WRONG! Roles exchanged.',
        };
      }
    });
  }

  @visibleForTesting
  String? nextTargetRole(String currentTargetRole) =>
      _getNextTargetRole(currentTargetRole);

  String? _getNextTargetRole(String currentTargetRole) {
    switch (currentTargetRole.toLowerCase()) {
      case 'rani':
        return 'Manthiri';
      case 'manthiri':
        return 'Sippai';
      case 'sippai':
        return 'Police';
      case 'police':
        return 'Thirudan';
      case 'thirudan':
        return null;
      default:
        return null;
    }
  }

  int _getPointsForRoleName(String roleName) {
    final target = roleName.toLowerCase();
    for (final role in GameRole.values) {
      if (role.displayName.toLowerCase() == target) {
        return role.points;
      }
    }
    return 0;
  }

  Future<bool> checkRaniGuess({
    required String roomId,
    required String selectedPlayerId,
  }) async {
    final selectedPlayerRef = _firestore
        .collection('rooms')
        .doc(roomId)
        .collection('players')
        .doc(selectedPlayerId);

    final selectedPlayer = await selectedPlayerRef.get();

    if (!selectedPlayer.exists) {
      throw Exception('Selected player does not exist.');
    }

    final data = selectedPlayer.data();

    if (data == null) {
      throw Exception('Player data not found.');
    }

    final role = data['role'] ?? '';

    return role.toString().toLowerCase() == 'rani';
  }

  Future<void> exchangeRolesAfterWrongGuess({
    required String roomId,
    required String rajaPlayerId,
    required String guessedPlayerId,
  }) async {
    await makeGuess(
      roomId: roomId,
      guessingPlayerId: rajaPlayerId,
      targetPlayerId: guessedPlayerId,
    );
  }
}
