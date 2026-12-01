import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/review_log.dart';
import 'fsrs_service.dart';

enum FsrsOptimizationStatus {
  optimized,
  alreadyOptimal,
  insufficientData,
}

class FsrsEvaluation {
  final double logLoss;
  final double rmse;
  final int sampleCount;

  const FsrsEvaluation({
    required this.logLoss,
    required this.rmse,
    required this.sampleCount,
  });
}

class FsrsOptimizationOutcome {
  final FsrsOptimizationStatus status;
  final FsrsOptimizationReport? report;
  final int totalReviews;
  final int multiDayTransitions;

  const FsrsOptimizationOutcome({
    required this.status,
    required this.report,
    required this.totalReviews,
    required this.multiDayTransitions,
  });
}

class _CardTrace {
  final List<int> ratings;
  final List<double> elapsedDays;

  const _CardTrace(this.ratings, this.elapsedDays);
}

/// Optimiseur FSRS-4.5 100 % pur Dart inspiré de `fsrs-rs` (Anki).
/// Minimise la Log-Loss (entropie croisée binaire) par Adam + Cosine Annealing
/// avec régularisation L2 vers `FsrsService.defaultWeights` et garde-fou strict.
class FsrsOptimizerService {
  static const int minTotalReviews = 50;
  static const int minMultiDayTransitions = 20;

  static const List<double> minBounds = [
    0.05, // w0
    0.10, // w1
    0.20, // w2
    0.50, // w3
    1.00, // w4
    0.05, // w5
    0.05, // w6
    0.00, // w7
    0.00, // w8
    0.00, // w9
    0.05, // w10
    0.10, // w11
    0.01, // w12
    0.01, // w13
    0.01, // w14
    0.05, // w15
    1.00, // w16
  ];

  static const List<double> maxBounds = [
    20.0, // w0
    30.0, // w1
    60.0, // w2
    120.0, // w3
    10.0, // w4
    4.00, // w5
    4.00, // w6
    0.50, // w7
    4.00, // w8
    0.80, // w9
    3.00, // w10
    5.00, // w11
    1.00, // w12
    1.00, // w13
    4.00, // w14
    1.00, // w15
    6.00, // w16
  ];

  static const List<double> _priorScales = [
    0.5, 1.5, 4.0, 15.0,
    2.5, 0.5, 1.0, 0.05,
    1.0, 0.2, 1.0, 1.5,
    0.2, 0.3, 1.5, 0.3, 2.0,
  ];

  static List<_CardTrace> _buildTraces(List<ReviewLogEntry> logs) {
    final grouped = <String, List<ReviewLogEntry>>{};
    for (final log in logs) {
      grouped.putIfAbsent(log.cardKey, () => []).add(log);
    }

    final traces = <_CardTrace>[];
    for (final list in grouped.values) {
      if (list.isEmpty) continue;
      list.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
      final ratings = <int>[];
      final elapsed = <double>[];
      for (final item in list) {
        ratings.add(item.rating.clamp(1, 4));
        elapsed.add(item.elapsedDays < 0.0 ? 0.0 : item.elapsedDays);
      }
      traces.add(_CardTrace(ratings, elapsed));
    }
    return traces;
  }

  /// Compte les transitions inter-jours exploitables (`elapsedDays >= 1.0` après la 1re révision).
  static int countMultiDayTransitions(List<ReviewLogEntry> logs) {
    if (logs.length < 2) return 0;
    final traces = _buildTraces(logs);
    int count = 0;
    for (final tr in traces) {
      for (int i = 1; i < tr.ratings.length; i++) {
        if (tr.elapsedDays[i] >= 1.0) {
          count++;
        }
      }
    }
    return count;
  }

  static FsrsEvaluation _evaluateTraces(
    List<_CardTrace> traces,
    List<double> weights,
  ) {
    double totalLoss = 0.0;
    int samples = 0;

    const int numBins = 10;
    final binPredSum = List<double>.filled(numBins, 0.0);
    final binTrueSum = List<double>.filled(numBins, 0.0);
    final binCount = List<int>.filled(numBins, 0);

    for (final tr in traces) {
      double s = FsrsService.initialStability(tr.ratings[0], weights: weights);
      double d = FsrsService.initialDifficulty(tr.ratings[0], weights: weights);

      for (int i = 1; i < tr.ratings.length; i++) {
        final grade = tr.ratings[i];
        final dt = tr.elapsedDays[i];

        if (dt >= 1.0) {
          final predR = FsrsService.retrievability(
            elapsedDays: dt,
            stability: s,
          ).clamp(1e-6, 1.0 - 1e-6);
          final y = grade == 1 ? 0.0 : 1.0;

          totalLoss -= y * log(predR) + (1.0 - y) * log(1.0 - predR);
          samples++;

          final binIdx = (predR * numBins).floor().clamp(0, numBins - 1);
          binPredSum[binIdx] += predR;
          binTrueSum[binIdx] += y;
          binCount[binIdx] += 1;

          d = FsrsService.nextDifficulty(d, grade, weights: weights);
          if (grade == 1) {
            s = FsrsService.nextForgetStability(
              difficulty: d,
              stability: s,
              retrievabilityValue: predR,
              weights: weights,
            );
          } else {
            s = FsrsService.nextRecallStability(
              difficulty: d,
              stability: s,
              retrievabilityValue: predR,
              grade: grade,
              weights: weights,
            );
          }
        } else {
          // Révision le même jour : met à jour D/S sans alourdir la calibration multi-jours
          d = FsrsService.nextDifficulty(d, grade, weights: weights);
          if (grade == 1) {
            s = FsrsService.nextForgetStability(
              difficulty: d,
              stability: s,
              retrievabilityValue: 1.0,
              weights: weights,
            );
          } else if (grade == 2) {
            s = max(0.4, s * 0.95);
          } else if (grade == 3) {
            s = max(0.8, s * 1.15);
          } else {
            s = max(1.5, s * 1.65);
          }
        }
      }
    }

    if (samples == 0) {
      return const FsrsEvaluation(logLoss: 0.0, rmse: 0.0, sampleCount: 0);
    }

    double weightedSqErr = 0.0;
    for (int b = 0; b < numBins; b++) {
      final n = binCount[b];
      if (n == 0) continue;
      final meanPred = binPredSum[b] / n;
      final meanTrue = binTrueSum[b] / n;
      final diff = meanPred - meanTrue;
      weightedSqErr += n * diff * diff;
    }

    return FsrsEvaluation(
      logLoss: totalLoss / samples,
      rmse: sqrt(weightedSqErr / samples),
      sampleCount: samples,
    );
  }

  /// Évalue la Log-Loss et la RMSE calibrée d'un jeu de poids sur un historique.
  static FsrsEvaluation evaluate(
    List<ReviewLogEntry> logs,
    List<double> weights,
  ) {
    final normalized = FsrsService.normalizeWeights(weights);
    final traces = _buildTraces(logs);
    return _evaluateTraces(traces, normalized);
  }

  static void _projectWeights(List<double> w) {
    for (int i = 0; i < 17; i++) {
      if (!w[i].isFinite) {
        w[i] = FsrsService.defaultWeights[i];
      }
      w[i] = w[i].clamp(minBounds[i], maxBounds[i]);
    }
    // Garantir la monotonie S0(Again) <= S0(Hard) <= S0(Good) <= S0(Easy)
    for (int i = 1; i <= 3; i++) {
      if (w[i] < w[i - 1]) {
        w[i] = w[i - 1].clamp(minBounds[i], maxBounds[i]);
      }
    }
  }

  static double _regularizedObjective(
    List<_CardTrace> traces,
    List<double> w,
    double regWeight,
  ) {
    final ev = _evaluateTraces(traces, w);
    double reg = 0.0;
    for (int i = 0; i < 17; i++) {
      final diff = (w[i] - FsrsService.defaultWeights[i]) / _priorScales[i];
      reg += diff * diff;
    }
    return ev.logLoss + regWeight * reg;
  }

  /// Optimise les 17 poids FSRS-4.5 à partir des logs fournis.
  static FsrsOptimizationOutcome optimize(
    List<ReviewLogEntry> logs, {
    List<double>? currentWeights,
    DateTime? now,
  }) {
    final totalReviews = logs.length;
    final traces = _buildTraces(logs);

    int multiDay = 0;
    for (final tr in traces) {
      for (int i = 1; i < tr.ratings.length; i++) {
        if (tr.elapsedDays[i] >= 1.0) multiDay++;
      }
    }

    if (totalReviews < minTotalReviews || multiDay < minMultiDayTransitions) {
      return FsrsOptimizationOutcome(
        status: FsrsOptimizationStatus.insufficientData,
        report: null,
        totalReviews: totalReviews,
        multiDayTransitions: multiDay,
      );
    }

    final refNow = now ?? DateTime.now();
    final baselineW = List<double>.from(
      FsrsService.normalizeWeights(currentWeights),
    );
    _projectWeights(baselineW);

    final baselineEval = _evaluateTraces(traces, baselineW);
    final defaultEval = _evaluateTraces(traces, FsrsService.defaultWeights);

    final regWeight = 0.025 / max(1.0, multiDay / 80.0);

    // Démarrer depuis le meilleur des deux points (poids actuels vs défauts)
    final startW = defaultEval.logLoss < baselineEval.logLoss
        ? List<double>.from(FsrsService.defaultWeights)
        : List<double>.from(baselineW);

    final w = List<double>.from(startW);
    var bestW = List<double>.from(baselineW);
    var bestEval = baselineEval;
    if (defaultEval.logLoss < bestEval.logLoss) {
      bestW = List<double>.from(FsrsService.defaultWeights);
      bestEval = defaultEval;
    }

    // Adam + Cosine Annealing
    const int epochs = 65;
    const double baseLr = 0.05;
    const double beta1 = 0.9;
    const double beta2 = 0.999;
    const double adamEps = 1e-8;

    final m = List<double>.filled(17, 0.0);
    final v = List<double>.filled(17, 0.0);
    final grad = List<double>.filled(17, 0.0);
    final probe = List<double>.from(w);

    for (int epoch = 1; epoch <= epochs; epoch++) {
      for (int i = 0; i < 17; i++) {
        final h = max(1e-4, 2e-3 * _priorScales[i]);
        final oldVal = probe[i];

        probe[i] = (oldVal + h).clamp(minBounds[i], maxBounds[i]);
        final fPlus = _regularizedObjective(traces, probe, regWeight);

        probe[i] = (oldVal - h).clamp(minBounds[i], maxBounds[i]);
        final fMinus = _regularizedObjective(traces, probe, regWeight);

        probe[i] = oldVal;
        final span = ((oldVal + h).clamp(minBounds[i], maxBounds[i])) -
            ((oldVal - h).clamp(minBounds[i], maxBounds[i]));
        grad[i] = span > 1e-9 ? (fPlus - fMinus) / span : 0.0;
      }

      final cosineFactor = 0.5 * (1.0 + cos(pi * epoch / epochs));
      final lr = baseLr * (0.1 + 0.9 * cosineFactor);

      for (int i = 0; i < 17; i++) {
        final gScaled = grad[i] * _priorScales[i];
        m[i] = beta1 * m[i] + (1.0 - beta1) * gScaled;
        v[i] = beta2 * v[i] + (1.0 - beta2) * gScaled * gScaled;

        final mHat = m[i] / (1.0 - pow(beta1, epoch));
        final vHat = v[i] / (1.0 - pow(beta2, epoch));
        final step = lr * mHat / (sqrt(vHat) + adamEps);

        w[i] -= step * _priorScales[i];
      }
      _projectWeights(w);
      for (int i = 0; i < 17; i++) {
        probe[i] = w[i];
      }

      final candidateEval = _evaluateTraces(traces, w);
      if (candidateEval.logLoss.isFinite &&
          candidateEval.logLoss < bestEval.logLoss) {
        bestEval = candidateEval;
        bestW = List<double>.from(w);
      }
    }

    // Garde-fou strict d'acceptation
    final improved = bestW.every((x) => x.isFinite) &&
        bestEval.logLoss < baselineEval.logLoss - 1e-4;

    if (!improved) {
      return FsrsOptimizationOutcome(
        status: FsrsOptimizationStatus.alreadyOptimal,
        report: FsrsOptimizationReport(
          ranAt: refNow,
          totalReviewsAnalyzed: totalReviews,
          multiDayTransitions: multiDay,
          logLossBefore: baselineEval.logLoss,
          logLossAfter: baselineEval.logLoss,
          rmseBefore: baselineEval.rmse,
          rmseAfter: baselineEval.rmse,
          improved: false,
          weights: List<double>.unmodifiable(baselineW),
        ),
        totalReviews: totalReviews,
        multiDayTransitions: multiDay,
      );
    }

    final roundedW = bestW
        .map((val) => double.parse(val.toStringAsFixed(5)))
        .toList(growable: false);

    return FsrsOptimizationOutcome(
      status: FsrsOptimizationStatus.optimized,
      report: FsrsOptimizationReport(
        ranAt: refNow,
        totalReviewsAnalyzed: totalReviews,
        multiDayTransitions: multiDay,
        logLossBefore: baselineEval.logLoss,
        logLossAfter: bestEval.logLoss,
        rmseBefore: baselineEval.rmse,
        rmseAfter: bestEval.rmse,
        improved: true,
        weights: List<double>.unmodifiable(roundedW),
      ),
      totalReviews: totalReviews,
      multiDayTransitions: multiDay,
    );
  }

  /// Exécute l'optimisation dans un Isolate séparé via `compute` (non bloquant pour l'UI).
  static Future<FsrsOptimizationOutcome> optimizeInBackground(
    List<ReviewLogEntry> logs, {
    List<double>? currentWeights,
    DateTime? now,
  }) async {
    final payload = <String, dynamic>{
      'logs': logs.map((e) => e.toJson()).toList(growable: false),
      'weights': currentWeights?.toList(growable: false),
      'nowMs': (now ?? DateTime.now()).millisecondsSinceEpoch,
    };
    final resultMap = await compute(_optimizeIsolateEntry, payload);
    final statusIdx = (resultMap['status'] as num).toInt();
    final status = FsrsOptimizationStatus.values[statusIdx];
    final rawReport = resultMap['report'];
    return FsrsOptimizationOutcome(
      status: status,
      report: rawReport != null ? FsrsOptimizationReport.fromJson(rawReport) : null,
      totalReviews: (resultMap['totalReviews'] as num).toInt(),
      multiDayTransitions: (resultMap['multiDayTransitions'] as num).toInt(),
    );
  }
}

Map<String, dynamic> _optimizeIsolateEntry(Map<String, dynamic> payload) {
  final rawLogs = payload['logs'] as List<dynamic>;
  final logs = <ReviewLogEntry>[];
  for (final item in rawLogs) {
    final parsed = ReviewLogEntry.fromJson(item);
    if (parsed != null) logs.add(parsed);
  }
  final rawWeights = payload['weights'] as List<dynamic>?;
  final weights = rawWeights?.map((e) => (e as num).toDouble()).toList();
  final nowMs = payload['nowMs'] as int?;

  final outcome = FsrsOptimizerService.optimize(
    logs,
    currentWeights: weights,
    now: nowMs != null ? DateTime.fromMillisecondsSinceEpoch(nowMs) : null,
  );

  return {
    'status': outcome.status.index,
    'report': outcome.report?.toJson(),
    'totalReviews': outcome.totalReviews,
    'multiDayTransitions': outcome.multiDayTransitions,
  };
}
