import 'dart:math' as math;

const int kEntryFee = 2000;
const int kPlayers = 6;
const int kPot = 12000;
const int kWelcomeBalance = 10000;
const List<int> kRankPayouts = <int>[5000, 3000, 2000, 1000, 500, 500];

/// Input score record for final settlement payout computation.
class PlayerScore {
  final String playerId;
  final int totalScore;
  final int joinedAtOrder;

  const PlayerScore({
    required this.playerId,
    required this.totalScore,
    this.joinedAtOrder = 0,
  });
}

/// Ranked entry written inside `rooms/{roomId}.settlement.ranks`.
class SettlementRank {
  final String playerId;
  final int rank;
  final int totalScore;
  final int payout;

  const SettlementRank({
    required this.playerId,
    required this.rank,
    required this.totalScore,
    required this.payout,
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
    'playerId': playerId,
    'rank': rank,
    'totalScore': totalScore,
    'payout': payout,
  };
}

/// Complete settlement output: ranked entries + `{uid: payout}` map.
class SettlementResult {
  final List<SettlementRank> ranks;
  final Map<String, int> payouts;

  const SettlementResult({required this.ranks, required this.payouts});
}

/// Computes ranks and exact payouts summing to `kPot`, splitting ties in 100-pt units
/// with leftover 100-pt units awarded to tied players in `joinedAtOrder` order.
SettlementResult computeSettlement(List<PlayerScore> entries) {
  assert(
    kRankPayouts.length == kPlayers &&
        kRankPayouts.fold<int>(0, (sum, value) => sum + value) == kPot,
    'kRankPayouts must have kPlayers entries summing to kPot',
  );

  if (entries.isEmpty) {
    return const SettlementResult(ranks: <SettlementRank>[], payouts: {});
  }

  final sorted = List<PlayerScore>.from(entries)
    ..sort((a, b) {
      final scoreCmp = b.totalScore.compareTo(a.totalScore);
      if (scoreCmp != 0) return scoreCmp;
      final orderCmp = a.joinedAtOrder.compareTo(b.joinedAtOrder);
      if (orderCmp != 0) return orderCmp;
      return a.playerId.compareTo(b.playerId);
    });

  final ranks = <SettlementRank>[];
  final payouts = <String, int>{};

  int index = 0;
  while (index < sorted.length) {
    final int tiedScore = sorted[index].totalScore;
    int end = index + 1;
    while (end < sorted.length && sorted[end].totalScore == tiedScore) {
      end++;
    }

    final int tieCount = end - index;
    int pool = 0;
    final int limit = math.min(end, kRankPayouts.length);
    for (int r = index; r < limit; r++) {
      pool += kRankPayouts[r];
    }

    final int poolUnits = pool ~/ 100;
    final int baseUnits = poolUnits ~/ tieCount;
    final int remainderUnits = poolUnits % tieCount;
    final int rank = index + 1;

    for (int offset = 0; offset < tieCount; offset++) {
      final entry = sorted[index + offset];
      final int units = baseUnits + (offset < remainderUnits ? 1 : 0);
      final int payout = units * 100;
      payouts[entry.playerId] = payout;
      ranks.add(
        SettlementRank(
          playerId: entry.playerId,
          rank: rank,
          totalScore: entry.totalScore,
          payout: payout,
        ),
      );
    }

    index = end;
  }

  return SettlementResult(ranks: ranks, payouts: payouts);
}

/// Pure function returning `{playerId: payout}` summing to `kPot`.
Map<String, int> computePayouts(List<PlayerScore> entries) {
  return computeSettlement(entries).payouts;
}
