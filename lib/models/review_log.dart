/// Entrée immuable du journal de révisions utilisée par l'auto-optimiseur FSRS-4.5.
class ReviewLogEntry {
  final String cardKey; // '<deckNameLower>::<frontTrim>'
  final int timestampMs; // UTC epoch milliseconds
  final int rating; // 1..4 (À revoir, Trop dur, Je sais, Trop facile)
  final double elapsedDays; // Jours calendaires écoulés depuis la dernière révision
  final int prevReps; // Nombre de répétitions avant cette révision
  final String source; // 'review', 'qcm', 'boss', 'time_attack'

  const ReviewLogEntry({
    required this.cardKey,
    required this.timestampMs,
    required this.rating,
    required this.elapsedDays,
    required this.prevReps,
    this.source = 'review',
  });

  String get dedupKey => '$cardKey|$timestampMs|$rating';

  Map<String, dynamic> toJson() => {
        'c': cardKey,
        't': timestampMs,
        'r': rating,
        'e': elapsedDays,
        'p': prevReps,
        's': source,
      };

  static ReviewLogEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final c = raw['c']?.toString().trim();
    final t = (raw['t'] as num?)?.toInt();
    final r = (raw['r'] as num?)?.toInt();
    if (c == null || c.isEmpty || t == null || r == null) return null;
    final e = (raw['e'] as num?)?.toDouble() ?? 0.0;
    final p = (raw['p'] as num?)?.toInt() ?? 0;
    final s = raw['s']?.toString() ?? 'review';
    return ReviewLogEntry(
      cardKey: c,
      timestampMs: t,
      rating: r.clamp(1, 4),
      elapsedDays: e < 0.0 ? 0.0 : e,
      prevReps: p < 0 ? 0 : p,
      source: s.isEmpty ? 'review' : s,
    );
  }
}

/// Rapport d'une exécution d'auto-optimisation FSRS-4.5 (style Anki).
class FsrsOptimizationReport {
  final DateTime ranAt;
  final int totalReviewsAnalyzed;
  final int multiDayTransitions;
  final double logLossBefore;
  final double logLossAfter;
  final double rmseBefore;
  final double rmseAfter;
  final bool improved;
  final List<double> weights;

  const FsrsOptimizationReport({
    required this.ranAt,
    required this.totalReviewsAnalyzed,
    required this.multiDayTransitions,
    required this.logLossBefore,
    required this.logLossAfter,
    required this.rmseBefore,
    required this.rmseAfter,
    required this.improved,
    required this.weights,
  });

  Map<String, dynamic> toJson() => {
        'ranAt': ranAt.toIso8601String(),
        'totalReviewsAnalyzed': totalReviewsAnalyzed,
        'multiDayTransitions': multiDayTransitions,
        'logLossBefore': logLossBefore,
        'logLossAfter': logLossAfter,
        'rmseBefore': rmseBefore,
        'rmseAfter': rmseAfter,
        'improved': improved,
        'weights': weights,
      };

  static FsrsOptimizationReport? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final ranAtStr = raw['ranAt']?.toString();
    final ranAt = ranAtStr != null ? DateTime.tryParse(ranAtStr) : null;
    final rawWeights = raw['weights'];
    if (ranAt == null || rawWeights is! List || rawWeights.length != 17) {
      return null;
    }
    final weights = <double>[];
    for (final v in rawWeights) {
      if (v is! num || !v.toDouble().isFinite) return null;
      weights.add(v.toDouble());
    }
    return FsrsOptimizationReport(
      ranAt: ranAt,
      totalReviewsAnalyzed: (raw['totalReviewsAnalyzed'] as num?)?.toInt() ?? 0,
      multiDayTransitions: (raw['multiDayTransitions'] as num?)?.toInt() ?? 0,
      logLossBefore: (raw['logLossBefore'] as num?)?.toDouble() ?? 0.0,
      logLossAfter: (raw['logLossAfter'] as num?)?.toDouble() ?? 0.0,
      rmseBefore: (raw['rmseBefore'] as num?)?.toDouble() ?? 0.0,
      rmseAfter: (raw['rmseAfter'] as num?)?.toDouble() ?? 0.0,
      improved: raw['improved'] as bool? ?? false,
      weights: List<double>.unmodifiable(weights),
    );
  }
}
