import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/economy.dart';
import '../models/user_profile.dart';

/// Manages persistent player profiles in `users/{uid}` and ledger streams.
class UserProfileService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  UserProfileService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  DocumentReference<Map<String, dynamic>> _userRef(String uid) =>
      _firestore.collection('users').doc(uid);

  /// Creates `users/{uid}` on first sign-in (`balance = kWelcomeBalance`, stats = 0)
  /// or returns the existing profile without modifying balance or stats.
  Future<UserProfile?> ensureProfile({
    String? uid,
    String? preferredDisplayName,
    bool? isGuest,
    String? photoUrl,
  }) async {
    final user = _auth.currentUser;
    final targetUid = uid ?? user?.uid;
    if (targetUid == null || targetUid.isEmpty) return null;

    final userDocRef = _userRef(targetUid);
    final candidateName = preferredDisplayName?.trim().isNotEmpty == true
        ? preferredDisplayName!.trim()
        : (user?.displayName?.trim().isNotEmpty == true
              ? user!.displayName!.trim()
              : 'Guest');
    final bool resolvedIsGuest = isGuest ?? (user?.isAnonymous ?? true);
    final String? resolvedPhoto = photoUrl ?? user?.photoURL;

    return _firestore.runTransaction<UserProfile>((transaction) async {
      final snap = await transaction.get(userDocRef);
      if (snap.exists && snap.data() != null) {
        final existing = UserProfile.fromMap(targetUid, snap.data()!);
        final Map<String, dynamic> updates = {
          'lastSeen': FieldValue.serverTimestamp(),
        };
        if (existing.displayName == 'Guest' &&
            candidateName.isNotEmpty &&
            candidateName != 'Guest') {
          updates['displayName'] = candidateName;
        }
        if (resolvedPhoto != null &&
            (existing.photoUrl == null || existing.photoUrl!.isEmpty)) {
          updates['photoUrl'] = resolvedPhoto;
        }
        transaction.update(userDocRef, updates);
        return UserProfile(
          uid: existing.uid,
          displayName: updates['displayName'] as String? ?? existing.displayName,
          isGuest: existing.isGuest,
          photoUrl: updates['photoUrl'] as String? ?? existing.photoUrl,
          balance: existing.balance,
          gamesPlayed: existing.gamesPlayed,
          wins: existing.wins,
          losses: existing.losses,
          netPoints: existing.netPoints,
          activeRoomId: existing.activeRoomId,
          createdAt: existing.createdAt,
          lastSeen: DateTime.now(),
        );
      }

      final now = DateTime.now();
      transaction.set(userDocRef, <String, dynamic>{
        'displayName': candidateName,
        'isGuest': resolvedIsGuest,
        'photoUrl': resolvedPhoto,
        'balance': kWelcomeBalance,
        'gamesPlayed': 0,
        'wins': 0,
        'losses': 0,
        'netPoints': 0,
        'activeRoomId': null,
        'createdAt': FieldValue.serverTimestamp(),
        'lastSeen': FieldValue.serverTimestamp(),
      });

      return UserProfile(
        uid: targetUid,
        displayName: candidateName,
        isGuest: resolvedIsGuest,
        photoUrl: resolvedPhoto,
        balance: kWelcomeBalance,
        gamesPlayed: 0,
        wins: 0,
        losses: 0,
        netPoints: 0,
        activeRoomId: null,
        createdAt: now,
        lastSeen: now,
      );
    });
  }

  /// Real-time profile stream for `users/{uid}`.
  Stream<UserProfile?> streamProfile(String uid) {
    return _userRef(uid).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      return UserProfile.fromMap(snap.id, data);
    });
  }

  /// Real-time stream of the last [limit] wallet ledger entries for `users/{uid}`.
  Stream<List<LedgerEntry>> streamLedger(String uid, {int limit = 20}) {
    return _userRef(uid)
        .collection('ledger')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => LedgerEntry.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  /// Updates the player's display name on `users/{uid}`.
  Future<void> updateDisplayName(String name, {String? uid}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw Exception('Display name cannot be empty.');
    }
    final targetUid = uid ?? _auth.currentUser?.uid;
    if (targetUid == null || targetUid.isEmpty) {
      throw Exception('Player is not authenticated.');
    }

    await _userRef(targetUid).update(<String, dynamic>{
      'displayName': trimmed,
      'lastSeen': FieldValue.serverTimestamp(),
    });
  }

  /// Persists or clears the player's active room ID for refresh/rejoin recovery.
  Future<void> setActiveRoomId(String? roomId, {String? uid}) async {
    final targetUid = uid ?? _auth.currentUser?.uid;
    if (targetUid == null || targetUid.isEmpty) return;

    await _userRef(targetUid).update(<String, dynamic>{
      'activeRoomId': roomId,
      'lastSeen': FieldValue.serverTimestamp(),
    });
  }
}
