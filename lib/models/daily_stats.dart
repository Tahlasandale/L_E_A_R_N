import 'dart:math';

/// Statistiques agrégées pour une journée calendaire (`YYYY-MM-DD`).
class DailyStatsEntry {
  final String dateKey;
  int reviewedCount;
  int newCardsCount;
  int againCount;
  int hardCount;
  int goodCount;
  int easyCount;
  bool bossCompleted;
  int bestTimeAttackScore;

  DailyStatsEntry({
    required this.dateKey,
    this.reviewedCount = 0,
    this.newCardsCount = 0,
    this.againCount = 0,
    this.hardCount = 0,
    this.goodCount = 0,
    this.easyCount = 0,
    this.bossCompleted = false,
    this.bestTimeAttackScore = 0,
  });

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  double get accuracy {
    final total = againCount + hardCount + goodCount + easyCount;
    if (total == 0) return 0.0;
    return (hardCount + goodCount + easyCount) / total;
  }

  /// Niveau d'intensité (0..4) pour la heatmap d'activité style GitHub.
  int get intensityLevel {
    if (reviewedCount <= 0) return 0;
    if (reviewedCount <= 5) return 1;
    if (reviewedCount <= 15) return 2;
    if (reviewedCount <= 35) return 3;
    return 4;
  }

  DailyStatsEntry copy() {
    return DailyStatsEntry(
      dateKey: dateKey,
      reviewedCount: reviewedCount,
      newCardsCount: newCardsCount,
      againCount: againCount,
      hardCount: hardCount,
      goodCount: goodCount,
      easyCount: easyCount,
      bossCompleted: bossCompleted,
      bestTimeAttackScore: bestTimeAttackScore,
    );
  }

  DailyStatsEntry mergeWith(DailyStatsEntry other) {
    return DailyStatsEntry(
      dateKey: dateKey,
      reviewedCount: max(reviewedCount, other.reviewedCount),
      newCardsCount: max(newCardsCount, other.newCardsCount),
      againCount: max(againCount, other.againCount),
      hardCount: max(hardCount, other.hardCount),
      goodCount: max(goodCount, other.goodCount),
      easyCount: max(easyCount, other.easyCount),
      bossCompleted: bossCompleted || other.bossCompleted,
      bestTimeAttackScore: max(bestTimeAttackScore, other.bestTimeAttackScore),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'dateKey': dateKey,
      'reviewedCount': reviewedCount,
      'newCardsCount': newCardsCount,
      'againCount': againCount,
      'hardCount': hardCount,
      'goodCount': goodCount,
      'easyCount': easyCount,
      'bossCompleted': bossCompleted,
      'bestTimeAttackScore': bestTimeAttackScore,
    };
  }

  factory DailyStatsEntry.fromJson(Map<String, dynamic> json, {String? fallbackKey}) {
    return DailyStatsEntry(
      dateKey: (json['dateKey'] as String?) ?? fallbackKey ?? formatDateKey(DateTime.now()),
      reviewedCount: (json['reviewedCount'] as num?)?.toInt() ?? 0,
      newCardsCount: (json['newCardsCount'] as num?)?.toInt() ?? 0,
      againCount: (json['againCount'] as num?)?.toInt() ?? 0,
      hardCount: (json['hardCount'] as num?)?.toInt() ?? 0,
      goodCount: (json['goodCount'] as num?)?.toInt() ?? 0,
      easyCount: (json['easyCount'] as num?)?.toInt() ?? 0,
      bossCompleted: json['bossCompleted'] as bool? ?? false,
      bestTimeAttackScore: (json['bestTimeAttackScore'] as num?)?.toInt() ?? 0,
    );
  }
}
