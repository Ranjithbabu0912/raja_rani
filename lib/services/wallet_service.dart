import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/economy.dart';

/// Interface for points wallet operations so client logic can later be swapped
/// for Cloud Functions without touching UI widgets.
abstract class WalletService {
  /// Debits entry fee in escrow, writes an immutable entry ledger record,
  /// and marks the player ready + paid inside one Firestore transaction.
  Future<void> payEntryAndReady({required String roomId});

  /// Refunds entry fee while room status is still `'waiting'`, writes a refund
  /// ledger record, and marks the player not ready / unpaid.
  Future<void> refundEntryAndUnready({required String roomId});

  /// Idempotently claims the player's settlement payout once `status == 'completed'`.
  Future<int> claimPayout({required String roomId});

  /// Debug-only wallet top-up creating a `'dev_topup'` ledger entry.
  Future<void> devTopUp({int amount = 10000});
}

/// Client-side Firestore implementation of [WalletService].
///
/// Ledger IDs use an incrementing `paymentSeq` counter stored on
/// `rooms/{roomId}/players/{uid}` (`entry_{roomId}_{seq}` and
/// `refund_{roomId}_{seq}`) because ledger documents are immutable, allowing a
/// player to un-ready and re-ready cleanly in the same room. Payout claims use
/// the deterministic ID `payout_{roomId}` so each room can only be claimed once.
class FirestoreWalletService implements WalletService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FirestoreWalletService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  String _requireUid() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw Exception('Player is not authenticated.');
    }
    return uid;
  }

  @override
  Future<void> payEntryAndReady({required String roomId}) async {
    final uid = _requireUid();
    final roomRef = _firestore.collection('rooms').doc(roomId);
    final playerRef = roomRef.collection('players').doc(uid);
    final userRef = _firestore.collection('users').doc(uid);

    await _firestore.runTransaction((transaction) async {
      final roomSnap = await transaction.get(roomRef);
      if (!roomSnap.exists || roomSnap.data() == null) {
        throw Exception('Room does not exist.');
      }
      final roomData = roomSnap.data()!;
      if (roomData['status']?.toString() != 'waiting') {
        throw Exception('Cannot pay entry after game has started.');
      }

      final playerSnap = await transaction.get(playerRef);
      if (!playerSnap.exists || playerSnap.data() == null) {
        throw Exception('Player not found in room.');
      }
      final playerData = playerSnap.data()!;
      if (playerData['paid'] == true && playerData['isReady'] == true) {
        return;
      }

      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists || userSnap.data() == null) {
        throw Exception('Player profile not found.');
      }
      final userData = userSnap.data()!;

      final int entryFee =
          (roomData['entryFee'] as num?)?.toInt() ?? kEntryFee;
      final int currentSeq = (playerData['paymentSeq'] as num?)?.toInt() ?? 0;
      final int nextSeq = currentSeq + 1;
      final String entryId = 'entry_${roomId}_$nextSeq';
      final entryDocRef = userRef.collection('ledger').doc(entryId);

      final existingEntry = await transaction.get(entryDocRef);
      if (existingEntry.exists) {
        return;
      }

      final int oldBalance = (userData['balance'] as num?)?.toInt() ?? 0;
      if (oldBalance < entryFee) {
        throw Exception('Not enough points');
      }

      final int newBalance = oldBalance - entryFee;
      final timestamp = FieldValue.serverTimestamp();

      transaction.set(entryDocRef, <String, dynamic>{
        'type': 'entry',
        'amount': -entryFee,
        'roomId': roomId,
        'balanceAfter': newBalance,
        'createdAt': timestamp,
      });

      transaction.update(userRef, <String, dynamic>{
        'balance': newBalance,
        'lastSeen': timestamp,
        'lastLedgerId': entryId,
        'lastLedgerRoomId': roomId,
      });

      transaction.update(playerRef, <String, dynamic>{
        'isReady': true,
        'paid': true,
        'paymentSeq': nextSeq,
      });
    });
  }

  @override
  Future<void> refundEntryAndUnready({required String roomId}) async {
    final uid = _requireUid();
    final roomRef = _firestore.collection('rooms').doc(roomId);
    final playerRef = roomRef.collection('players').doc(uid);
    final userRef = _firestore.collection('users').doc(uid);

    await _firestore.runTransaction((transaction) async {
      final roomSnap = await transaction.get(roomRef);
      if (!roomSnap.exists || roomSnap.data() == null) {
        throw Exception('Room does not exist.');
      }
      final roomData = roomSnap.data()!;
      if (roomData['status']?.toString() != 'waiting') {
        throw Exception('Cannot un-ready after the game has started.');
      }

      final playerSnap = await transaction.get(playerRef);
      if (!playerSnap.exists || playerSnap.data() == null) {
        throw Exception('Player not found in room.');
      }
      final playerData = playerSnap.data()!;
      if (playerData['paid'] != true || playerData['isReady'] != true) {
        return;
      }

      final int seq = (playerData['paymentSeq'] as num?)?.toInt() ?? 0;
      if (seq < 1) return;

      final String refundId = 'refund_${roomId}_$seq';
      final refundDocRef = userRef.collection('ledger').doc(refundId);
      final existingRefund = await transaction.get(refundDocRef);
      if (existingRefund.exists) {
        return;
      }

      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists || userSnap.data() == null) {
        throw Exception('Player profile not found.');
      }
      final userData = userSnap.data()!;

      final int entryFee =
          (roomData['entryFee'] as num?)?.toInt() ?? kEntryFee;
      final int oldBalance = (userData['balance'] as num?)?.toInt() ?? 0;
      final int newBalance = oldBalance + entryFee;
      final timestamp = FieldValue.serverTimestamp();

      transaction.set(refundDocRef, <String, dynamic>{
        'type': 'refund',
        'amount': entryFee,
        'roomId': roomId,
        'balanceAfter': newBalance,
        'createdAt': timestamp,
      });

      transaction.update(userRef, <String, dynamic>{
        'balance': newBalance,
        'lastSeen': timestamp,
        'lastLedgerId': refundId,
        'lastLedgerRoomId': roomId,
      });

      transaction.update(playerRef, <String, dynamic>{
        'isReady': false,
        'paid': false,
      });
    });
  }

  @override
  Future<int> claimPayout({required String roomId}) async {
    final uid = _requireUid();
    final roomRef = _firestore.collection('rooms').doc(roomId);
    final userRef = _firestore.collection('users').doc(uid);
    final String payoutId = 'payout_$roomId';
    final payoutDocRef = userRef.collection('ledger').doc(payoutId);

    return _firestore.runTransaction<int>((transaction) async {
      final existingPayout = await transaction.get(payoutDocRef);
      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists || userSnap.data() == null) {
        throw Exception('Player profile not found.');
      }
      final userData = userSnap.data()!;

      if (existingPayout.exists) {
        if (userData['activeRoomId'] == roomId) {
          transaction.update(userRef, <String, dynamic>{
            'activeRoomId': null,
            'lastSeen': FieldValue.serverTimestamp(),
          });
        }
        return 0;
      }

      final roomSnap = await transaction.get(roomRef);
      if (!roomSnap.exists || roomSnap.data() == null) {
        throw Exception('Room does not exist.');
      }
      final roomData = roomSnap.data()!;
      if (roomData['status']?.toString() != 'completed') {
        throw Exception('Room has not completed yet.');
      }

      final settlement = roomData['settlement'];
      if (settlement is! Map) {
        throw Exception('Room settlement is not ready yet.');
      }

      final payouts = settlement['payouts'];
      if (payouts is! Map || !payouts.containsKey(uid)) {
        if (userData['activeRoomId'] == roomId) {
          transaction.update(userRef, <String, dynamic>{
            'activeRoomId': null,
            'lastSeen': FieldValue.serverTimestamp(),
          });
        }
        return 0;
      }

      final int payout = (payouts[uid] as num?)?.toInt() ?? 0;
      int rank = 6;
      final ranks = settlement['ranks'];
      if (ranks is List) {
        for (final r in ranks) {
          if (r is Map && r['playerId']?.toString() == uid) {
            rank = (r['rank'] as num?)?.toInt() ?? 6;
            break;
          }
        }
      }

      final int entryFee =
          (roomData['entryFee'] as num?)?.toInt() ?? kEntryFee;
      final int oldBalance = (userData['balance'] as num?)?.toInt() ?? 0;
      final int newBalance = oldBalance + payout;
      final int oldGames = (userData['gamesPlayed'] as num?)?.toInt() ?? 0;
      final int oldWins = (userData['wins'] as num?)?.toInt() ?? 0;
      final int oldLosses = (userData['losses'] as num?)?.toInt() ?? 0;
      final int oldNet = (userData['netPoints'] as num?)?.toInt() ?? 0;
      final timestamp = FieldValue.serverTimestamp();

      transaction.set(payoutDocRef, <String, dynamic>{
        'type': 'payout',
        'amount': payout,
        'roomId': roomId,
        'rank': rank,
        'balanceAfter': newBalance,
        'createdAt': timestamp,
      });

      transaction.update(userRef, <String, dynamic>{
        'balance': newBalance,
        'gamesPlayed': oldGames + 1,
        'wins': oldWins + (rank == 1 ? 1 : 0),
        'losses': oldLosses + (payout < entryFee ? 1 : 0),
        'netPoints': oldNet + (payout - entryFee),
        'activeRoomId': null,
        'lastSeen': timestamp,
        'lastLedgerId': payoutId,
        'lastLedgerRoomId': roomId,
      });

      return payout;
    });
  }

  @override
  Future<void> devTopUp({int amount = 10000}) async {
    if (!kDebugMode) {
      throw Exception('Dev top-up is only available in debug mode.');
    }
    final uid = _requireUid();
    final userRef = _firestore.collection('users').doc(uid);
    final String ledgerId = 'dev_topup_${DateTime.now().millisecondsSinceEpoch}';
    final ledgerRef = userRef.collection('ledger').doc(ledgerId);

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists || userSnap.data() == null) {
        throw Exception('Player profile not found.');
      }
      final int oldBalance = (userSnap.data()!['balance'] as num?)?.toInt() ?? 0;
      final int newBalance = oldBalance + amount;
      final timestamp = FieldValue.serverTimestamp();

      transaction.set(ledgerRef, <String, dynamic>{
        'type': 'dev_topup',
        'amount': amount,
        'roomId': null,
        'balanceAfter': newBalance,
        'createdAt': timestamp,
      });

      transaction.update(userRef, <String, dynamic>{
        'balance': newBalance,
        'lastSeen': timestamp,
        'lastLedgerId': ledgerId,
      });
    });
  }
}
