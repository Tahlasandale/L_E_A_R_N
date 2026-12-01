import 'dart:math';
import '../models/flashcard.dart';

class FsrsResult {
  final int reps;
  final double interval; // strictement en jours (0 = révision le jour même)
  final double ease; // maintenu synchronisé pour rétrocompatibilité Isar
  final double stability; // en jours (FSRS S)
  final double difficulty; // 1.0 .. 10.0 (FSRS D)
  final int lapses;
  final DateTime dueDate;

  const FsrsResult({
    required this.reps,
    required this.interval,
    required this.ease,
    required this.stability,
    required this.difficulty,
    required this.lapses,
    required this.dueDate,
  });
}

class FsrsState {
  final double stability;
  final double difficulty;
  final int lapses;

  const FsrsState({
    required this.stability,
    required this.difficulty,
    required this.lapses,
  });
}

/// Implémentation FSRS-4.5 en jours uniquement (aucune logique en minutes/heures).
class FsrsService {
  static const double _factor = 19.0 / 81.0;
  static const double _decay = -0.5;

  /// Poids standards FSRS-4.5 (17 paramètres)
  static const List<double> defaultWeights = [
    0.40255, // w0: S0(Again)
    1.18385, // w1: S0(Hard)
    3.173,   // w2: S0(Good)
    15.69105,// w3: S0(Easy)
    7.1949,  // w4: D0 base
    0.5345,  // w5: D0 grade slope
    1.4604,  // w6: D delta per grade
    0.0046,  // w7: D mean reversion
    1.54575, // w8: recall S exp
    0.1192,  // w9: recall S power
    1.01925, // w10: recall R gain
    1.9395,  // w11: forget S base
    0.11,    // w12: forget D power
    0.29605, // w13: forget S power
    2.2698,  // w14: forget R gain
    0.2315,  // w15: Hard penalty
    2.9898,  // w16: Easy bonus
  ];

  static DateTime _midnight(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  /// Valide et normalise une liste de 17 poids FSRS-4.5 (retombe sur `defaultWeights` si invalide).
  static List<double> normalizeWeights(List<double>? weights) {
    if (weights == null || weights.length != 17) return defaultWeights;
    for (final v in weights) {
      if (!v.isFinite) return defaultWeights;
    }
    return weights;
  }

  /// Probabilité de mémorisation R(t, S) selon la courbe d'oubli FSRS-4.5.
  static double retrievability({
    required double elapsedDays,
    required double stability,
  }) {
    if (stability <= 0.0) return 0.0;
    if (elapsedDays <= 0.0) return 1.0;
    return pow(1.0 + _factor * (elapsedDays / stability), _decay)
        .toDouble()
        .clamp(0.0, 1.0);
  }

  /// Convertit une stabilité S (en jours) en intervalle entier en jours pour `desiredRetention`.
  static int nextIntervalDays({
    required double stability,
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
  }) {
    final r = desiredRetention.clamp(0.70, 0.99);
    final maxDays = max(1, maxIntervalDays);
    final raw = (stability / _factor) * (pow(r, 1.0 / _decay) - 1.0);
    return raw.round().clamp(1, maxDays);
  }

  static double initialStability(int grade, {List<double>? weights}) {
    final w = normalizeWeights(weights);
    final idx = grade.clamp(1, 4) - 1;
    return max(0.05, w[idx]);
  }

  static double initialDifficulty(int grade, {List<double>? weights}) {
    final w = normalizeWeights(weights);
    final g = grade.clamp(1, 4);
    final d = w[4] - exp(w[5] * (g - 1)) + 1.0;
    return d.clamp(1.0, 10.0);
  }

  static double nextDifficulty(
    double oldDifficulty,
    int grade, {
    List<double>? weights,
  }) {
    final w = normalizeWeights(weights);
    final g = grade.clamp(1, 4);
    final delta = -w[6] * (g - 3);
    final candidate = oldDifficulty + delta;
    final d0Easy = initialDifficulty(4, weights: w);
    final meanReverted = w[7] * d0Easy + (1.0 - w[7]) * candidate;
    return meanReverted.clamp(1.0, 10.0);
  }

  static double nextRecallStability({
    required double difficulty,
    required double stability,
    required double retrievabilityValue,
    required int grade,
    List<double>? weights,
  }) {
    final w = normalizeWeights(weights);
    final hardPenalty = grade == 2 ? w[15] : 1.0;
    final easyBonus = grade == 4 ? w[16] : 1.0;
    final growth = exp(w[8]) *
        (11.0 - difficulty) *
        pow(max(0.1, stability), -w[9]) *
        (exp(w[10] * (1.0 - retrievabilityValue)) - 1.0) *
        hardPenalty *
        easyBonus;
    return max(0.1, stability * (1.0 + growth));
  }

  static double nextForgetStability({
    required double difficulty,
    required double stability,
    required double retrievabilityValue,
    List<double>? weights,
  }) {
    final w = normalizeWeights(weights);
    final sSafe = max(0.1, stability);
    final sf = w[11] *
        pow(difficulty.clamp(1.0, 10.0), -w[12]) *
        (pow(sSafe + 1.0, w[13]) - 1.0) *
        exp(w[14] * (1.0 - retrievabilityValue));
    return sf.clamp(0.1, sSafe);
  }

  /// Convertit un ancien `ease` SM-2 (1.3..3.0) vers la difficulté FSRS (1.0..10.0).
  static double easeToDifficulty(double ease) {
    final clamped = ease.clamp(1.3, 3.0);
    return (3.0 - clamped) / (3.0 - 1.3) * 8.0 + 1.5;
  }

  /// Maintient `ease` synchronisé à partir de `difficulty` FSRS (pour compatibilité Isar).
  static double difficultyToEase(double difficulty) {
    final d = difficulty.clamp(1.0, 10.0);
    return (3.0 - ((d - 1.5) / 8.0) * 1.7).clamp(1.3, 3.0);
  }

  /// Calcule la prochaine révision FSRS-4.5 en jours uniquement.
  /// Ratings : 1 = À revoir, 2 = Trop dur, 3 = Je sais, 4 = Trop facile.
  static FsrsResult calculateNextReview({
    required int reps,
    required double interval,
    required double ease,
    required int rating,
    double? stability,
    double? difficulty,
    int lapses = 0,
    DateTime? lastReviewed,
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
    List<double>? weights,
    DateTime? referenceTime,
  }) {
    final w = normalizeWeights(weights);
    final g = rating.clamp(1, 4);
    final now = referenceTime ?? DateTime.now();
    final today = _midnight(now);
    final maxDays = max(1, maxIntervalDays);
    final safeRetention = desiredRetention.clamp(0.70, 0.99);

    late double nextS;
    late double nextD;
    int nextLapses = lapses;
    late double nextInterval;
    late DateTime nextDueDate;

    if (reps == 0 && (stability == null || stability <= 0.0)) {
      // Première révision absolue de la carte
      nextS = initialStability(g, weights: w);
      nextD = initialDifficulty(g, weights: w);
      if (g == 1) {
        nextLapses += 1;
        nextInterval = 0.0;
        nextDueDate = today;
      } else {
        final days = nextIntervalDays(
          stability: nextS,
          desiredRetention: safeRetention,
          maxIntervalDays: maxDays,
        );
        nextInterval = days.toDouble();
        nextDueDate = DateTime(today.year, today.month, today.day + days);
      }
    } else {
      // Révision d'une carte existante (hydratation si legacy sans stability)
      final currentS = (stability != null && stability > 0.0)
          ? stability
          : max(0.5, interval);
      final currentD = (difficulty != null && difficulty >= 1.0 && difficulty <= 10.0 && (stability != null && stability > 0.0))
          ? difficulty
          : easeToDifficulty(ease);

      final lastDay = lastReviewed != null ? _midnight(lastReviewed) : null;
      final elapsedDays = lastDay != null
          ? max(0, today.difference(lastDay).inDays).toDouble()
          : max(1.0, interval);

      final r = retrievability(elapsedDays: elapsedDays, stability: currentS);
      nextD = nextDifficulty(currentD, g, weights: w);

      if (g == 1) {
        nextLapses += 1;
        nextS = nextForgetStability(
          difficulty: nextD,
          stability: currentS,
          retrievabilityValue: r,
          weights: w,
        );
        nextInterval = 0.0;
        nextDueDate = today;
      } else {
        if (elapsedDays == 0) {
          // Révision dans la même journée (ex: ré-essai après "À revoir")
          if (g == 2) {
            nextS = max(0.4, currentS * 0.95);
          } else if (g == 3) {
            nextS = max(0.8, currentS * 1.15);
          } else {
            nextS = max(1.5, currentS * 1.65);
          }
        } else {
          nextS = nextRecallStability(
            difficulty: nextD,
            stability: currentS,
            retrievabilityValue: r,
            grade: g,
            weights: w,
          );
        }

        final days = nextIntervalDays(
          stability: nextS,
          desiredRetention: safeRetention,
          maxIntervalDays: maxDays,
        );
        nextInterval = days.toDouble();
        nextDueDate = DateTime(today.year, today.month, today.day + days);
      }
    }

    return FsrsResult(
      reps: reps + 1,
      interval: nextInterval,
      ease: difficultyToEase(nextD),
      stability: nextS,
      difficulty: nextD,
      lapses: nextLapses,
      dueDate: nextDueDate,
    );
  }

  /// Calcule les aperçus en jours pour les 4 notes (1..4) d'une carte donnée.
  static Map<int, int> previewIntervals(
    Flashcard card, {
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
    List<double>? weights,
    DateTime? referenceTime,
  }) {
    final now = referenceTime ?? DateTime.now();
    final map = <int, int>{};
    for (int g = 1; g <= 4; g++) {
      final res = calculateNextReview(
        reps: card.reps,
        interval: card.interval,
        ease: card.ease,
        stability: card.hasFsrsState ? card.stability : null,
        difficulty: card.hasFsrsState ? card.difficulty : null,
        lapses: card.lapses,
        lastReviewed: card.lastReviewed,
        rating: g,
        desiredRetention: desiredRetention,
        maxIntervalDays: maxIntervalDays,
        weights: weights,
        referenceTime: now,
      );
      map[g] = res.interval.round();
    }
    return map;
  }

  /// Hydrate les métriques FSRS (S, D, lapses) sur une carte Long Terme existante
  /// sans modifier son intervalle ni sa `dueDate`.
  static FsrsState initializeFsrsFromLegacyLongTerm(Flashcard card) {
    if (card.reps == 0 && card.interval <= 0.0) {
      card.stability = 0.0;
      card.difficulty = 5.0;
      card.lapses = card.failTimestamps.length;
    } else {
      card.stability = card.stability > 0.0 ? card.stability : max(0.5, card.interval);
      card.difficulty = easeToDifficulty(card.ease);
      card.lapses = max(card.lapses, card.failTimestamps.length);
    }
    return FsrsState(
      stability: card.stability,
      difficulty: card.difficulty,
      lapses: card.lapses,
    );
  }

  /// Convertit proprement une carte qui était dans un paquet "Mode Colles (minutes)"
  /// vers le mode FSRS en jours uniquement, sans perdre son avancement.
  static void migrateLegacyMinutesCard(
    Flashcard card, {
    DateTime? referenceTime,
  }) {
    final now = referenceTime ?? DateTime.now();
    if (card.reps == 0) {
      card.interval = 0.0;
      card.stability = 0.0;
      card.difficulty = 5.0;
      card.dueDate = _midnight(now);
      return;
    }

    // Ancien intervalle stocké en minutes -> conversion en jours (min 1 jour si déjà revue)
    final double convertedDays = (card.interval / 1440.0).round().clamp(1, 365).toDouble();
    card.interval = convertedDays;
    card.stability = max(0.5, convertedDays);
    card.difficulty = easeToDifficulty(card.ease);
    card.lapses = max(card.lapses, card.failTimestamps.length);
    card.dueDate = _midnight(card.dueDate);
  }

  /// Rétention instantanée estimée d'une carte à `referenceTime`.
  static double cardRetrievability(Flashcard card, {DateTime? referenceTime}) {
    if (card.reps == 0) return 0.0;
    final s = card.stability > 0.0 ? card.stability : max(0.5, card.interval);
    final now = referenceTime ?? DateTime.now();
    final today = _midnight(now);
    final last = card.lastReviewed != null ? _midnight(card.lastReviewed!) : today;
    final elapsed = max(0, today.difference(last).inDays).toDouble();
    return retrievability(elapsedDays: elapsed, stability: s);
  }

  /// Seuil critique pour déclencher une notification : max(2, 20% du deck arrondi).
  static int calculateCriticalThreshold(int totalCards) {
    if (totalCards <= 0) return 2;
    final dynamicThreshold = (totalCards * 0.20).ceil();
    return max(2, dynamicThreshold);
  }

  /// Trouve le premier jour calendaire où le nombre cumulé de cartes à réviser
  /// atteint le seuil critique (utilisé par le système de notifications).
  static DateTime? findCriticalDueDate(List<Flashcard> cards, {DateTime? now}) {
    if (cards.isEmpty) return null;
    final threshold = calculateCriticalThreshold(cards.length);
    if (cards.length < threshold) return null;

    final ref = now ?? DateTime.now();
    final today = _midnight(ref);

    final sorted = List<Flashcard>.from(cards)
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    final triggerCard = sorted[threshold - 1];
    final triggerDay = _midnight(triggerCard.dueDate);
    return triggerDay.isBefore(today) ? today : triggerDay;
  }
}
