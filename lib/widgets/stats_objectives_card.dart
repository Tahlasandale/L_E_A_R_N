import 'package:flutter/material.dart';
import '../theme/catppuccin.dart';

class ObjectiveProgress {
  final int unlockedCount;
  final int totalTiers;
  final int nextTarget;
  final bool isMaxed;
  final double progressRatio;

  const ObjectiveProgress({
    required this.unlockedCount,
    required this.totalTiers,
    required this.nextTarget,
    required this.isMaxed,
    required this.progressRatio,
  });

  static ObjectiveProgress compute({
    required int currentValue,
    required List<int> tiers,
  }) {
    if (tiers.isEmpty) {
      return const ObjectiveProgress(
        unlockedCount: 0,
        totalTiers: 0,
        nextTarget: 0,
        isMaxed: true,
        progressRatio: 1.0,
      );
    }

    int unlocked = 0;
    for (final t in tiers) {
      if (currentValue >= t) {
        unlocked++;
      } else {
        break;
      }
    }

    final isMaxed = unlocked >= tiers.length;
    final nextTarget = isMaxed ? tiers.last : tiers[unlocked];
    final prevTarget = unlocked == 0 ? 0 : tiers[unlocked - 1];
    final double ratio;
    if (isMaxed) {
      ratio = 1.0;
    } else {
      final span = (nextTarget - prevTarget).clamp(1, nextTarget);
      ratio = ((currentValue - prevTarget) / span).clamp(0.0, 1.0);
    }

    return ObjectiveProgress(
      unlockedCount: unlocked,
      totalTiers: tiers.length,
      nextTarget: nextTarget,
      isMaxed: isMaxed,
      progressRatio: ratio,
    );
  }
}

class _ObjectiveSpec {
  final String emoji;
  final String title;
  final int currentValue;
  final List<int> tiers;
  final Color color;
  final String prefix;
  final String suffix;

  const _ObjectiveSpec({
    required this.emoji,
    required this.title,
    required this.currentValue,
    required this.tiers,
    required this.color,
    this.prefix = '',
    this.suffix = '',
  });
}

class StatsObjectivesCard extends StatelessWidget {
  final int bestStreak;
  final int totalReviews;
  final int knownCards;
  final int bestQcmStreak;
  final int bestTimeAttackScore;

  const StatsObjectivesCard({
    super.key,
    required this.bestStreak,
    required this.totalReviews,
    required this.knownCards,
    required this.bestQcmStreak,
    required this.bestTimeAttackScore,
  });

  static const List<int> streakTiers = [3, 7, 14, 30, 60, 100, 365];
  static const List<int> reviewsTiers = [50, 250, 1000, 5000, 10000];
  static const List<int> knownTiers = [25, 100, 500, 1000, 2500];
  static const List<int> qcmTiers = [5, 15, 30, 50, 100];
  static const List<int> timeAttackTiers = [10, 25, 50, 100];

  @override
  Widget build(BuildContext context) {
    final specs = [
      _ObjectiveSpec(
        emoji: '🔥',
        title: 'Série (record)',
        currentValue: bestStreak,
        tiers: streakTiers,
        color: Catppuccin.peach,
        suffix: ' j',
      ),
      _ObjectiveSpec(
        emoji: '📚',
        title: 'Révisions totales',
        currentValue: totalReviews,
        tiers: reviewsTiers,
        color: Catppuccin.blue,
      ),
      _ObjectiveSpec(
        emoji: '✅',
        title: 'Cartes maîtrisées',
        currentValue: knownCards,
        tiers: knownTiers,
        color: Catppuccin.green,
      ),
      _ObjectiveSpec(
        emoji: '⚡',
        title: 'Meilleure série QCM',
        currentValue: bestQcmStreak,
        tiers: qcmTiers,
        color: Catppuccin.sky,
        prefix: '×',
      ),
      _ObjectiveSpec(
        emoji: '⏱️',
        title: 'Record Time Attack',
        currentValue: bestTimeAttackScore,
        tiers: timeAttackTiers,
        color: Catppuccin.mauve,
        suffix: ' pts',
      ),
    ];

    int totalUnlocked = 0;
    int totalTiers = 0;
    final computed = specs.map((s) {
      final p = ObjectiveProgress.compute(
        currentValue: s.currentValue,
        tiers: s.tiers,
      );
      totalUnlocked += p.unlockedCount;
      totalTiers += p.totalTiers;
      return (spec: s, progress: p);
    }).toList();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Catppuccin.mantle,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Catppuccin.surface0, width: 2.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🏆', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Objectifs progressifs',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: Catppuccin.text,
                  ),
                ),
              ),
              Text(
                '$totalUnlocked / $totalTiers paliers',
                style: const TextStyle(
                  color: Catppuccin.yellow,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < computed.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildObjectiveRow(computed[i].spec, computed[i].progress),
          ],
        ],
      ),
    );
  }

  Widget _buildObjectiveRow(_ObjectiveSpec spec, ObjectiveProgress progress) {
    final valueLabel = '${spec.prefix}${spec.currentValue}${spec.suffix}';
    final targetLabel = '${spec.prefix}${progress.nextTarget}${spec.suffix}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(spec.emoji, style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                spec.title,
                style: const TextStyle(
                  color: Catppuccin.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              progress.isMaxed
                  ? '$valueLabel • Max ✨'
                  : '$valueLabel / $targetLabel',
              style: TextStyle(
                color: spec.color,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress.progressRatio,
            minHeight: 7,
            backgroundColor: Catppuccin.surface0,
            valueColor: AlwaysStoppedAnimation<Color>(spec.color),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Palier ${progress.unlockedCount}/${progress.totalTiers}',
          style: const TextStyle(
            color: Catppuccin.subtext,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
