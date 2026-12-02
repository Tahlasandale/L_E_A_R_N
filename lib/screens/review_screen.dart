import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:isar/isar.dart';
import 'package:provider/provider.dart';
import '../models/review_item.dart';
import '../models/swipe_mapping.dart';
import '../providers/deck_provider.dart';
import '../providers/review_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../services/fsrs_service.dart';
import '../services/storage_service.dart';
import '../theme/catppuccin.dart';
import '../widgets/boss_battle_header.dart';
import '../widgets/edit_card_modal.dart';
import '../widgets/flip_card_3d.dart';
import '../widgets/kawaii_button.dart';
import '../widgets/swipeable_review_card.dart';

class ReviewScreen extends StatefulWidget {
  final bool isDailyQuotaSession;
  final List<Id> sessionDeckIds;

  const ReviewScreen({
    super.key,
    this.isDailyQuotaSession = false,
    this.sessionDeckIds = const [],
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  int _bossHitNonce = 0;
  int _bossMissNonce = 0;
  bool _isCheckingBoss = false;

  Future<void> _rate(int rating) async {
    HapticFeedback.lightImpact();
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final storage = Provider.of<StorageService>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final streakProvider = Provider.of<StreakProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    if (reviewProvider.isBossMode) {
      reviewProvider.rateBossCard(
        rating: rating,
        desiredRetention: settingsProvider.desiredRetention,
        maxIntervalDays: settingsProvider.maxIntervalDays,
        fsrsWeights: settingsProvider.fsrsWeights,
        minCardsForStreak: settingsProvider.minCardsForStreak,
        storage: storage,
        streakProvider: streakProvider,
        statsProvider: statsProvider,
      );
      if (mounted) {
        setState(() {
          if (rating == 1) {
            _bossMissNonce++;
          } else {
            _bossHitNonce++;
          }
        });
      }
      if (reviewProvider.isBossDefeated || reviewProvider.isSessionFinished) {
        if (mounted) {
          _showCompletionDialog(wasBossVictory: true);
        }
      }
      return;
    }

    reviewProvider.rateCurrentCard(
      rating: rating,
      desiredRetention: settingsProvider.desiredRetention,
      maxIntervalDays: settingsProvider.maxIntervalDays,
      fsrsWeights: settingsProvider.fsrsWeights,
      minCardsForStreak: settingsProvider.minCardsForStreak,
      storage: storage,
      streakProvider: streakProvider,
      statsProvider: statsProvider,
    );

    if (reviewProvider.isSessionFinished) {
      await _handleEndOfNormalQueue();
    }
  }

  Future<void> _handleEndOfNormalQueue() async {
    if (_isCheckingBoss) return;
    _isCheckingBoss = true;
    try {
      final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
      final storage = Provider.of<StorageService>(context, listen: false);
      final statsProvider = Provider.of<StatsProvider>(context, listen: false);
      final deckProvider = Provider.of<DeckProvider>(context, listen: false);
      final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);

      if (widget.isDailyQuotaSession && !statsProvider.todayBossCompleted) {
        final targetDeckIds = widget.sessionDeckIds.isNotEmpty
            ? widget.sessionDeckIds
            : deckProvider.selectedDeckIds.toList();

        final failedCards = await storage.getTopFailedCardsLastWeek(
          deckIds: targetDeckIds,
          limit: 3,
        );

        if (failedCards.isNotEmpty && mounted) {
          final bossItems = deckProvider.buildReviewItems(
            failedCards,
            directionMode: settingsProvider.cardDirectionMode,
          );
          reviewProvider.startBossDuel(bossItems);
          return;
        }
      }

      if (mounted) {
        _showCompletionDialog(wasBossVictory: false);
      }
    } finally {
      _isCheckingBoss = false;
    }
  }

  void _showCompletionDialog({required bool wasBossVictory}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Center(
          child: Text(
            wasBossVictory ? '🏆 VICTOIRE BOSS ! 🏆' : r'🎉 \(^ヮ^)/ 🎉',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: wasBossVictory ? 22 : 28,
              color: wasBossVictory ? Catppuccin.yellow : Catppuccin.green,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              wasBossVictory ? 'Journée validée en beauté !' : 'Session terminée !',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Catppuccin.text),
            ),
            const SizedBox(height: 8),
            Text(
              wasBossVictory
                  ? 'Tu as vaincu les cartes les plus redoutables de ta semaine. Tes métriques FSRS sont à jour !'
                  : 'Super travail ! Toutes les cartes de cette session ont été révisées.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Catppuccin.subtext, fontSize: 14),
            ),
          ],
        ),
        actions: [
          KawaiiButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pop(context);
              Provider.of<DeckProvider>(context, listen: false).loadDecks();
            },
            child: const Text('Retour à l\'accueil 🚀'),
          ),
        ],
      ),
    );
  }

  Future<void> _skipToTomorrow(ReviewProvider reviewProvider) async {
    HapticFeedback.lightImpact();
    final storage = Provider.of<StorageService>(context, listen: false);
    await reviewProvider.skipCurrentCardToTomorrow(storage: storage);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Catppuccin.mantle,
        duration: Duration(milliseconds: 1100),
        content: Text(
          '⏰ Carte reportée à demain (FSRS inchangé) !',
          style: TextStyle(color: Catppuccin.lavender, fontWeight: FontWeight.bold),
        ),
      ),
    );

    if (reviewProvider.isSessionFinished) {
      await _handleEndOfNormalQueue();
    }
  }

  Future<void> _openEditModal(ReviewProvider reviewProvider) async {
    final item = reviewProvider.currentItem;
    if (item == null) return;

    final storage = Provider.of<StorageService>(context, listen: false);
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);

    final saved = await EditCardModal.show(
      context,
      initialFront: item.card.front,
      initialBack: item.card.back,
      isReversedDisplay: item.isReversed,
      onSave: (newFront, newBack) async {
        await reviewProvider.updateCurrentCard(
          front: newFront,
          back: newBack,
          storage: storage,
          deckProvider: deckProvider,
        );
      },
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: Duration(milliseconds: 1100),
          content: Text(
            '✏️ Carte modifiée avec succès !',
            style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold),
          ),
        ),
      );
    }
  }

  void _confirmDeleteCard(ReviewProvider reviewProvider) {
    final card = reviewProvider.currentCard;
    if (card == null) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Row(
          children: [
            Text('🗑️ ', style: TextStyle(fontSize: 22)),
            Text(
              'Supprimer la carte ?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Catppuccin.red),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cette carte sera définitivement supprimée du paquet :',
              style: TextStyle(color: Catppuccin.subtext, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Catppuccin.surface0,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Catppuccin.surface1),
              ),
              child: Text(
                card.front,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Catppuccin.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.subtext)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Catppuccin.red,
              foregroundColor: Catppuccin.crust,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              HapticFeedback.mediumImpact();
              final storage = Provider.of<StorageService>(context, listen: false);
              final deckProvider = Provider.of<DeckProvider>(context, listen: false);
              await reviewProvider.deleteCurrentCard(storage: storage, deckProvider: deckProvider);

              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  backgroundColor: Catppuccin.mantle,
                  duration: Duration(milliseconds: 1100),
                  content: Text('🗑️ Carte supprimée !', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
                ),
              );

              if (reviewProvider.isSessionFinished) {
                await _handleEndOfNormalQueue();
              }
            },
            child: const Text('Supprimer 🗑️', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.45), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reviewProvider = Provider.of<ReviewProvider>(context);
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final item = reviewProvider.currentItem;

    if (item == null || reviewProvider.isSessionFinished) {
      return PopScope(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            Provider.of<DeckProvider>(context, listen: false).loadDecks();
          }
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('Révision')),
          body: Center(
            child: KawaiiButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Retour à l\'accueil'),
            ),
          ),
        ),
      );
    }

    final cardUniqueKey = '${item.instanceKey}_${reviewProvider.cardTransitionEpoch}';
    final dirMode = reviewProvider.directionMode;
    final canInteractRating = reviewProvider.hasRevealedCurrentCard;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          Provider.of<DeckProvider>(context, listen: false).loadDecks();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!reviewProvider.isBossMode)
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
                  color: reviewProvider.canGoPrevious ? Catppuccin.sky : Catppuccin.surface1,
                  tooltip: 'Carte précédente',
                  onPressed: reviewProvider.canGoPrevious
                      ? () {
                          HapticFeedback.lightImpact();
                          reviewProvider.previousCard();
                        }
                      : null,
                ),
              Text(
                reviewProvider.isBossMode
                    ? '⚔️ ${reviewProvider.progressNumber} / ${reviewProvider.totalInSession}'
                    : '${reviewProvider.progressNumber} / ${reviewProvider.totalInSession}',
                style: TextStyle(
                  color: reviewProvider.isBossMode ? Catppuccin.red : Catppuccin.sky,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              if (!reviewProvider.isBossMode)
                IconButton(
                  icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                  color: reviewProvider.canGoNext ? Catppuccin.sky : Catppuccin.surface1,
                  tooltip: 'Carte suivante',
                  onPressed: reviewProvider.canGoNext
                      ? () {
                          HapticFeedback.lightImpact();
                          reviewProvider.nextCard();
                        }
                      : null,
                ),
            ],
          ),
          actions: [
            // Bouton Sens 3 états (Normal / Inversé / Aléatoire) à côté du Shuffle
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () async {
                HapticFeedback.lightImpact();
                final next = reviewProvider.cycleDirectionMode();
                await settingsProvider.setCardDirectionMode(next);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: Catppuccin.mantle,
                    duration: const Duration(milliseconds: 900),
                    content: Text(
                      '${next.emoji} Sens : ${next.label}',
                      style: const TextStyle(color: Catppuccin.lavender, fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              },
              icon: Text(dirMode.emoji, style: const TextStyle(fontSize: 15)),
              label: Text(
                dirMode.shortLabel,
                style: TextStyle(
                  color: dirMode == CardDirectionMode.normal ? Catppuccin.overlay : Catppuccin.lavender,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
            if (!reviewProvider.isBossMode)
              IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: reviewProvider.isRandomOrder ? Catppuccin.mauve : Catppuccin.overlay,
                ),
                tooltip: reviewProvider.isRandomOrder ? 'Ordre aléatoire actif' : 'Activer l\'ordre aléatoire',
                onPressed: () {
                  HapticFeedback.lightImpact();
                  reviewProvider.toggleRandomOrder();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Catppuccin.mantle,
                      duration: const Duration(milliseconds: 900),
                      content: Text(
                        reviewProvider.isRandomOrder
                            ? '🔀 Mode Aléatoire ACTIVÉ !'
                            : '⏱️ Tri FSRS rétabli !',
                        style: TextStyle(
                          color: reviewProvider.isRandomOrder ? Catppuccin.mauve : Catppuccin.sky,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                },
              ),
            if (reviewProvider.isBossMode)
              TextButton(
                onPressed: () {
                  reviewProvider.exitBossMode();
                  _showCompletionDialog(wasBossVictory: false);
                },
                child: const Text(
                  'Passer',
                  style: TextStyle(color: Catppuccin.overlay, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.only(right: 10.0, left: 2.0),
                child: Center(
                  child: Text(
                    "(ง'̀-'́)ง",
                    style: TextStyle(
                      color: Catppuccin.blue,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: reviewProvider.flipCard,
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 8),

                // --- EN-TÊTE BOSS FINAL OU BARRE D'ACTIONS RAPIDES ---
                if (reviewProvider.isBossMode) ...[
                  BossBattleHeader(
                    hpRemaining: reviewProvider.bossHpRemaining,
                    maxHp: reviewProvider.bossInitialCount,
                    cardFailCount: item.card.recentFailCount(),
                    hitNonce: _bossHitNonce,
                    missNonce: _bossMissNonce,
                  ),
                  const SizedBox(height: 8),
                ],

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!reviewProvider.isBossMode) ...[
                        _buildQuickActionChip(
                          icon: Icons.next_plan_outlined,
                          label: 'Demain',
                          color: Catppuccin.lavender,
                          onTap: () => _skipToTomorrow(reviewProvider),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _buildQuickActionChip(
                        icon: Icons.edit_outlined,
                        label: 'Modifier',
                        color: Catppuccin.sky,
                        onTap: () => _openEditModal(reviewProvider),
                      ),
                      if (!reviewProvider.isBossMode) ...[
                        const SizedBox(width: 8),
                        _buildQuickActionChip(
                          icon: Icons.delete_outline_rounded,
                          label: 'Supprimer',
                          color: Catppuccin.red,
                          onTap: () => _confirmDeleteCard(reviewProvider),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // --- CARTE 3D + SWIPE 4 DIRECTIONS ---
                Expanded(
                  child: Center(
                    child: SwipeableReviewCard(
                      cardKey: cardUniqueKey,
                      canSwipe: canInteractRating,
                      swipeMapping: settingsProvider.swipeMapping,
                      onSwiped: _rate,
                      onSwipeBlocked: () {
                        ScaffoldMessenger.of(context).hideCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            backgroundColor: Catppuccin.mantle,
                            duration: Duration(milliseconds: 900),
                            content: Text(
                              '👆 Retourne d\'abord la carte avant de la noter au swipe !',
                              style: TextStyle(color: Catppuccin.yellow, fontWeight: FontWeight.bold),
                            ),
                          ),
                        );
                      },
                      builder: (liveBorder) => FlipCard3D(
                        cardKey: cardUniqueKey,
                        frontText: item.displayFront,
                        backText: item.displayBack,
                        isFlipped: reviewProvider.isFlipped,
                        onFlip: reviewProvider.flipCard,
                        frontTag: reviewProvider.isBossMode ? '⚔️ QUESTION BOSS' : item.frontLabel,
                        backTag: reviewProvider.isBossMode ? '💡 RÉPONSE BOSS' : item.backLabel,
                        frontAccent: reviewProvider.isBossMode ? Catppuccin.red : Catppuccin.sky,
                        backAccent: reviewProvider.isBossMode ? Catppuccin.mauve : Catppuccin.blue,
                        borderOverride: liveBorder,
                        hintText: canInteractRating
                            ? (settingsProvider.swipeMapping.isAllDisabled
                                ? 'Tap pour re-retourner 🔄'
                                : 'Tap pour re-retourner 🔄 • Swipe')
                            : 'Tap sur la carte pour retourner 👆',
                      ),
                      child: const SizedBox.shrink(),
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // --- 4 BOUTONS CONSERVÉS + FLÈCHES DYNAMIQUES & APERÇU JOURS ---
                Builder(
                  builder: (context) {
                    final mapping = settingsProvider.swipeMapping;
                    final previews = FsrsService.previewIntervals(
                      item.card,
                      desiredRetention: settingsProvider.desiredRetention,
                      maxIntervalDays: settingsProvider.maxIntervalDays,
                      weights: settingsProvider.fsrsWeights,
                    );
                    return AnimatedOpacity(
                      duration: const Duration(milliseconds: 220),
                      opacity: canInteractRating ? 1.0 : 0.0,
                      child: IgnorePointer(
                        ignoring: !canInteractRating,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
                          child: Row(
                            children: [
                              for (int r = 1; r <= 4; r++) ...[
                                if (r > 1) const SizedBox(width: 8),
                                _buildRatingButton(
                                  label: SwipeMapping.ratingLabel(r),
                                  dirArrow: mapping.arrowForRating(r),
                                  emoji: SwipeMapping.ratingEmoji(r),
                                  intervalHint: (previews[r] ?? 0) == 0 ? 'Aujourd\'hui' : '${previews[r]}j',
                                  rating: r,
                                  color: SwipeMapping.ratingColor(r),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRatingButton({
    required String label,
    required String dirArrow,
    required String emoji,
    required String intervalHint,
    required int rating,
    required Color color,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: () => _rate(rating),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.3),
                offset: const Offset(0, 4),
                blurRadius: 0,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (dirArrow.isNotEmpty) ...[
                    Text(
                      dirArrow,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 3),
                  ],
                  Text(emoji, style: const TextStyle(fontSize: 20)),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: 10.5,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                intervalHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color.withValues(alpha: 0.85),
                  fontWeight: FontWeight.bold,
                  fontSize: 9.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
