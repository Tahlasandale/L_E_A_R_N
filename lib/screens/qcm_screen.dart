import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:isar/isar.dart';
import 'package:provider/provider.dart';
import '../models/flashcard.dart';
import '../models/review_item.dart';
import '../models/review_log.dart';
import '../providers/deck_provider.dart';
import '../providers/review_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../services/fsrs_service.dart';
import '../services/storage_service.dart';
import '../theme/catppuccin.dart';
import '../widgets/adaptive_text.dart';
import '../widgets/boss_battle_header.dart';
import '../widgets/edit_card_modal.dart';
import '../widgets/kawaii_button.dart';

class QcmScreen extends StatefulWidget {
  final List<Flashcard> poolCards;
  final List<ReviewItem>? sessionItems;
  final bool isDailyQuotaSession;
  final List<Id> sessionDeckIds;

  const QcmScreen({
    super.key,
    required this.poolCards,
    this.sessionItems,
    this.isDailyQuotaSession = false,
    this.sessionDeckIds = const [],
  });

  @override
  State<QcmScreen> createState() => _QcmScreenState();
}

class _QcmScreenState extends State<QcmScreen> {
  List<String> _currentChoices = [];
  String? _selectedAnswer;
  String? _correctAnswer;
  bool _isAnswered = false;
  bool _showBigCorrectAnswer = false;
  String? _zoomedChoice;

  Timer? _phase1Timer;
  Timer? _phase2Timer;
  VoidCallback? _pendingRateCallback;
  VoidCallback? _pendingDisposePersist;

  int _correctCount = 0;
  int _totalAnswered = 0;
  int _combo = 0;
  int _bestSessionCombo = 0;
  bool _isNewQcmRecord = false;
  bool _isCheckingBoss = false;
  bool _wasBossVictory = false;
  int _bossHitNonce = 0;
  int _bossMissNonce = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadChoicesForCurrentCard();
    });
  }

  @override
  void dispose() {
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    // En démontage de widget, persister sans appeler notifyListeners() sur le provider
    _pendingDisposePersist?.call();
    _pendingRateCallback = null;
    _pendingDisposePersist = null;
    super.dispose();
  }

  void _loadChoicesForCurrentCard() {
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final item = reviewProvider.currentItem;

    if (item != null) {
      final choices = reviewProvider.generateQcmChoicesForItem(
        item: item,
        allPoolCards: widget.poolCards,
      );
      setState(() {
        _currentChoices = choices;
        _correctAnswer = item.displayBack.trim();
        _selectedAnswer = null;
        _isAnswered = false;
        _showBigCorrectAnswer = false;
        _zoomedChoice = null;
      });
    }
  }

  void _flushPendingRating() {
    _pendingRateCallback?.call();
    _pendingRateCallback = null;
    _pendingDisposePersist = null;
  }

  void _handleAnswer(String answer) {
    if (_isAnswered) return;
    HapticFeedback.lightImpact();

    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final storage = Provider.of<StorageService>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final streakProvider = Provider.of<StreakProvider>(context, listen: false);
    StatsProvider? statsProvider;
    try {
      statsProvider = Provider.of<StatsProvider>(context, listen: false);
    } catch (_) {}
    final item = reviewProvider.currentItem;
    if (item == null) return;

    final isCorrect = answer.trim() == _correctAnswer;
    final wasBoss = reviewProvider.isBossMode;
    setState(() {
      _selectedAnswer = answer;
      _isAnswered = true;
      _totalAnswered++;
      if (isCorrect) {
        _correctCount++;
        _combo++;
        if (_combo > _bestSessionCombo) {
          _bestSessionCombo = _combo;
        }
        if (wasBoss) _bossHitNonce++;
      } else {
        _combo = 0;
        if (wasBoss) _bossMissNonce++;
      }
    });

    final rating = isCorrect ? 4 : 1;
    final desiredRetention = settingsProvider.desiredRetention;
    final maxIntervalDays = settingsProvider.maxIntervalDays;
    final fsrsWeights = settingsProvider.fsrsWeights;
    final minCardsForStreak = settingsProvider.minCardsForStreak;
    final card = item.card;
    final wasNewCard = card.reps == 0;
    final recordedCombo = _combo;

    if (isCorrect && recordedCombo > 0) {
      statsProvider?.recordQcmStreak(recordedCombo).then((isRecord) {
        if (isRecord && mounted) {
          setState(() => _isNewQcmRecord = true);
        }
      });
      settingsProvider.updateBestQcmStreak(recordedCombo);
    }

    _pendingRateCallback = () {
      if (wasBoss) {
        reviewProvider.rateBossCard(
          rating: rating,
          desiredRetention: desiredRetention,
          maxIntervalDays: maxIntervalDays,
          fsrsWeights: fsrsWeights,
          minCardsForStreak: minCardsForStreak,
          storage: storage,
          streakProvider: streakProvider,
          statsProvider: statsProvider,
        );
      } else {
        reviewProvider.rateCurrentCard(
          rating: rating,
          desiredRetention: desiredRetention,
          maxIntervalDays: maxIntervalDays,
          fsrsWeights: fsrsWeights,
          minCardsForStreak: minCardsForStreak,
          source: 'qcm',
          storage: storage,
          streakProvider: streakProvider,
          statsProvider: statsProvider,
        );
      }
    };

    // Sauvegarde sécurisée si le widget est démonté pendant la transition (sans notifyListeners)
    _pendingDisposePersist = () {
      final now = DateTime.now();
      final prevReps = card.reps;
      final prevLast = card.lastReviewed;
      double elapsedDays = 0.0;
      if (prevLast != null) {
        final today = DateTime(now.year, now.month, now.day);
        final lastDay = DateTime(prevLast.year, prevLast.month, prevLast.day);
        final diff = today.difference(lastDay).inDays;
        elapsedDays = diff < 0 ? 0.0 : diff.toDouble();
      }
      final deckName = card.deck.value?.name ?? 'default';

      final res = FsrsService.calculateNextReview(
        reps: card.reps,
        interval: card.interval,
        ease: card.ease,
        stability: card.hasFsrsState ? card.stability : null,
        difficulty: card.hasFsrsState ? card.difficulty : null,
        lapses: card.lapses,
        lastReviewed: card.lastReviewed,
        rating: rating,
        desiredRetention: desiredRetention,
        maxIntervalDays: maxIntervalDays,
        weights: fsrsWeights,
        referenceTime: now,
      );
      card.reps = res.reps;
      card.interval = res.interval;
      card.ease = res.ease;
      card.stability = res.stability;
      card.difficulty = res.difficulty;
      card.lapses = res.lapses;
      card.dueDate = res.dueDate;
      card.lastReviewed = now;
      if (rating == 1) card.recordFail(now: now);
      storage.saveCard(card);
      storage.appendReviewLog(
        ReviewLogEntry(
          cardKey: StorageService.buildCardKey(deckName, card.front),
          timestampMs: now.toUtc().millisecondsSinceEpoch,
          rating: rating,
          elapsedDays: elapsedDays,
          prevReps: prevReps,
          source: 'qcm',
        ),
      );
      statsProvider?.recordReview(rating: rating, wasNewCard: wasNewCard, nowOverride: now);
      final todayReviewedCount = statsProvider?.getStatsForDate(now).reviewedCount ?? 1;
      streakProvider.recordReview(
        nowOverride: now,
        todayReviewedCount: todayReviewedCount,
        minCardsForStreak: minCardsForStreak,
      );
    };

    // Phase 1 : Affichage immédiat du feedback vert/rouge sur les boutons (450ms)
    _phase1Timer?.cancel();
    _phase1Timer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      setState(() {
        _showBigCorrectAnswer = true;
      });

      // Phase 2 : Affichage de la bonne réponse en grand pour la durée configurée
      final durationMs = (settingsProvider.qcmGoodAnswerDuration * 1000).round();
      _phase2Timer?.cancel();
      _phase2Timer = Timer(Duration(milliseconds: durationMs), () async {
        if (!mounted) return;
        _flushPendingRating();

        if (!reviewProvider.isSessionFinished) {
          _loadChoicesForCurrentCard();
        } else {
          await _handleEndOfQueue();
        }
      });
    });
  }

  Future<void> _handleEndOfQueue() async {
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    if (reviewProvider.isBossMode) {
      if (reviewProvider.isBossDefeated || reviewProvider.isSessionFinished) {
        if (mounted) {
          setState(() {
            _wasBossVictory = true;
            _showBigCorrectAnswer = false;
          });
        }
      } else if (mounted) {
        _loadChoicesForCurrentCard();
      }
      return;
    }

    if (_isCheckingBoss) return;
    _isCheckingBoss = true;
    try {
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
          _loadChoicesForCurrentCard();
          return;
        }
      }
    } catch (_) {
      // Tests ou contexts sans StatsProvider
    } finally {
      _isCheckingBoss = false;
    }

    if (mounted) {
      setState(() {
        _showBigCorrectAnswer = false;
      });
    }
  }

  void _restartColle() {
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _pendingRateCallback = null;
    _pendingDisposePersist = null;
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    setState(() {
      _correctCount = 0;
      _totalAnswered = 0;
      _combo = 0;
      _bestSessionCombo = 0;
      _isNewQcmRecord = false;
      _wasBossVictory = false;
      _bossHitNonce = 0;
      _bossMissNonce = 0;
      _isAnswered = false;
      _selectedAnswer = null;
      _showBigCorrectAnswer = false;
      _zoomedChoice = null;
    });
    if (widget.sessionItems != null && widget.sessionItems!.isNotEmpty) {
      reviewProvider.initSession(
        items: widget.sessionItems,
        isRandomOrder: reviewProvider.isRandomOrder,
        directionMode: settingsProvider.cardDirectionMode,
      );
    } else {
      reviewProvider.initSession(
        cards: widget.poolCards,
        isRandomOrder: reviewProvider.isRandomOrder,
        directionMode: settingsProvider.cardDirectionMode,
      );
    }
    _loadChoicesForCurrentCard();
  }

  void _goToPreviousCard() {
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    if (!reviewProvider.canGoPrevious) return;
    HapticFeedback.lightImpact();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _flushPendingRating();
    reviewProvider.previousCard();
    _loadChoicesForCurrentCard();
  }

  void _goToNextCard() {
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    if (!reviewProvider.canGoNext) return;
    HapticFeedback.lightImpact();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _flushPendingRating();
    reviewProvider.nextCard();
    _loadChoicesForCurrentCard();
  }

  Future<void> _skipToTomorrow() async {
    HapticFeedback.lightImpact();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _pendingRateCallback = null;
    _pendingDisposePersist = null;

    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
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
    if (!reviewProvider.isSessionFinished) {
      _loadChoicesForCurrentCard();
    } else {
      await _handleEndOfQueue();
    }
  }

  Future<void> _openEditModal() async {
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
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
      _loadChoicesForCurrentCard();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: Duration(milliseconds: 1100),
          content: Text(
            '✏️ Carte modifiée et choix mis à jour !',
            style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold),
          ),
        ),
      );
    }
  }

  void _confirmDeleteCard() {
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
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
              _phase1Timer?.cancel();
              _phase2Timer?.cancel();
              _pendingRateCallback = null;
              _pendingDisposePersist = null;

              final storage = Provider.of<StorageService>(context, listen: false);
              final deckProvider = Provider.of<DeckProvider>(context, listen: false);
              await reviewProvider.deleteCurrentCard(storage: storage, deckProvider: deckProvider);

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Catppuccin.mantle,
                    duration: Duration(milliseconds: 1200),
                    content: Text('🗑️ Carte supprimée !', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
                  ),
                );

                if (!reviewProvider.isSessionFinished) {
                  _loadChoicesForCurrentCard();
                } else {
                  await _handleEndOfQueue();
                }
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.45), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11.5),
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
        child: _buildCompletionScreen(context, reviewProvider),
      );
    }

    final dirMode = reviewProvider.directionMode;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          Provider.of<DeckProvider>(context, listen: false).loadDecks();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: reviewProvider.isBossMode
              ? const Text(
                  '⚔️ DUEL DU BOSS',
                  style: TextStyle(
                    color: Catppuccin.red,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
                      color: reviewProvider.canGoPrevious ? Catppuccin.sky : Catppuccin.surface1,
                      tooltip: 'Question précédente',
                      onPressed: reviewProvider.canGoPrevious ? _goToPreviousCard : null,
                    ),
                    Text(
                      '${reviewProvider.progressNumber} / ${reviewProvider.totalInSession}',
                      style: const TextStyle(
                        color: Catppuccin.sky,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                      color: reviewProvider.canGoNext ? Catppuccin.sky : Catppuccin.surface1,
                      tooltip: 'Question suivante',
                      onPressed: reviewProvider.canGoNext ? _goToNextCard : null,
                    ),
                  ],
                ),
          actions: [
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
                if (!mounted) return;
                _loadChoicesForCurrentCard();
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
            IconButton(
              icon: Icon(
                Icons.shuffle_rounded,
                color: reviewProvider.isRandomOrder ? Catppuccin.mauve : Catppuccin.overlay,
              ),
              tooltip: reviewProvider.isRandomOrder ? 'Ordre aléatoire actif' : 'Activer l\'ordre aléatoire',
              onPressed: () {
                HapticFeedback.lightImpact();
                reviewProvider.toggleRandomOrder();
                _loadChoicesForCurrentCard();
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
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18.0, 10.0, 18.0, 18.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- BOSS HEADER OU ACTIONS RAPIDES + SÉRIE QCM ---
                if (reviewProvider.isBossMode) ...[
                  BossBattleHeader(
                    hpRemaining: reviewProvider.bossHpRemaining,
                    maxHp: reviewProvider.bossInitialCount,
                    cardFailCount: item.card.recentFailCount(),
                    hitNonce: _bossHitNonce,
                    missNonce: _bossMissNonce,
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!reviewProvider.isBossMode) ...[
                      _buildQuickActionChip(
                        icon: Icons.next_plan_outlined,
                        label: 'Demain',
                        color: Catppuccin.lavender,
                        onTap: _skipToTomorrow,
                      ),
                      const SizedBox(width: 6),
                      _buildQuickActionChip(
                        icon: Icons.edit_outlined,
                        label: 'Modifier',
                        color: Catppuccin.sky,
                        onTap: _openEditModal,
                      ),
                      const SizedBox(width: 6),
                      _buildQuickActionChip(
                        icon: Icons.delete_outline_rounded,
                        label: 'Supprimer',
                        color: Catppuccin.red,
                        onTap: _confirmDeleteCard,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: _combo > 0
                            ? Catppuccin.peach.withValues(alpha: 0.16)
                            : Catppuccin.surface0,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _combo > 0 ? Catppuccin.peach : Catppuccin.surface1,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        '🔥 ×$_combo',
                        style: TextStyle(
                          color: _combo > 0 ? Catppuccin.peach : Catppuccin.subtext,
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // --- QUESTION BOX AVEC ANIMATION DE TRANSITION ---
                Expanded(
                  flex: 4,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, animation) {
                      return SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.08, 0.0),
                          end: Offset.zero,
                        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    child: Container(
                      key: ValueKey('question_${item.instanceKey}_${item.isReversed}'),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Catppuccin.mantle,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: reviewProvider.isBossMode
                              ? Catppuccin.red
                              : (item.isReversed ? Catppuccin.mauve : Catppuccin.blue),
                          width: 4,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            offset: Offset(0, 8),
                            blurRadius: 15,
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          if (reviewProvider.isBossMode)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: Catppuccin.red.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                '⚔️ QUESTION BOSS',
                                style: TextStyle(
                                  color: Catppuccin.red,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            )
                          else if (item.isReversed)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: Catppuccin.mauve.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'VERSO 🔄',
                                style: TextStyle(
                                  color: Catppuccin.mauve,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Center(
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                child: AdaptiveText(
                                  item.displayFront,
                                  maxFontSize: 26,
                                  minFontSize: 16,
                                  maxLines: 8,
                                  fontWeight: FontWeight.w900,
                                  color: Catppuccin.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // --- ZONE DES RÉPONSES AVEC GESTION DU ZOOM LONG-PRESS ---
                Expanded(
                  flex: 5,
                  child: Stack(
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (child, animation) {
                          return SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.08, 0.0),
                              end: Offset.zero,
                            ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                            child: FadeTransition(opacity: animation, child: child),
                          );
                        },
                        child: _showBigCorrectAnswer
                            ? _buildBigCorrectAnswerBox()
                            : _buildChoicesColumn('${item.instanceKey}_${item.isReversed}'),
                      ),

                      if (_zoomedChoice != null)
                        Positioned.fill(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Catppuccin.mantle,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Catppuccin.mauve, width: 4.5),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  offset: Offset(0, 8),
                                  blurRadius: 20,
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.zoom_in, color: Catppuccin.mauve, size: 20),
                                    SizedBox(width: 8),
                                    Text(
                                      'Aperçu agrandi',
                                      style: TextStyle(
                                        color: Catppuccin.mauve,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Expanded(
                                  child: Center(
                                    child: AdaptiveText(
                                      _zoomedChoice!,
                                      maxFontSize: 28,
                                      minFontSize: 16,
                                      maxLines: 5,
                                      fontWeight: FontWeight.w900,
                                      color: Catppuccin.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Relâche pour revenir à la liste 👆',
                                  style: TextStyle(color: Catppuccin.overlay, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChoicesColumn(String keyId) {
    return Column(
      key: ValueKey('choices_$keyId'),
      children: [
        for (int i = 0; i < _currentChoices.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Expanded(
            child: _buildQcmChoiceButton(_currentChoices[i]),
          ),
        ],
      ],
    );
  }

  Widget _buildBigCorrectAnswerBox() {
    final isCorrect = _selectedAnswer?.trim() == _correctAnswer;
    final accentColor = isCorrect ? Catppuccin.green : Catppuccin.peach;

    return Container(
      key: const ValueKey('big_correct_answer'),
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Catppuccin.mantle,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: accentColor, width: 4),
        boxShadow: [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.25),
            offset: const Offset(0, 6),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isCorrect ? Icons.check_circle_rounded : Icons.lightbulb_outline_rounded,
                color: accentColor,
                size: 24,
              ),
              const SizedBox(width: 8),
              Text(
                isCorrect ? 'EXCELLENT ! 🎉' : 'BONNE RÉPONSE : 💡',
                style: TextStyle(
                  color: accentColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Center(
              child: AdaptiveText(
                _correctAnswer ?? '',
                maxFontSize: 28,
                minFontSize: 15,
                maxLines: 5,
                fontWeight: FontWeight.w900,
                color: Catppuccin.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQcmChoiceButton(String choice) {
    Color bg = Catppuccin.mantle;
    Color border = Catppuccin.surface0;
    Color textCol = Catppuccin.text;

    if (_isAnswered) {
      if (choice.trim() == _correctAnswer) {
        bg = Catppuccin.green;
        border = const Color(0xFF40A02B);
        textCol = Catppuccin.crust;
      } else if (choice == _selectedAnswer) {
        bg = Catppuccin.red;
        border = const Color(0xFFD20F39);
        textCol = Catppuccin.crust;
      }
    }

    return GestureDetector(
      onTap: _isAnswered ? null : () => _handleAnswer(choice),
      onLongPressStart: (_) {
        HapticFeedback.mediumImpact();
        setState(() => _zoomedChoice = choice);
      },
      onLongPressEnd: (_) {
        setState(() => _zoomedChoice = null);
      },
      onLongPressCancel: () {
        setState(() => _zoomedChoice = null);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 3),
          boxShadow: [
            BoxShadow(
              color: border.withValues(alpha: 0.35),
              offset: const Offset(0, 3),
              blurRadius: 0,
            ),
          ],
        ),
        child: Center(
          child: AdaptiveText(
            choice,
            maxFontSize: 18,
            minFontSize: 12,
            maxLines: 2,
            fontWeight: FontWeight.w800,
            color: textCol,
          ),
        ),
      ),
    );
  }

  Widget _buildCompletionScreen(BuildContext context, ReviewProvider reviewProvider) {
    final int scorePercent = _totalAnswered > 0
        ? ((_correctCount / _totalAnswered) * 100).round()
        : 100;

    String encouragement;
    Color scoreColor;

    if (scorePercent >= 90) {
      encouragement = '🤩 Parfait ! Tu maîtrises tes colles comme un chef !';
      scoreColor = Catppuccin.green;
    } else if (scorePercent >= 70) {
      encouragement = '👏 Très bon travail ! Tu es bien affûté !';
      scoreColor = Catppuccin.sky;
    } else if (scorePercent >= 50) {
      encouragement = '😊 Pas mal du tout ! Encore un petit effort.';
      scoreColor = Catppuccin.yellow;
    } else {
      encouragement = '💪 Ne baisse pas les bras, refais un tour de colle !';
      scoreColor = Catppuccin.peach;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _wasBossVictory ? '🏆 Boss Vaincu !' : 'Colle Terminée ! 🎯',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            color: _wasBossVictory ? Catppuccin.yellow : Catppuccin.sky,
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
              Text(
                _wasBossVictory ? '🏆 (*^‿^*) 🏆' : '🎉 (*^‿^*) 🎉',
                style: TextStyle(
                  fontSize: 48,
                  color: _wasBossVictory ? Catppuccin.yellow : Catppuccin.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (_isNewQcmRecord) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Catppuccin.peach,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '🔥 NOUVEAU RECORD SÉRIE QCM : ×$_bestSessionCombo !',
                    style: const TextStyle(
                      color: Catppuccin.crust,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Catppuccin.mantle,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: _wasBossVictory ? Catppuccin.yellow : Catppuccin.blue,
                    width: 3.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      offset: Offset(0, 8),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      _wasBossVictory ? 'Journée validée en beauté !' : 'Score de la Session',
                      style: const TextStyle(
                        color: Catppuccin.subtext,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '$_correctCount / $_totalAnswered',
                      style: TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.w900,
                        color: scoreColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$scorePercent% de réussite  •  🔥 Meilleure série : ×$_bestSessionCombo',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Catppuccin.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      encouragement,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Catppuccin.lavender,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 36),
              KawaiiButton.secondary(
                height: 52,
                onPressed: _restartColle,
                child: const Text('Recommencer la colle 🔄'),
              ),
              const SizedBox(height: 14),
              KawaiiButton(
                height: 52,
                onPressed: () {
                  Navigator.pop(context);
                  Provider.of<DeckProvider>(context, listen: false).loadDecks();
                },
                child: const Text('Retour à l\'accueil 🏠'),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}
