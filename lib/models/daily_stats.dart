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
  int bestQcmStreak;
  int timeSpentSeconds;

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
    this.bestQcmStreak = 0,
    this.timeSpentSeconds = 0,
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

  /// Niveau d'intensité (0..4) pour la heatmap d'activité style GitHub (seuil défaut 1).
  int get intensityLevel {
    if (reviewedCount <= 0) return 0;
    if (reviewedCount <= 5) return 1;
    if (reviewedCount <= 15) return 2;
    if (reviewedCount <= 35) return 3;
    return 4;
  }

  /// Niveau d'intensité dynamique indexé sur le seuil `minCardsForStreak` (`T`) :
  /// - `0` : aucune carte révisée
  /// - `-1` : entre `1` et `T - 1` (seuil non encore atteint -> teinte neutre)
  /// - `1..4` : à partir de `T` (`100%`), puis `150%`, `200%`, `300%` arrondis de `T`.
  int intensityLevelForThreshold(int minCardsForStreak) {
    if (reviewedCount <= 0) return 0;
    final int t = minCardsForStreak < 1 ? 1 : minCardsForStreak;
    if (reviewedCount < t) return -1;

    final int lvl1 = t;
    final int lvl2 = max(lvl1 + 1, (t * 1.5).round());
    final int lvl3 = max(lvl2 + 1, (t * 2.0).round());
    final int lvl4 = max(lvl3 + 1, (t * 3.0).round());

    if (reviewedCount >= lvl4) return 4;
    if (reviewedCount >= lvl3) return 3;
    if (reviewedCount >= lvl2) return 2;
    return 1;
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
      bestQcmStreak: bestQcmStreak,
      timeSpentSeconds: timeSpentSeconds,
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
      bestQcmStreak: max(bestQcmStreak, other.bestQcmStreak),
      timeSpentSeconds: max(timeSpentSeconds, other.timeSpentSeconds),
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
      'bestQcmStreak': bestQcmStreak,
      'timeSpentSeconds': timeSpentSeconds,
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
      bestQcmStreak: (json['bestQcmStreak'] as num?)?.toInt() ?? 0,
      timeSpentSeconds: (json['timeSpentSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}
