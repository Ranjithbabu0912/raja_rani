import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:raja_rani/models/economy.dart';
import 'package:raja_rani/services/user_profile_service.dart';
import 'package:raja_rani/services/wallet_service.dart';
import 'package:raja_rani/widgets/notebook_stage.dart';

void _verifyPayoutInvariants(Map<String, int> payouts) {
  expect(payouts.length, kPlayers);
  final int sum = payouts.values.fold<int>(0, (acc, value) => acc + value);
  expect(sum, kPot);
  for (final int amount in payouts.values) {
    expect(amount % 100, 0, reason: 'Payout $amount must be a multiple of 100');
    expect(amount >= 0, isTrue);
  }
}

Future<void> _seedUser({
  required FakeFirebaseFirestore firestore,
  required String uid,
  int balance = kWelcomeBalance,
  String displayName = 'Tester',
  String? activeRoomId,
}) async {
  await firestore.collection('users').doc(uid).set({
    'displayName': displayName,
    'isGuest': true,
    'photoUrl': null,
    'balance': balance,
    'gamesPlayed': 0,
    'wins': 0,
    'losses': 0,
    'netPoints': 0,
    'activeRoomId': activeRoomId,
  });
}

Future<void> _seedRoomForWallet({
  required FakeFirebaseFirestore firestore,
  required String roomId,
  required String uid,
  String status = 'waiting',
  int entryFee = kEntryFee,
  bool paid = false,
  bool isReady = false,
  int paymentSeq = 0,
  Map<String, dynamic>? settlement,
}) async {
  final roomRef = firestore.collection('rooms').doc(roomId);
  await roomRef.set({
    'hostId': uid,
    'status': status,
    'entryFee': entryFee,
    'pot': entryFee * kPlayers,
    if (settlement != null) 'settlement': settlement,
  });
  await roomRef.collection('players').doc(uid).set({
    'name': 'Player 1',
    'isReady': isReady,
    'paid': paid,
    'paymentSeq': paymentSeq,
    'joinedAt': Timestamp.fromDate(DateTime(2026, 1, 1, 12, 0)),
  });
}

void main() {
  group('computePayouts', () {
    test('no ties matches 5000/3000/2000/1000/500/500', () {
      final payouts = computePayouts(const [
        PlayerScore(playerId: 'p1', totalScore: 9000, joinedAtOrder: 0),
        PlayerScore(playerId: 'p2', totalScore: 7000, joinedAtOrder: 1),
        PlayerScore(playerId: 'p3', totalScore: 5000, joinedAtOrder: 2),
        PlayerScore(playerId: 'p4', totalScore: 3000, joinedAtOrder: 3),
        PlayerScore(playerId: 'p5', totalScore: 1000, joinedAtOrder: 4),
        PlayerScore(playerId: 'p6', totalScore: 0, joinedAtOrder: 5),
      ]);
      expect(payouts, {
        'p1': 5000,
        'p2': 3000,
        'p3': 2000,
        'p4': 1000,
        'p5': 500,
        'p6': 500,
      });
      _verifyPayoutInvariants(payouts);
    });

    test('two-way tie for 1st splits 1st+2nd pot equally (4000/4000)', () {
      final payouts = computePayouts(const [
        PlayerScore(playerId: 'p1', totalScore: 8000, joinedAtOrder: 0),
        PlayerScore(playerId: 'p2', totalScore: 8000, joinedAtOrder: 1),
        PlayerScore(playerId: 'p3', totalScore: 5000, joinedAtOrder: 2),
        PlayerScore(playerId: 'p4', totalScore: 3000, joinedAtOrder: 3),
        PlayerScore(playerId: 'p5', totalScore: 1000, joinedAtOrder: 4),
        PlayerScore(playerId: 'p6', totalScore: 0, joinedAtOrder: 5),
      ]);
      expect(payouts['p1'], 4000);
      expect(payouts['p2'], 4000);
      expect(payouts['p3'], 2000);
      expect(payouts['p4'], 1000);
      expect(payouts['p5'], 500);
      expect(payouts['p6'], 500);
      _verifyPayoutInvariants(payouts);
    });

    test('three-way tie in middle distributes 100-unit remainder by joinedAtOrder', () {
      // Ranks 3, 4, 5 pool 2000 + 1000 + 500 = 3500 = 35 * 100.
      // 35 / 3 = 11 units (1100), remainder 2 units -> +100 each to earliest 2.
      final payouts = computePayouts(const [
        PlayerScore(playerId: 'p1', totalScore: 9000, joinedAtOrder: 0),
        PlayerScore(playerId: 'p2', totalScore: 8000, joinedAtOrder: 1),
        PlayerScore(playerId: 'p5', totalScore: 4000, joinedAtOrder: 4),
        PlayerScore(playerId: 'p3', totalScore: 4000, joinedAtOrder: 2),
        PlayerScore(playerId: 'p4', totalScore: 4000, joinedAtOrder: 3),
        PlayerScore(playerId: 'p6', totalScore: 1000, joinedAtOrder: 5),
      ]);
      expect(payouts['p1'], 5000);
      expect(payouts['p2'], 3000);
      expect(payouts['p3'], 1200);
      expect(payouts['p4'], 1200);
      expect(payouts['p5'], 1100);
      expect(payouts['p6'], 500);
      _verifyPayoutInvariants(payouts);
    });

    test('six-way tie splits 12000 into 2000 each', () {
      final payouts = computePayouts(const [
        PlayerScore(playerId: 'p1', totalScore: 5000, joinedAtOrder: 0),
        PlayerScore(playerId: 'p2', totalScore: 5000, joinedAtOrder: 1),
        PlayerScore(playerId: 'p3', totalScore: 5000, joinedAtOrder: 2),
        PlayerScore(playerId: 'p4', totalScore: 5000, joinedAtOrder: 3),
        PlayerScore(playerId: 'p5', totalScore: 5000, joinedAtOrder: 4),
        PlayerScore(playerId: 'p6', totalScore: 5000, joinedAtOrder: 5),
      ]);
      for (final p in payouts.values) {
        expect(p, 2000);
      }
      _verifyPayoutInvariants(payouts);
    });
  });

  group('FirestoreWalletService entry & refund', () {
    test('payEntryAndReady debits 2000, writes ledger doc, and is idempotent on repeat', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u1', isAnonymous: true),
      );
      final wallet = FirestoreWalletService(firestore: firestore, auth: auth);

      await _seedUser(firestore: firestore, uid: 'u1', balance: 10000);
      await _seedRoomForWallet(firestore: firestore, roomId: 'RM0001', uid: 'u1');

      await wallet.payEntryAndReady(roomId: 'RM0001');

      var userData = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userData['balance'], 8000);
      var playerData = (await firestore
              .collection('rooms')
              .doc('RM0001')
              .collection('players')
              .doc('u1')
              .get())
          .data()!;
      expect(playerData['paid'], isTrue);
      expect(playerData['isReady'], isTrue);
      expect(playerData['paymentSeq'], 1);

      final ledgerSnap = await firestore
          .collection('users')
          .doc('u1')
          .collection('ledger')
          .doc('entry_RM0001_1')
          .get();
      expect(ledgerSnap.exists, isTrue);
      expect(ledgerSnap.data()!['type'], 'entry');
      expect(ledgerSnap.data()!['amount'], -2000);
      expect(ledgerSnap.data()!['balanceAfter'], 8000);
      expect(ledgerSnap.data()!['roomId'], 'RM0001');

      // Second call must be idempotent.
      await wallet.payEntryAndReady(roomId: 'RM0001');
      userData = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userData['balance'], 8000);
    });

    test('payEntryAndReady throws when balance is below 2000 leaving balance unchanged', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u1', isAnonymous: true),
      );
      final wallet = FirestoreWalletService(firestore: firestore, auth: auth);

      await _seedUser(firestore: firestore, uid: 'u1', balance: 1500);
      await _seedRoomForWallet(firestore: firestore, roomId: 'RM0002', uid: 'u1');

      await expectLater(
        () => wallet.payEntryAndReady(roomId: 'RM0002'),
        throwsA(isA<Exception>()),
      );

      final userData = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userData['balance'], 1500);
      final playerData = (await firestore
              .collection('rooms')
              .doc('RM0002')
              .collection('players')
              .doc('u1')
              .get())
          .data()!;
      expect(playerData['paid'], isFalse);
      expect(playerData['isReady'], isFalse);
    });

    test('refund works before start and allows re-paying, blocked after start', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u1', isAnonymous: true),
      );
      final wallet = FirestoreWalletService(firestore: firestore, auth: auth);

      await _seedUser(firestore: firestore, uid: 'u1', balance: 10000);
      await _seedRoomForWallet(firestore: firestore, roomId: 'RM0003', uid: 'u1');

      await wallet.payEntryAndReady(roomId: 'RM0003');
      await wallet.refundEntryAndUnready(roomId: 'RM0003');

      final userAfterRefund = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userAfterRefund['balance'], 10000);
      final refundDoc = await firestore
          .collection('users')
          .doc('u1')
          .collection('ledger')
          .doc('refund_RM0003_1')
          .get();
      expect(refundDoc.exists, isTrue);
      expect(refundDoc.data()!['amount'], 2000);
      expect(refundDoc.data()!['balanceAfter'], 10000);

      // Re-ready creates entry_RM0003_2.
      await wallet.payEntryAndReady(roomId: 'RM0003');
      final userAfterRePay = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userAfterRePay['balance'], 8000);
      final entry2 = await firestore
          .collection('users')
          .doc('u1')
          .collection('ledger')
          .doc('entry_RM0003_2')
          .get();
      expect(entry2.exists, isTrue);

      // Once room moves out of waiting, refund must throw.
      await firestore.collection('rooms').doc('RM0003').update({'status': 'playing'});
      await expectLater(
        () => wallet.refundEntryAndUnready(roomId: 'RM0003'),
        throwsA(isA<Exception>()),
      );
      final userAfterBlocked = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userAfterBlocked['balance'], 8000);
    });
  });

  group('FirestoreWalletService claimPayout', () {
    test('claims once for 1st place and updates stats, 2nd call is no-op', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u1', isAnonymous: true),
      );
      final wallet = FirestoreWalletService(firestore: firestore, auth: auth);

      await _seedUser(
        firestore: firestore,
        uid: 'u1',
        balance: 8000,
        activeRoomId: 'RM0004',
      );
      await _seedRoomForWallet(
        firestore: firestore,
        roomId: 'RM0004',
        uid: 'u1',
        status: 'completed',
        paid: true,
        isReady: true,
        paymentSeq: 1,
        settlement: {
          'ranks': [
            {'playerId': 'u1', 'rank': 1, 'totalScore': 12000, 'payout': 5000},
          ],
          'payouts': {'u1': 5000},
        },
      );

      final firstClaim = await wallet.claimPayout(roomId: 'RM0004');
      expect(firstClaim, 5000);

      var userData = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userData['balance'], 13000);
      expect(userData['gamesPlayed'], 1);
      expect(userData['wins'], 1);
      expect(userData['losses'], 0);
      expect(userData['netPoints'], 3000);
      expect(userData['activeRoomId'], isNull);

      // Second call must be a no-op returning 0.
      final secondClaim = await wallet.claimPayout(roomId: 'RM0004');
      expect(secondClaim, 0);
      userData = (await firestore.collection('users').doc('u1').get()).data()!;
      expect(userData['balance'], 13000);
      expect(userData['gamesPlayed'], 1);
    });

    test('updates stats accurately for a net loser (500 payout vs 2000 entry)', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u2', isAnonymous: true),
      );
      final wallet = FirestoreWalletService(firestore: firestore, auth: auth);

      await _seedUser(
        firestore: firestore,
        uid: 'u2',
        balance: 8000,
        activeRoomId: 'RM0005',
      );
      await _seedRoomForWallet(
        firestore: firestore,
        roomId: 'RM0005',
        uid: 'u2',
        status: 'completed',
        paid: true,
        isReady: true,
        paymentSeq: 1,
        settlement: {
          'ranks': [
            {'playerId': 'u2', 'rank': 6, 'totalScore': 0, 'payout': 500},
          ],
          'payouts': {'u2': 500},
        },
      );

      final claimed = await wallet.claimPayout(roomId: 'RM0005');
      expect(claimed, 500);

      final userData = (await firestore.collection('users').doc('u2').get()).data()!;
      expect(userData['balance'], 8500);
      expect(userData['gamesPlayed'], 1);
      expect(userData['wins'], 0);
      expect(userData['losses'], 1);
      expect(userData['netPoints'], -1500);
      expect(userData['activeRoomId'], isNull);
    });
  });

  group('UserProfileService persistence', () {
    test('ensureProfile creates once with welcome balance, preserves modified balance, and reloads name across restart', () async {
      final firestore = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'guest_99', isAnonymous: true),
      );
      final profileService = UserProfileService(firestore: firestore, auth: auth);

      final created = await profileService.ensureProfile(
        preferredDisplayName: 'Guest',
        isGuest: true,
      );
      expect(created, isNotNull);
      expect(created!.balance, kWelcomeBalance);
      expect(created.gamesPlayed, 0);
      expect(created.wins, 0);
      expect(created.losses, 0);
      expect(created.netPoints, 0);

      // Simulate wallet balance change & display name update.
      await firestore.collection('users').doc('guest_99').update({'balance': 14500});
      await profileService.updateDisplayName('Kavin');

      // Simulate app restart by clearing in-memory PlayerSessionStore.
      PlayerSessionStore.clear();
      expect(PlayerSessionStore.playerName.value, isEmpty);

      final reloaded = await UserProfileService(
        firestore: firestore,
        auth: auth,
      ).ensureProfile();
      expect(reloaded, isNotNull);
      expect(reloaded!.displayName, 'Kavin');
      expect(reloaded.balance, 14500);

      PlayerSessionStore.updateFromProfile(reloaded);
      expect(PlayerSessionStore.playerName.value, 'Kavin');
      expect(PlayerSessionStore.balance.value, 14500);
    });
  });
}
