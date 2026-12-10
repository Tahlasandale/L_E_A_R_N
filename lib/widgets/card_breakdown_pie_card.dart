import 'dart:math';
import 'package:flutter/material.dart';
import '../providers/deck_provider.dart';
import '../theme/catppuccin.dart';

/// Camembert / Donut Catppuccin présentant la répartition globale des cartes :
/// Sues (bien retenues), À revoir (non sues / dues) et Jamais vues.
class CardBreakdownPieCard extends StatelessWidget {
  final CardBreakdownStats stats;

  const CardBreakdownPieCard({
    super.key,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    final total = stats.totalCards;
    String pctOf(int count) {
      if (total == 0) return '0%';
      return '${((count / total) * 100).round()}%';
    }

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
              const Text('🥧', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'État global des cartes',
                  style: TextStyle(
                    color: Catppuccin.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Catppuccin.blue.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Catppuccin.blue.withValues(alpha: 0.6)),
                ),
                child: Text(
                  '${stats.totalDueCards} à réviser',
                  style: const TextStyle(
                    color: Catppuccin.blue,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              SizedBox(
                width: 114,
                height: 114,
                child: CustomPaint(
                  painter: _PieChartPainter(
                    known: stats.knownCards,
                    toReview: stats.toReviewCards,
                    unseen: stats.unseenCards,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${stats.retentionPercent}%',
                          style: const TextStyle(
                            color: Catppuccin.green,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                        const Text(
                          'retenues',
                          style: TextStyle(
                            color: Catppuccin.subtext,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStateRow(
                      label: 'Sues (retenues)',
                      count: stats.knownCards,
                      percent: pctOf(stats.knownCards),
                      color: Catppuccin.green,
                    ),
                    const SizedBox(height: 10),
                    _buildStateRow(
                      label: 'Non sues (à revoir)',
                      count: stats.toReviewCards,
                      percent: pctOf(stats.toReviewCards),
                      color: Catppuccin.peach,
                    ),
                    const SizedBox(height: 10),
                    _buildStateRow(
                      label: 'Jamais vues',
                      count: stats.unseenCards,
                      percent: pctOf(stats.unseenCards),
                      color: Catppuccin.sky,
                    ),
                  ],
                ),
              ),
            ],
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
              '📚 Total actif : $total cartes  •  ${stats.seenCards} déjà vues',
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

  Widget _buildStateRow({
    required String label,
    required int count,
    required String percent,
    required Color color,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Catppuccin.text,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          '$count ($percent)',
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _PieChartPainter extends CustomPainter {
  final int known;
  final int toReview;
  final int unseen;

  _PieChartPainter({
    required this.known,
    required this.toReview,
    required this.unseen,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 18.0;
    final radius = min(size.width, size.height) / 2 - strokeWidth / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final total = known + toReview + unseen;
    if (total <= 0) {
      final bgPaint = Paint()
        ..color = Catppuccin.surface0
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawCircle(center, radius, bgPaint);
      return;
    }

    final segments = <(int, Color)>[
      (known, Catppuccin.green),
      (toReview, Catppuccin.peach),
      (unseen, Catppuccin.sky),
    ];

    double startAngle = -pi / 2;
    for (final seg in segments) {
      if (seg.$1 <= 0) continue;
      final sweep = (seg.$1 / total) * 2 * pi;
      final paint = Paint()
        ..color = seg.$2
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PieChartPainter oldDelegate) {
    return oldDelegate.known != known ||
        oldDelegate.toReview != toReview ||
        oldDelegate.unseen != unseen;
  }
}
