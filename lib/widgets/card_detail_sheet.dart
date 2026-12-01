import 'package:flutter/material.dart';
import '../models/flashcard.dart';
import '../services/fsrs_service.dart';
import '../theme/catppuccin.dart';

/// Feuille d'inspection complète d'une carte : Recto/Verso + métriques FSRS-4.5 en jours
/// + actions rapides (Modifier, Reporter à demain, Reset FSRS).
class CardDetailSheet extends StatelessWidget {
  final Flashcard card;
  final DateTime? referenceTime;
  final VoidCallback? onEdit;
  final VoidCallback? onSkipTomorrow;
  final VoidCallback? onResetFsrs;

  const CardDetailSheet({
    super.key,
    required this.card,
    this.referenceTime,
    this.onEdit,
    this.onSkipTomorrow,
    this.onResetFsrs,
  });

  static Future<void> show(
    BuildContext context, {
    required Flashcard card,
    DateTime? referenceTime,
    VoidCallback? onEdit,
    VoidCallback? onSkipTomorrow,
    VoidCallback? onResetFsrs,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Catppuccin.crust,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: CardDetailSheet(
                card: card,
                referenceTime: referenceTime,
                onEdit: onEdit == null
                    ? null
                    : () {
                        Navigator.pop(sheetCtx);
                        onEdit();
                      },
                onSkipTomorrow: onSkipTomorrow == null
                    ? null
                    : () {
                        Navigator.pop(sheetCtx);
                        onSkipTomorrow();
                      },
                onResetFsrs: onResetFsrs == null
                    ? null
                    : () {
                        Navigator.pop(sheetCtx);
                        onResetFsrs();
                      },
              ),
            );
          },
        );
      },
    );
  }

  (String, Color) _statusBadge() {
    if (card.reps == 0) {
      return ('Nouvelle', Catppuccin.blue);
    }
    if (card.interval >= 21) {
      return ('Mature', Catppuccin.green);
    }
    return ('En cours', Catppuccin.mauve);
  }

  String _formatDueDelta(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(card.dueDate.year, card.dueDate.month, card.dueDate.day);
    final delta = dueDay.difference(today).inDays;
    final dateStr =
        '${dueDay.day.toString().padLeft(2, '0')}/${dueDay.month.toString().padLeft(2, '0')}';

    if (delta == 0) return 'Aujourd\'hui';
    if (delta < 0) return 'En retard (${-delta} j)';
    return 'Dans $delta j ($dateStr)';
  }

  String _formatLastReviewed() {
    final last = card.lastReviewed;
    if (last == null) return 'Jamais révisée';
    return '${last.day.toString().padLeft(2, '0')}/${last.month.toString().padLeft(2, '0')}/${last.year}';
  }

  @override
  Widget build(BuildContext context) {
    final now = referenceTime ?? DateTime.now();
    final (statusText, statusColor) = _statusBadge();
    final retentionPct = card.reps == 0
        ? '—'
        : '${(FsrsService.cardRetrievability(card, referenceTime: now) * 100).round()}%';
    final stabilityText = card.reps == 0
        ? '0.0 j'
        : '${(card.stability > 0 ? card.stability : card.interval).toStringAsFixed(1)} j';
    final difficultyText = '${card.difficulty.toStringAsFixed(1)} / 10';
    final fails7d = card.recentFailCount(now: now);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 42,
            height: 4,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: Catppuccin.surface1,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Row(
          children: [
            const Text(
              'Détails de la carte 📊',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Catppuccin.text,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor, width: 1.5),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Recto
        _buildContentCard(
          label: 'RECTO (QUESTION)',
          text: card.front,
          accent: Catppuccin.sky,
        ),
        const SizedBox(height: 10),

        // Verso
        _buildContentCard(
          label: 'VERSO (RÉPONSE)',
          text: card.back,
          accent: Catppuccin.green,
        ),
        const SizedBox(height: 18),

        const Text(
          'PARAMÈTRES FSRS-4.5 (JOURS)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: Catppuccin.subtext,
          ),
        ),
        const SizedBox(height: 10),

        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Catppuccin.mantle,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Catppuccin.surface0, width: 2),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildStatTile(
                      'Prochaine révision',
                      _formatDueDelta(now),
                      Catppuccin.blue,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatTile(
                      'Intervalle',
                      '${card.interval.round()} j',
                      Catppuccin.green,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildStatTile(
                      'Stabilité (S)',
                      stabilityText,
                      Catppuccin.sky,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatTile(
                      'Difficulté (D)',
                      difficultyText,
                      Catppuccin.peach,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildStatTile(
                      'Rétention R(t)',
                      retentionPct,
                      Catppuccin.mauve,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatTile(
                      'Révisions',
                      '${card.reps}',
                      Catppuccin.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildStatTile(
                      'Oublis (lapses)',
                      '${card.lapses}',
                      card.lapses > 0 ? Catppuccin.red : Catppuccin.subtext,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatTile(
                      'Échecs (7j)',
                      '$fails7d',
                      fails7d > 0 ? Catppuccin.red : Catppuccin.subtext,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Dernière révision :',
                    style: TextStyle(fontSize: 12, color: Catppuccin.subtext),
                  ),
                  Text(
                    _formatLastReviewed(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Catppuccin.text,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Actions rapides
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit, size: 18, color: Catppuccin.blue),
                label: const Text('Modifier', style: TextStyle(color: Catppuccin.blue)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Catppuccin.blue, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onSkipTomorrow,
                icon: const Icon(Icons.skip_next, size: 18, color: Catppuccin.peach),
                label: const Text('Demain', style: TextStyle(color: Catppuccin.peach)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Catppuccin.peach, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onResetFsrs,
                icon: const Icon(Icons.restart_alt, size: 18, color: Catppuccin.red),
                label: const Text('Reset FSRS', style: TextStyle(color: Catppuccin.red)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Catppuccin.red, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildContentCard({
    required String label,
    required String text,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Catppuccin.mantle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Catppuccin.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatTile(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Catppuccin.base,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Catppuccin.surface0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Catppuccin.subtext),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
