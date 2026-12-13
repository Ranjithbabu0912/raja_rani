import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:raja_rani/components/card_selection_widget.dart';
import 'package:raja_rani/screens/game_screen.dart';
import 'package:raja_rani/screens/join_game_screen.dart';
import 'package:raja_rani/screens/lobby_screen.dart';
import 'package:raja_rani/screens/login_screen.dart';
import 'package:raja_rani/screens/room_lobby_screen.dart';
import 'package:raja_rani/screens/splash_screen.dart';
import 'package:raja_rani/services/room_service.dart';
import 'package:raja_rani/widgets/handdrawn_components.dart';

const List<Size> _testViewports = [
  Size(640, 300),
  Size(844, 390),
  Size(932, 430),
  Size(1440, 900),
];

Future<void> _pumpAtSize(
  WidgetTester tester,
  Size size,
  Widget child,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pump();
}

Future<FakeFirebaseFirestore> _seedRoom({
  required String roomId,
  required String status,
  int currentRound = 1,
  int roundsTotal = 3,
  String currentTurnPlayerId = 'p1',
  String currentRole = 'Raja',
  String currentTargetRole = 'Rani',
  List<String> completedRoles = const [],
  Map<String, dynamic> cardSelections = const {},
  Map<String, dynamic> roundHistory = const {},
  bool readyAll = true,
}) async {
  final firestore = FakeFirebaseFirestore();
  await firestore.collection('rooms').doc(roomId).set({
    'hostId': 'p1',
    'status': status,
    'currentTurnPlayerId': currentTurnPlayerId,
    'currentRajaId': 'p1',
    'currentRole': currentRole,
    'currentTargetRole': currentTargetRole,
    'completedRoles': completedRoles,
    'round': currentRound,
    'currentRound': currentRound,
    'roundsTotal': roundsTotal,
    'cardSelections': cardSelections,
    'roundHistory': roundHistory,
  });

  const names = ['Arjun', 'Priya', 'Karthik', 'Meera', 'Vikram', 'Divya'];
  const roles = ['Raja', 'Rani', 'Manthiri', 'Sippai', 'Police', 'Thirudan'];

  for (int i = 0; i < 6; i++) {
    await firestore
        .collection('rooms')
        .doc(roomId)
        .collection('players')
        .doc('p${i + 1}')
        .set({
          'name': names[i],
          'role': status == 'roleSelection' ? '' : roles[i],
          'isReady': readyAll,
          'paid': readyAll,
          'paymentSeq': readyAll ? 1 : 0,
          'score': (6 - i) * 5000,
          'roundScore': (6 - i) * 1000,
          'joinedAt': Timestamp.fromDate(
            DateTime(2026, 1, 1, 10, i),
          ),
        });
  }
  return firestore;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Table seat ordering', () {
    test('places current player at bottom and remaining 5 clockwise from lowerLeft', () {
      final players = ['p1', 'p2', 'p3', 'p4', 'p5', 'p6'];
      final seats = assignPlayersToTableSeats<String>(
        players: players,
        getId: (id) => id,
        currentPlayerId: 'p3',
      );
      expect(seats[TableSeatSlot.bottom], 'p3');
      expect(seats[TableSeatSlot.lowerLeft], 'p1');
      expect(seats[TableSeatSlot.upperLeft], 'p2');
      expect(seats[TableSeatSlot.top], 'p4');
      expect(seats[TableSeatSlot.upperRight], 'p5');
      expect(seats[TableSeatSlot.lowerRight], 'p6');
    });

    test('all 6 table seats have zero overlap with table or each other', () {
      const tableRect = Rect.fromLTWH(242, 124, 360, 186);
      final seatRects = [
        for (final slot in kClockwiseTableSeats) slot.rect,
      ];
      for (int i = 0; i < seatRects.length; i++) {
        expect(
          seatRects[i].overlaps(tableRect),
          isFalse,
          reason: 'Seat $i (${seatRects[i]}) overlaps table $tableRect',
        );
        for (int j = i + 1; j < seatRects.length; j++) {
          expect(
            seatRects[i].overlaps(seatRects[j]),
            isFalse,
            reason: 'Seat $i overlaps seat $j',
          );
        }
      }
    });
  });

  group('All 10 landscape screens across 4 viewport sizes', () {
    for (final size in _testViewports) {
      testWidgets('Screen 1 Start renders cleanly at $size', (tester) async {
        await _pumpAtSize(
          tester,
          size,
          SplashScreen(hasActiveSessionOverride: () => false),
        );
        expect(find.text('RAJA RANI'), findsOneWidget);
        expect(find.text('Six chits. One secret court.'), findsOneWidget);
        expect(find.text('Start'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 2 Login renders cleanly at $size', (tester) async {
        await _pumpAtSize(
          tester,
          size,
          LoginScreen(onGuestSignIn: () async {}),
        );
        expect(find.text('login'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.text('Play as guest'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 3 Home Hub renders cleanly at $size', (tester) async {
        final firestore = FakeFirebaseFirestore();
        final auth = MockFirebaseAuth(signedIn: true);
        final service = RoomService(firestore: firestore, auth: auth);
        await _pumpAtSize(tester, size, LobbyScreen(roomService: service));
        expect(find.textContaining('Create new'), findsOneWidget);
        expect(find.text('(HOST)'), findsOneWidget);
        expect(find.text('Join game'), findsOneWidget);
        expect(find.text('Custom game'), findsOneWidget);
        expect(find.text('★ 10000'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 4 Join Game filters room code cleanly at $size', (
        tester,
      ) async {
        final firestore = FakeFirebaseFirestore();
        final auth = MockFirebaseAuth(signedIn: true);
        final service = RoomService(firestore: firestore, auth: auth);
        await _pumpAtSize(tester, size, JoinGameScreen(roomService: service));

        await tester.enterText(find.byType(TextField), 'ab01i2cd34');
        await tester.pump();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller?.text, 'AB2CD3');
        expect(find.text('Join game'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 5 Room Lobby renders 6 seats cleanly at $size', (
        tester,
      ) async {
        final firestore = await _seedRoom(
          roomId: 'ROOM55',
          status: 'waiting',
        );
        final auth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
        );
        final service = RoomService(firestore: firestore, auth: auth);

        await _pumpAtSize(
          tester,
          size,
          RoomLobbyScreen(
            roomId: 'ROOM55',
            roomService: service,
            currentUserIdOverride: 'p1',
            roomStream: firestore.collection('rooms').doc('ROOM55').snapshots(),
            playersStream: firestore
                .collection('rooms')
                .doc('ROOM55')
                .collection('players')
                .orderBy('joinedAt', descending: false)
                .snapshots(),
          ),
        );
        await tester.pump();

        expect(find.text('ROOM CODE'), findsOneWidget);
        expect(find.text('ROOM55'), findsOneWidget);
        expect(find.text('rounds: 3'), findsOneWidget);
        expect(find.text('6/6 paid & ready!'), findsOneWidget);
        expect(find.text('START'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 6 Pick a Chit renders cleanly at $size', (
        tester,
      ) async {
        final firestore = await _seedRoom(
          roomId: 'CHIT66',
          status: 'roleSelection',
          cardSelections: {
            '1': {'playerId': 'p2', 'playerName': 'Priya'},
          },
        );
        final auth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
        );
        final service = RoomService(firestore: firestore, auth: auth);
        final roomSnap = await firestore.collection('rooms').doc('CHIT66').get();
        final playersSnap = await firestore
            .collection('rooms')
            .doc('CHIT66')
            .collection('players')
            .orderBy('joinedAt', descending: false)
            .get();

        await _pumpAtSize(
          tester,
          size,
          CardSelectionWidget(
            roomId: 'CHIT66',
            roomData: roomSnap.data()!,
            playerDocs: playersSnap.docs,
            currentUserId: 'p1',
            roomService: service,
          ),
        );

        expect(find.text('pick a paper chit'), findsOneWidget);
        expect(find.text('(tap or choose a folded chit below!)'), findsOneWidget);
        expect(find.text('picked'), findsOneWidget);
        expect(find.text('player ready'), findsNWidgets(5));
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 7 Secret Role Modal renders cleanly at $size', (
        tester,
      ) async {
        await _pumpAtSize(
          tester,
          size,
          const SecretRoleRevealDialog(
            playerName: 'Arjun',
            role: 'RAJA',
            points: 5000,
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('KEEP IT SECRET!'), findsOneWidget);
        expect(find.text('RAJA · 5000 PTS'), findsOneWidget);
        expect(find.text('GOT IT! KEEP SECRET'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 8 Active Turn (My Turn) renders cleanly at $size', (
        tester,
      ) async {
        final firestore = await _seedRoom(
          roomId: 'TURN88',
          status: 'playing',
          currentTurnPlayerId: 'p1',
          currentRole: 'Raja',
          currentTargetRole: 'Rani',
        );
        final auth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
        );
        final service = RoomService(firestore: firestore, auth: auth);

        await _pumpAtSize(
          tester,
          size,
          GameScreen(
            roomId: 'TURN88',
            roomService: service,
            currentUserIdOverride: 'p1',
            roomStream: firestore.collection('rooms').doc('TURN88').snapshots(),
            playersStream: firestore
                .collection('rooms')
                .doc('TURN88')
                .collection('players')
                .orderBy('joinedAt', descending: false)
                .snapshots(),
          ),
        );
        await tester.pump();

        expect(find.text("IT'S YOUR TURN!"), findsOneWidget);
        expect(find.text('GUESS'), findsNWidgets(5));
        expect(find.text('YOUR SECRET CHIT – TAP TO UNFOLD'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 9 Waiting Turn renders cleanly at $size', (
        tester,
      ) async {
        final firestore = await _seedRoom(
          roomId: 'WAIT99',
          status: 'playing',
          currentTurnPlayerId: 'p2',
          currentRole: 'Rani',
          currentTargetRole: 'Manthiri',
          completedRoles: ['Raja'],
        );
        final auth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
        );
        final service = RoomService(firestore: firestore, auth: auth);

        await _pumpAtSize(
          tester,
          size,
          GameScreen(
            roomId: 'WAIT99',
            roomService: service,
            currentUserIdOverride: 'p1',
            roomStream: firestore.collection('rooms').doc('WAIT99').snapshots(),
            playersStream: firestore
                .collection('rooms')
                .doc('WAIT99')
                .collection('players')
                .orderBy('joinedAt', descending: false)
                .snapshots(),
          ),
        );
        await tester.pump();

        expect(find.text("Priya's turn to find Manthiri!"), findsOneWidget);
        expect(find.text("WAIT FOR OTHER PLAYERS' GUESS..."), findsOneWidget);
        expect(find.text('TURN'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Screen 10 Score Board renders 10 rounds cleanly at $size', (
        tester,
      ) async {
        final roundHistory = <String, dynamic>{};
        for (int r = 1; r <= 10; r++) {
          roundHistory['round_$r'] = {
            'roundNumber': r,
            'players': [
              for (int i = 0; i < 6; i++)
                {'playerId': 'p${i + 1}', 'roundScore': (6 - i) * 500},
            ],
          };
        }
        final firestore = await _seedRoom(
          roomId: 'FIN100',
          status: 'completed',
          currentRound: 10,
          roundsTotal: 10,
          roundHistory: roundHistory,
        );
        final auth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
        );
        final service = RoomService(firestore: firestore, auth: auth);

        await _pumpAtSize(
          tester,
          size,
          GameScreen(
            roomId: 'FIN100',
            roomService: service,
            currentUserIdOverride: 'p1',
            roomStream: firestore.collection('rooms').doc('FIN100').snapshots(),
            playersStream: firestore
                .collection('rooms')
                .doc('FIN100')
                .collection('players')
                .orderBy('joinedAt', descending: false)
                .snapshots(),
          ),
        );
        await tester.pump();

        expect(find.text('★ GOOD GAME!'), findsOneWidget);
        expect(find.textContaining('Final score card'), findsOneWidget);
        expect(find.text('PLAY AGAIN'), findsOneWidget);
        expect(find.text('BACK TO LOBBY'), findsOneWidget);
        expect(find.text('★ #1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Screen 10b, dialogs, and navigation flows', () {
    testWidgets('Screen 10b Round Result shows START ROUND N+1 for host', (
      tester,
    ) async {
      final firestore = await _seedRoom(
        roomId: 'RND10B',
        status: 'round_result',
        currentRound: 1,
        roundsTotal: 3,
      );
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _pumpAtSize(
        tester,
        const Size(844, 390),
        GameScreen(
          roomId: 'RND10B',
          roomService: service,
          currentUserIdOverride: 'p1',
          roomStream: firestore.collection('rooms').doc('RND10B').snapshots(),
          playersStream: firestore
              .collection('rooms')
              .doc('RND10B')
              .collection('players')
              .orderBy('joinedAt', descending: false)
              .snapshots(),
        ),
      );
      await tester.pump();

      expect(find.text('ROUND 1 COMPLETE'), findsOneWidget);
      expect(find.text('START ROUND 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Start -> Login -> Guest -> Home -> Custom rules navigation', (
      tester,
    ) async {
      await _pumpAtSize(
        tester,
        const Size(844, 390),
        SplashScreen(hasActiveSessionOverride: () => false),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: LoginScreen(onGuestSignIn: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);

      await tester.tap(find.text('Play as guest'));
      await tester.pumpAndSettle();
      expect(find.text('Custom game'), findsOneWidget);

      await tester.tap(find.text('Custom game'));
      await tester.pumpAndSettle();
      expect(find.text('Custom rules coming soon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Help button opens Role Hierarchy dialog cleanly', (
      tester,
    ) async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(signedIn: true);
      final service = RoomService(firestore: firestore, auth: auth);
      await _pumpAtSize(
        tester,
        const Size(844, 390),
        LobbyScreen(roomService: service),
      );

      await tester.tap(find.text('?'));
      await tester.pumpAndSettle();
      expect(find.text('HOW TO PLAY — ROLE HIERARCHY'), findsOneWidget);
      expect(find.text('Raja (5000 pts)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('All 6 chits use 1-based cardIndex so last player can pick card 6', (
      tester,
    ) async {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection('rooms').doc('PICK6').set({
        'hostId': 'p1',
        'status': 'roleSelection',
        'currentRound': 1,
        'roundsTotal': 3,
        'cardSelections': {
          '1': {'playerId': 'p2', 'playerName': 'Priya'},
          '2': {'playerId': 'p3', 'playerName': 'Karthik'},
          '3': {'playerId': 'p4', 'playerName': 'Meera'},
          '4': {'playerId': 'p5', 'playerName': 'Vikram'},
          '5': {'playerId': 'p6', 'playerName': 'Divya'},
        },
        'secretCards': {
          '1': {'role': 'Raja', 'rolePoints': 5000},
          '2': {'role': 'Rani', 'rolePoints': 3000},
          '3': {'role': 'Manthiri', 'rolePoints': 2000},
          '4': {'role': 'Sippai', 'rolePoints': 1000},
          '5': {'role': 'Police', 'rolePoints': 500},
          '6': {'role': 'Thirudan', 'rolePoints': 0},
        },
      });
      const names = ['Arjun', 'Priya', 'Karthik', 'Meera', 'Vikram', 'Divya'];
      for (int i = 0; i < 6; i++) {
        await firestore
            .collection('rooms')
            .doc('PICK6')
            .collection('players')
            .doc('p${i + 1}')
            .set({
              'name': names[i],
              'role': i == 0 ? '' : 'Assigned',
              'isReady': true,
              'score': 0,
              'roundScore': 0,
              'joinedAt': Timestamp.fromDate(DateTime(2026, 1, 1, 10, i)),
            });
      }

      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
      );
      final service = RoomService(firestore: firestore, auth: auth);
      final roomSnap = await firestore.collection('rooms').doc('PICK6').get();
      final playersSnap = await firestore
          .collection('rooms')
          .doc('PICK6')
          .collection('players')
          .orderBy('joinedAt', descending: false)
          .get();

      await _pumpAtSize(
        tester,
        const Size(844, 390),
        CardSelectionWidget(
          roomId: 'PICK6',
          roomData: roomSnap.data()!,
          playerDocs: playersSnap.docs,
          currentUserId: 'p1',
          roomService: service,
        ),
      );

      // Tap the 6th chit (previously cardIndex 0 failed with Invalid card selection)
      await tester.tap(find.bySemanticsLabel('Folded chit 6'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final updatedRoom = await firestore.collection('rooms').doc('PICK6').get();
      expect(updatedRoom.data()?['status'], 'playing');
      expect(
        (updatedRoom.data()?['cardSelections'] as Map)['6']?['playerId'],
        'p1',
      );
      expect(find.text('KEEP IT SECRET!'), findsOneWidget);
      expect(find.text('THIRUDAN · 0 PTS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DevMode badge toggles DEV ON/OFF on Hub and RoomLobby', (
      tester,
    ) async {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection('rooms').doc('DEV123').set({
        'hostId': 'p1',
        'status': 'waiting',
        'roundsTotal': 3,
      });
      await firestore
          .collection('rooms')
          .doc('DEV123')
          .collection('players')
          .doc('p1')
          .set({
            'name': 'Arjun',
            'isReady': false,
            'joinedAt': Timestamp.now(),
          });
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'p1', displayName: 'Arjun'),
      );
      final service = RoomService(firestore: firestore, auth: auth);

      await _pumpAtSize(
        tester,
        const Size(844, 390),
        RoomLobbyScreen(
          roomId: 'DEV123',
          roomService: service,
          currentUserIdOverride: 'p1',
          roomStream: firestore.collection('rooms').doc('DEV123').snapshots(),
          playersStream: firestore
              .collection('rooms')
              .doc('DEV123')
              .collection('players')
              .orderBy('joinedAt', descending: false)
              .snapshots(),
        ),
      );
      await tester.pump();

      expect(DevModeStore.isEnabled, isFalse);
      expect(find.text('ADD 5 SAMPLE PLAYERS'), findsNothing);
      expect(find.text('DEV'), findsNothing);

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Developer mode'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pump();

      expect(find.text('DEV'), findsOneWidget);
      expect(find.text('ADD 5 SAMPLE PLAYERS'), findsOneWidget);

      // Toggle Developer mode back OFF cleanly
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(find.text('DEV'), findsNothing);
      expect(find.text('ADD 5 SAMPLE PLAYERS'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Continue with Google button shows loading state, blocks double tap, sets default name, and navigates Home',
      (tester) async {
        PlayerSessionStore.setPlayerName('');
        final completer = Completer<String?>();
        int invocations = 0;

        await _pumpAtSize(
          tester,
          const Size(844, 390),
          LoginScreen(
            onGuestSignIn: () async {},
            onGoogleSignIn: () {
              invocations++;
              return completer.future;
            },
          ),
        );

        expect(find.text('Continue with Google'), findsOneWidget);
        await tester.tap(find.text('Continue with Google'));
        await tester.pump();

        expect(invocations, 1);
        expect(find.text('Signing in...'), findsOneWidget);

        // Double tap while signing in should be ignored
        await tester.tap(find.text('Signing in...'));
        await tester.pump();
        expect(invocations, 1);

        completer.complete('Kavya');
        await tester.pumpAndSettle();

        expect(PlayerSessionStore.playerName.value, 'Kavya');
        expect(find.text('Custom game'), findsOneWidget);
        expect(tester.takeException(), isNull);
        PlayerSessionStore.setPlayerName('');
      },
    );

    testWidgets('TopBar Settings dialog includes Sign out and returns to Login', (
      tester,
    ) async {
      PlayerSessionStore.setPlayerName('Arjun');
      bool signedOut = false;

      await _pumpAtSize(
        tester,
        const Size(844, 390),
        NotebookStage(
          children: [
            TopBar(
              onSignOut: () async {
                signedOut = true;
              },
            ),
          ],
        ),
      );

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('PLAYER SETTINGS'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(signedOut, isTrue);
      expect(PlayerSessionStore.playerName.value, '');
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
