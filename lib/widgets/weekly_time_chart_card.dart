import 'dart:math';
import 'package:flutter/material.dart';
import '../models/daily_stats.dart';
import '../providers/stats_provider.dart';
import '../theme/catppuccin.dart';

/// Diagramme en barres du temps actif passé dans l'application sur les 7 derniers jours,
/// avec affichage de la moyenne quotidienne hebdomadaire.
class WeeklyTimeChartCard extends StatelessWidget {
  final List<DailyStatsEntry> entries; // 7 entrées du plus ancien à aujourd'hui
  final int averageSeconds;
  final int totalSeconds;
  final int todaySeconds;

  const WeeklyTimeChartCard({
    super.key,
    required this.entries,
    required this.averageSeconds,
    required this.totalSeconds,
    required this.todaySeconds,
  });

  static const _weekdayLetters = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  String _dayLetter(String dateKey) {
    final parsed = DateTime.tryParse(dateKey);
    if (parsed == null) return '•';
    return _weekdayLetters[(parsed.weekday - 1) % 7];
  }

  @override
  Widget build(BuildContext context) {
    final maxSec = entries.fold<int>(
      60,
      (prev, e) => max(prev, e.timeSpentSeconds),
    );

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
              const Text('⏱️', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Temps passé (7 derniers jours)',
                  style: TextStyle(
                    color: Catppuccin.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 15.5,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Catppuccin.lavender.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Catppuccin.lavender.withValues(alpha: 0.65)),
                ),
                child: Text(
                  'Moy. : ${StatsProvider.formatDuration(averageSeconds)}/j',
                  style: const TextStyle(
                    color: Catppuccin.lavender,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < entries.length; i++) ...[
                  Expanded(
                    child: _buildBarColumn(
                      entry: entries[i],
                      maxSec: maxSec,
                      isToday: i == entries.length - 1,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Catppuccin.crust,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Catppuccin.surface0),
            ),
            child: Text(
              'Aujourd\'hui : ${StatsProvider.formatDuration(todaySeconds)}  •  Total 7j : ${StatsProvider.formatDuration(totalSeconds)}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Catppuccin.subtext,
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarColumn({
    required DailyStatsEntry entry,
    required int maxSec,
    required bool isToday,
  }) {
    final sec = entry.timeSpentSeconds;
    final double ratio = maxSec > 0 ? (sec / maxSec).clamp(0.0, 1.0) : 0.0;
    final double barHeight = sec > 0 ? max(6.0, ratio * 74.0) : 4.0;
    final Color barColor = sec <= 0
        ? Catppuccin.surface0
        : (isToday ? Catppuccin.sky : Catppuccin.lavender);

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          sec > 0 ? StatsProvider.formatDuration(sec) : '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isToday ? Catppuccin.sky : Catppuccin.subtext,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 20,
          height: barHeight,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _dayLetter(entry.dateKey),
          style: TextStyle(
            color: isToday ? Catppuccin.sky : Catppuccin.overlay,
            fontSize: 11,
            fontWeight: isToday ? FontWeight.w900 : FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
