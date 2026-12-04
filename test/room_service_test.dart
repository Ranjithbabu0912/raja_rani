import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:raja_rani/models/game_role.dart';
import 'package:raja_rani/services/role_service.dart';
import 'package:raja_rani/services/room_service.dart';

Future<void> _seedPlayingRoom({
  required FakeFirebaseFirestore firestore,
  required String roomId,
  required int currentRound,
  required int roundsTotal,
  required String currentTurnPlayerId,
  required String currentRole,
  required String currentTargetRole,
  required List<String> completedRoles,
}) async {
  final roomRef = firestore.collection('rooms').doc(roomId);
  await roomRef.set({
    'hostId': 'p1',
    'status': 'playing',
    'currentTurnPlayerId': currentTurnPlayerId,
    'currentRajaId': 'p1',
    'currentRole': currentRole,
    'currentTargetRole': currentTargetRole,
    'completedRoles': completedRoles,
    'round': currentRound,
    'currentRound': currentRound,
    'roundsTotal': roundsTotal,
  });

  final roles = [
    {'id': 'p1', 'name': 'Player 1', 'role': 'Raja', 'points': 5000},
    {'id': 'p2', 'name': 'Player 2', 'role': 'Rani', 'points': 3000},
    {'id': 'p3', 'name': 'Player 3', 'role': 'Manthiri', 'points': 2000},
    {'id': 'p4', 'name': 'Player 4', 'role': 'Sippai', 'points': 1000},
    {'id': 'p5', 'name': 'Player 5', 'role': 'Police', 'points': 500},
    {'id': 'p6', 'name': 'Player 6', 'role': 'Thirudan', 'points': 0},
  ];

  final baseTime = DateTime(2026, 1, 1, 12, 0);
  for (int i = 0; i < roles.length; i++) {
    final p = roles[i];
    await roomRef.collection('players').doc(p['id'] as String).set({
      'name': p['name'],
      'role': p['role'],
      'rolePoints': p['points'],
      'roundScore': 0,
      'score': 0,
      'isReady': true,
      'joinedAt': Timestamp.fromDate(baseTime.add(Duration(seconds: i))),
      'isConnected': true,
    });
  }
}

void main() {
  group('GameRole points and RoleService', () {
    test('GameRole points match 5000/3000/2000/1000/500/0', () {
      expect(GameRole.raja.points, 5000);
      expect(GameRole.rani.points, 3000);
      expect(GameRole.manthiri.points, 2000);
      expect(GameRole.sippai.points, 1000);
      expect(GameRole.police.points, 500);
      expect(GameRole.thirudan.points, 0);
    });

    test('RoleService.generateRandomRoles returns 6 distinct roles', () {
      final roles = RoleService.generateRandomRoles();
      expect(roles.length, 6);
      expect(roles.toSet(), GameRole.values.toSet());
    });

    test('nextTargetRole follows Raja->Rani->Manthiri->Sippai->Police->Thirudan', () {
      final service = RoomService(
        firestore: FakeFirebaseFirestore(),
        auth: MockFirebaseAuth(),
      );
      expect(service.nextTargetRole('Rani'), 'Manthiri');
      expect(service.nextTargetRole('Manthiri'), 'Sippai');
      expect(service.nextTargetRole('Sippai'), 'Police');
      expect(service.nextTargetRole('Police'), 'Thirudan');
      expect(service.nextTargetRole('Thirudan'), isNull);
    });
  });

  group('RoomService.makeGuess', () {
    test('correct guess awards role points, marks completedRoles, and advances turn', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p1', isAnonymous: true),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _seedPlayingRoom(
        firestore: firestore,
        roomId: 'ROOM01',
        currentRound: 1,
        roundsTotal: 2,
        currentTurnPlayerId: 'p1',
        currentRole: 'Raja',
        currentTargetRole: 'Rani',
        completedRoles: [],
      );

      final result = await service.makeGuess(
        roomId: 'ROOM01',
        guessingPlayerId: 'p1',
        targetPlayerId: 'p2',
      );

      expect(result['isCorrect'], isTrue);
      expect(result['isRoundCompleted'], isFalse);

      final p1Doc = await firestore
          .collection('rooms')
          .doc('ROOM01')
          .collection('players')
          .doc('p1')
          .get();
      expect(p1Doc.data()?['roundScore'], 5000);
      expect(p1Doc.data()?['score'], 5000);

      final roomDoc = await firestore.collection('rooms').doc('ROOM01').get();
      expect(roomDoc.data()?['completedRoles'], ['Raja']);
      expect(roomDoc.data()?['currentTurnPlayerId'], 'p2');
      expect(roomDoc.data()?['currentRole'], 'Rani');
      expect(roomDoc.data()?['currentTargetRole'], 'Manthiri');
    });

    test('wrong guess swaps roles and rolePoints and passes turn to target', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p1', isAnonymous: true),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _seedPlayingRoom(
        firestore: firestore,
        roomId: 'ROOM02',
        currentRound: 1,
        roundsTotal: 2,
        currentTurnPlayerId: 'p1',
        currentRole: 'Raja',
        currentTargetRole: 'Rani',
        completedRoles: [],
      );

      final result = await service.makeGuess(
        roomId: 'ROOM02',
        guessingPlayerId: 'p1',
        targetPlayerId: 'p3',
      );

      expect(result['isCorrect'], isFalse);

      final p1Doc = await firestore
          .collection('rooms')
          .doc('ROOM02')
          .collection('players')
          .doc('p1')
          .get();
      final p3Doc = await firestore
          .collection('rooms')
          .doc('ROOM02')
          .collection('players')
          .doc('p3')
          .get();

      expect(p1Doc.data()?['role'], 'Manthiri');
      expect(p1Doc.data()?['rolePoints'], 2000);
      expect(p3Doc.data()?['role'], 'Raja');
      expect(p3Doc.data()?['rolePoints'], 5000);

      final roomDoc = await firestore.collection('rooms').doc('ROOM02').get();
      expect(roomDoc.data()?['currentTurnPlayerId'], 'p3');
      expect(roomDoc.data()?['currentRajaId'], 'p3');
      expect(roomDoc.data()?['currentRole'], 'Raja');
      expect(roomDoc.data()?['currentTargetRole'], 'Rani');
    });

    test('Police finding Thirudan sets round_result on non-final round and saves round_1', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p5', isAnonymous: true),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _seedPlayingRoom(
        firestore: firestore,
        roomId: 'ROOM03',
        currentRound: 1,
        roundsTotal: 2,
        currentTurnPlayerId: 'p5',
        currentRole: 'Police',
        currentTargetRole: 'Thirudan',
        completedRoles: ['Raja', 'Rani', 'Manthiri', 'Sippai'],
      );

      final result = await service.makeGuess(
        roomId: 'ROOM03',
        guessingPlayerId: 'p5',
        targetPlayerId: 'p6',
      );

      expect(result['isCorrect'], isTrue);
      expect(result['isRoundCompleted'], isTrue);
      expect(result['isGameCompleted'], isFalse);

      final roomDoc = await firestore.collection('rooms').doc('ROOM03').get();
      expect(roomDoc.data()?['status'], 'round_result');

      final roundDoc = await firestore
          .collection('rooms')
          .doc('ROOM03')
          .collection('rounds')
          .doc('round_1')
          .get();
      expect(roundDoc.exists, isTrue);
      expect(roundDoc.data()?['roundNumber'], 1);
      expect((roundDoc.data()?['players'] as List).length, 6);
    });

    test('Police finding Thirudan sets completed on final round and saves round_2', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p5', isAnonymous: true),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _seedPlayingRoom(
        firestore: firestore,
        roomId: 'ROOM04',
        currentRound: 2,
        roundsTotal: 2,
        currentTurnPlayerId: 'p5',
        currentRole: 'Police',
        currentTargetRole: 'Thirudan',
        completedRoles: ['Raja', 'Rani', 'Manthiri', 'Sippai'],
      );

      final result = await service.makeGuess(
        roomId: 'ROOM04',
        guessingPlayerId: 'p5',
        targetPlayerId: 'p6',
      );

      expect(result['isCorrect'], isTrue);
      expect(result['isRoundCompleted'], isTrue);
      expect(result['isGameCompleted'], isTrue);

      final roomDoc = await firestore.collection('rooms').doc('ROOM04').get();
      expect(roomDoc.data()?['status'], 'completed');

      final roundDoc = await firestore
          .collection('rooms')
          .doc('ROOM04')
          .collection('rounds')
          .doc('round_2')
          .get();
      expect(roundDoc.exists, isTrue);
      expect(roundDoc.data()?['roundNumber'], 2);
    });
  });
}
