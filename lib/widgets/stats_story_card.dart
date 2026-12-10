import 'package:flutter/material.dart';
import '../models/daily_stats.dart';
import '../providers/stats_provider.dart';
import '../theme/catppuccin.dart';

/// Carte dédiée au partage des statistiques au format Story mobile (9:16 = 360x640, capturée @3x -> 1080x1920 PNG).
class StatsStoryCard extends StatelessWidget {
  final DateTime date;
  final int currentStreak;
  final int bestStreak;
  final int todayReviewed;
  final int todayNewCards;
  final int accuracyPercent;
  final int bestTimeAttackScore;
  final int bestQcmStreak;
  final int todayTimeSeconds;
  final int totalReviewsAllTime;
  final bool bossCompletedToday;
  final List<DailyStatsEntry> heatmapEntries; // 98 jours = 14 semaines * 7
  final int minCardsForStreak;
  final bool reviewedToday;

  const StatsStoryCard({
    super.key,
    required this.date,
    required this.currentStreak,
    required this.bestStreak,
    required this.todayReviewed,
    required this.todayNewCards,
    required this.accuracyPercent,
    required this.bestTimeAttackScore,
    this.bestQcmStreak = 0,
    this.todayTimeSeconds = 0,
    required this.totalReviewsAllTime,
    required this.bossCompletedToday,
    required this.heatmapEntries,
    this.minCardsForStreak = 1,
    this.reviewedToday = true,
  });

  Color _heatmapColor(int level) {
    switch (level) {
      case -1:
        return Catppuccin.surface1.withValues(alpha: 0.8);
      case 1:
        return Catppuccin.green.withValues(alpha: 0.28);
      case 2:
        return Catppuccin.green.withValues(alpha: 0.50);
      case 3:
        return Catppuccin.green.withValues(alpha: 0.74);
      case 4:
        return Catppuccin.green;
      default:
        return Catppuccin.surface0.withValues(alpha: 0.75);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateStr =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    const int weeks = 14;

    return Container(
      width: 360,
      height: 640,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E1E2E),
            Color(0xFF181825),
            Color(0xFF11111B),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header marque + date
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Catppuccin.sky.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Catppuccin.sky.withValues(alpha: 0.6)),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Kawaii Flashcards ⚡',
                      style: TextStyle(
                        color: Catppuccin.sky,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dateStr,
                style: const TextStyle(
                  color: Catppuccin.subtext,
                  fontWeight: FontWeight.bold,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Streak Hero Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: Catppuccin.mantle,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Catppuccin.peach.withValues(alpha: 0.75), width: 2),
            ),
            child: Row(
              children: [
                Text(
                  currentStreak > 0 ? '🔥' : '❄️',
                  style: const TextStyle(fontSize: 32),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$currentStreak jour${currentStreak > 1 ? 's' : ''} de série',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Catppuccin.peach,
                          fontWeight: FontWeight.w900,
                          fontSize: 19,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        !reviewedToday && minCardsForStreak > 1
                            ? 'Record : $bestStreak j 🏆 • $todayReviewed/$minCardsForStreak auj.'
                            : 'Record personnel : $bestStreak j 🏆',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 2x2 Bento KPIs
          Row(
            children: [
              Expanded(
                child: _buildKpiBox(
                  emoji: '📚',
                  label: 'Aujourd\'hui',
                  value: '$todayReviewed rév.',
                  sub: '$todayNewCards nouvelles',
                  color: Catppuccin.blue,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiBox(
                  emoji: '✨',
                  label: 'Précision',
                  value: '$accuracyPercent%',
                  sub: 'Taux de réussite',
                  color: Catppuccin.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildKpiBox(
                  emoji: '⏱️',
                  label: 'Time Attack',
                  value: '$bestTimeAttackScore pts',
                  sub: 'Meilleur score',
                  color: Catppuccin.mauve,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiBox(
                  emoji: '💎',
                  label: 'Total cumulé',
                  value: '$totalReviewsAllTime',
                  sub: 'Révisions FSRS',
                  color: Catppuccin.sky,
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Bandeau compact Record QCM
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Catppuccin.mantle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Catppuccin.sky.withValues(alpha: 0.45), width: 1.5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🎯', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    todayTimeSeconds > 0
                        ? 'Meilleure série QCM : ×$bestQcmStreak  •  ⏱️ ${StatsProvider.formatDuration(todayTimeSeconds)}'
                        : 'Meilleure série QCM : ×$bestQcmStreak',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Catppuccin.sky,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Heatmap d'activité compacte (14 semaines)
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Catppuccin.mantle,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Catppuccin.surface0, width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '🟩 Activité (98 jours)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Catppuccin.text,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (bossCompletedToday) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: Catppuccin.yellow.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Catppuccin.yellow),
                          ),
                          child: const Text(
                            '🏆 Boss vaincu',
                            style: TextStyle(
                              color: Catppuccin.yellow,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(weeks, (w) {
                      return Column(
                        children: List.generate(7, (d) {
                          final idx = w * 7 + d;
                          final level = idx < heatmapEntries.length
                              ? heatmapEntries[idx].intensityLevelForThreshold(minCardsForStreak)
                              : 0;
                          return Container(
                            width: 13,
                            height: 13,
                            margin: const EdgeInsets.only(bottom: 3),
                            decoration: BoxDecoration(
                              color: _heatmapColor(level),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          );
                        }),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // Footer Story
          const Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Kawaii Flashcards • Répétition Espacée FSRS-4.5',
                style: TextStyle(
                  color: Catppuccin.overlay,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiBox({
    required String emoji,
    required String label,
    required String value,
    required String sub,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Catppuccin.mantle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 1.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 14)),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Catppuccin.subtext,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Catppuccin.overlay,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
