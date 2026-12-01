import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_log.dart';
import 'package:learn_flashcards/services/fsrs_optimizer_service.dart';
import 'package:learn_flashcards/services/fsrs_service.dart';

List<ReviewLogEntry> _generateSyntheticLearnerLogs({
  required List<double> trueWeights,
  int cardCount = 45,
  int reviewsPerCard = 4,
  int seed = 42,
}) {
  final rng = Random(seed);
  final logs = <ReviewLogEntry>[];
  final baseTime = DateTime.utc(2026, 9, 1, 12, 0);

  for (int c = 0; c < cardCount; c++) {
    final cardKey = 'eco::card_$c';
    var currentTime = baseTime.add(Duration(hours: c));
    double s = 0.0;
    double d = 5.0;

    for (int step = 0; step < reviewsPerCard; step++) {
      final double elapsed = step == 0 ? 0.0 : (1 + rng.nextInt(8) * (step + 1)).toDouble();
      if (step > 0) {
        currentTime = currentTime.add(Duration(days: elapsed.round()));
      }

      int rating;
      if (step == 0) {
        rating = 3; // Première révision Good
        s = FsrsService.initialStability(rating, weights: trueWeights);
        d = FsrsService.initialDifficulty(rating, weights: trueWeights);
      } else {
        final trueR = FsrsService.retrievability(elapsedDays: elapsed, stability: s);
        final recalled = rng.nextDouble() < trueR;
        if (!recalled) {
          rating = 1;
          d = FsrsService.nextDifficulty(d, rating, weights: trueWeights);
          s = FsrsService.nextForgetStability(
            difficulty: d,
            stability: s,
            retrievabilityValue: trueR,
            weights: trueWeights,
          );
        } else {
          rating = rng.nextDouble() < 0.25 ? 4 : 3;
          d = FsrsService.nextDifficulty(d, rating, weights: trueWeights);
          s = FsrsService.nextRecallStability(
            difficulty: d,
            stability: s,
            retrievabilityValue: trueR,
            grade: rating,
            weights: trueWeights,
          );
        }
      }

      logs.add(ReviewLogEntry(
        cardKey: cardKey,
        timestampMs: currentTime.millisecondsSinceEpoch,
        rating: rating,
        elapsedDays: elapsed,
        prevReps: step,
        source: 'review',
      ));
    }
  }

  return logs;
}

void main() {
  group('FsrsService - Poids personnalisés & normalisation', () {
    test('calculateNextReview et previewIntervals utilisent les poids optimisés quand fournis', () {
      final now = DateTime(2026, 12, 1, 12, 0);
      final customWeights = List<double>.from(FsrsService.defaultWeights);
      customWeights[2] = 9.0; // S0(Good) plus long (9j au lieu de 3.173j)

      final resDefault = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 3,
        referenceTime: now,
      );
      final resCustom = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 3,
        weights: customWeights,
        referenceTime: now,
      );

      expect(resDefault.interval, 3.0);
      expect(resCustom.interval, 9.0);

      final card = Flashcard()
        ..front = 'Q'
        ..back = 'A'
        ..reps = 0;
      final previews = FsrsService.previewIntervals(
        card,
        weights: customWeights,
        referenceTime: now,
      );
      expect(previews[3], 9);
    });

    test('normalizeWeights retombe sur defaultWeights si longueur invalide ou NaN', () {
      expect(FsrsService.normalizeWeights(null), FsrsService.defaultWeights);
      expect(FsrsService.normalizeWeights([1.0, 2.0]), FsrsService.defaultWeights);
      final broken = List<double>.from(FsrsService.defaultWeights);
      broken[5] = double.nan;
      expect(FsrsService.normalizeWeights(broken), FsrsService.defaultWeights);
    });
  });

  group('FsrsOptimizerService - Auto-optimisation FSRS-4.5 (style Anki)', () {
    test('Refuse proprement en dessous des seuils (< 50 révisions ou < 20 transitions multi-jours)', () {
      final fewLogs = List<ReviewLogEntry>.generate(
        35,
        (i) => ReviewLogEntry(
          cardKey: 'deck::c$i',
          timestampMs: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch + i * 1000,
          rating: 3,
          elapsedDays: 2.0,
          prevReps: 1,
        ),
      );

      final res = FsrsOptimizerService.optimize(fewLogs);
      expect(res.status, FsrsOptimizationStatus.insufficientData);
      expect(res.report, isNull);
    });

    test('Optimise les 17 poids et réduit réellement la Log-Loss sur un apprenant différent de la moyenne', () {
      // Apprenant à oubli beaucoup plus rapide que la moyenne (stabilité initiale plus faible)
      final fastForgetterWeights = List<double>.from(FsrsService.defaultWeights);
      fastForgetterWeights[0] = 0.15;
      fastForgetterWeights[1] = 0.45;
      fastForgetterWeights[2] = 0.95;
      fastForgetterWeights[3] = 3.2;
      fastForgetterWeights[8] = 0.7;

      final logs = _generateSyntheticLearnerLogs(
        trueWeights: fastForgetterWeights,
        cardCount: 55,
        reviewsPerCard: 4,
        seed: 7,
      );

      final outcome = FsrsOptimizerService.optimize(
        logs,
        currentWeights: FsrsService.defaultWeights,
        now: DateTime(2026, 12, 6, 10, 0),
      );

      expect(outcome.status, FsrsOptimizationStatus.optimized);
      final report = outcome.report!;
      expect(report.improved, isTrue);
      expect(report.logLossAfter, lessThan(report.logLossBefore));
      expect(report.weights.length, 17);
      for (int i = 0; i < 17; i++) {
        expect(report.weights[i].isFinite, isTrue);
        expect(
          report.weights[i],
          inInclusiveRange(
            FsrsOptimizerService.minBounds[i],
            FsrsOptimizerService.maxBounds[i],
          ),
        );
      }
      // Monotonie w[0] <= w[1] <= w[2] <= w[3]
      expect(report.weights[0], lessThanOrEqualTo(report.weights[1]));
      expect(report.weights[1], lessThanOrEqualTo(report.weights[2]));
      expect(report.weights[2], lessThanOrEqualTo(report.weights[3]));
    });

    test('Garde-fou d\'acceptation : ne dégrade jamais la Log-Loss', () {
      final logs = _generateSyntheticLearnerLogs(
        trueWeights: FsrsService.defaultWeights,
        cardCount: 40,
        reviewsPerCard: 4,
        seed: 99,
      );

      final outcome = FsrsOptimizerService.optimize(
        logs,
        currentWeights: FsrsService.defaultWeights,
      );

      expect(outcome.status, isNot(FsrsOptimizationStatus.insufficientData));
      final report = outcome.report!;
      expect(report.logLossAfter, lessThanOrEqualTo(report.logLossBefore));
    });
  });
}
