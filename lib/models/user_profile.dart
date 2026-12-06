import 'package:cloud_firestore/cloud_firestore.dart';

import 'economy.dart';

/// Persistent player profile stored under `users/{uid}`.
class UserProfile {
  final String uid;
  final String displayName;
  final bool isGuest;
  final String? photoUrl;
  final int balance;
  final int gamesPlayed;
  final int wins;
  final int losses;
  final int netPoints;
  final String? activeRoomId;
  final DateTime? createdAt;
  final DateTime? lastSeen;

  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.isGuest,
    this.photoUrl,
    required this.balance,
    required this.gamesPlayed,
    required this.wins,
    required this.losses,
    required this.netPoints,
    this.activeRoomId,
    this.createdAt,
    this.lastSeen,
  });

  factory UserProfile.fromMap(String uid, Map<String, dynamic> map) {
    DateTime? parseDate(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is DateTime) return raw;
      return null;
    }

    final rawName = map['displayName']?.toString().trim() ?? '';
    return UserProfile(
      uid: uid,
      displayName: rawName.isEmpty ? 'Guest' : rawName,
      isGuest: map['isGuest'] == true,
      photoUrl: map['photoUrl']?.toString(),
      balance: (map['balance'] as num?)?.toInt() ?? kWelcomeBalance,
      gamesPlayed: (map['gamesPlayed'] as num?)?.toInt() ?? 0,
      wins: (map['wins'] as num?)?.toInt() ?? 0,
      losses: (map['losses'] as num?)?.toInt() ?? 0,
      netPoints: (map['netPoints'] as num?)?.toInt() ?? 0,
      activeRoomId: map['activeRoomId']?.toString(),
      createdAt: parseDate(map['createdAt']),
      lastSeen: parseDate(map['lastSeen']),
    );
  }
}

/// Immutable wallet transaction entry stored at `users/{uid}/ledger/{entryId}`.
class LedgerEntry {
  final String id;
  final String type;
  final int amount;
  final String? roomId;
  final int? rank;
  final int balanceAfter;
  final DateTime? createdAt;

  const LedgerEntry({
    required this.id,
    required this.type,
    required this.amount,
    this.roomId,
    this.rank,
    required this.balanceAfter,
    this.createdAt,
  });

  factory LedgerEntry.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseDate(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is DateTime) return raw;
      return null;
    }

    return LedgerEntry(
      id: id,
      type: map['type']?.toString() ?? '',
      amount: (map['amount'] as num?)?.toInt() ?? 0,
      roomId: map['roomId']?.toString(),
      rank: (map['rank'] as num?)?.toInt(),
      balanceAfter: (map['balanceAfter'] as num?)?.toInt() ?? 0,
      createdAt: parseDate(map['createdAt']),
    );
  }
}
