import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:isar/isar.dart';
import 'package:provider/provider.dart';
import '../models/flashcard.dart';
import '../models/review_item.dart';
import '../models/review_log.dart';
import '../providers/deck_provider.dart';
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

/// Mode Survie "Time Attack" :
/// Interface et ergonomie alignées sur le mode entraînement QCM (aperçu agrandi par appui long,
/// feedback 2 phases avec affichage en grand de la bonne réponse, actions rapides Demain / Modifier / Supprimer),
/// enrichies du chronomètre en direct qui se met en pause pendant la révélation et les modales,
/// et de la cohérence quota du jour + Boss Duel.
class TimeAttackScreen extends StatefulWidget {
  final List<ReviewItem> sessionItems;
  final List<Flashcard> poolCards;
  final Random? random;
  final bool isDailyQuotaSession;
  final List<Id> sessionDeckIds;
  final int prioritizeNewCardsCount;

  const TimeAttackScreen({
    super.key,
    required this.sessionItems,
    required this.poolCards,
    this.random,
    this.isDailyQuotaSession = false,
    this.sessionDeckIds = const [],
    this.prioritizeNewCardsCount = 0,
  });

  @override
  State<TimeAttackScreen> createState() => _TimeAttackScreenState();
}

class _TimeAttackScreenState extends State<TimeAttackScreen> {
  late final int _initialTimeMs;
  late final int _bonusSeconds;
  late final int _bonusTimeMs;

  late final Random _rng;
  late List<ReviewItem> _sessionItems;
  late List<Flashcard> _localPoolCards;
  late List<ReviewItem> _deckCycle;
  int _cursor = 0;
  int _questionNonce = 0;

  Timer? _tickTimer;
  Timer? _phase1Timer;
  Timer? _phase2Timer;
  Timer? _bonusPopupTimer;

  int _remainingMs = 0;
  bool _isGameOver = false;
  bool _isLocked = false;
  bool _isModalOpen = false;
  bool _showBigCorrectAnswer = false;
  bool _showBonusPopup = false;
  String? _zoomedChoice;

  int _score = 0;
  int _answeredCount = 0;
  int _combo = 0;
  int _bestCombo = 0;
  bool _isNewRecord = false;

  bool _isBossPhase = false;
  bool _isCheckingBoss = false;
  bool _wasBossVictory = false;
  bool _didFinishDailyQuota = false;
  int _bossTotalCount = 0;
  int _bossRemainingCount = 0;
  int _bossHitNonce = 0;
  int _bossMissNonce = 0;
  int _requeueSeq = 0;

  List<String> _currentChoices = [];
  final Set<String> _eliminatedChoices = {};
  bool _hasFailedCurrentCard = false;
  String? _selectedAnswer;
  String? _correctAnswer;
  late CardDirectionMode _directionMode;

  bool get _isTimerPaused => _isLocked || _isModalOpen;

  @override
  void initState() {
    super.initState();
    _rng = widget.random ?? Random();
    _sessionItems = List<ReviewItem>.from(widget.sessionItems);
    _localPoolCards = List<Flashcard>.from(widget.poolCards);

    final settings = Provider.of<SettingsProvider>(context, listen: false);
    _initialTimeMs = settings.timeAttackInitialSeconds * 1000;
    _bonusSeconds = settings.timeAttackBonusSeconds;
    _bonusTimeMs = _bonusSeconds * 1000;
    _remainingMs = _initialTimeMs;
    _directionMode = settings.cardDirectionMode;

    _rebuildDeckCycle();
    _loadCurrentChoices();
    _startTicker();
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _bonusPopupTimer?.cancel();
    super.dispose();
  }

  void _rebuildDeckCycle() {
    _deckCycle = _sessionItems.map((item) {
      final isRev = switch (_directionMode) {
        CardDirectionMode.normal => false,
        CardDirectionMode.reversed => true,
        CardDirectionMode.random => _rng.nextBool(),
      };
      return item.copyWith(isReversed: isRev);
    }).toList();
    if (widget.random == null) {
      if (widget.isDailyQuotaSession && widget.prioritizeNewCardsCount > 0 && _deckCycle.isNotEmpty) {
        final pinCount = min(widget.prioritizeNewCardsCount, _deckCycle.length);
        final pinned = _deckCycle.sublist(0, pinCount)..shuffle(_rng);
        final rest = _deckCycle.sublist(pinCount)..shuffle(_rng);
        _deckCycle = [...pinned, ...rest];
      } else {
        _deckCycle.shuffle(_rng);
      }
    }
    _cursor = 0;
  }

  ReviewItem get _currentItem => _deckCycle[_cursor];

  void _loadCurrentChoices() {
    if (_deckCycle.isEmpty) return;
    final item = _currentItem;
    String answerOf(Flashcard c) => (item.isReversed ? c.front : c.back).trim();

    final correct = answerOf(item.card);
    final Set<String> distractors = {};

    final shuffledItems = List<ReviewItem>.from(_deckCycle)..shuffle(_rng);
    for (final candidate in shuffledItems) {
      final a = answerOf(candidate.card);
      if (a != correct && a.isNotEmpty) {
        distractors.add(a);
      }
      if (distractors.length >= 3) break;
    }

    if (distractors.length < 3) {
      final shuffledPool = List<Flashcard>.from(_localPoolCards)..shuffle(_rng);
      for (final c in shuffledPool) {
        final a = answerOf(c);
        if (a != correct && a.isNotEmpty) {
          distractors.add(a);
        }
        if (distractors.length >= 3) break;
      }
    }

    final choices = <String>[correct, ...distractors.take(3)]..shuffle(_rng);
    setState(() {
      _currentChoices = choices;
      _correctAnswer = correct;
      _eliminatedChoices.clear();
      _hasFailedCurrentCard = false;
      _selectedAnswer = null;
      _isLocked = false;
      _showBigCorrectAnswer = false;
      _zoomedChoice = null;
    });
  }

  Future<void> _advanceToNextCard() async {
    if (!mounted || _isGameOver) return;
    if (_deckCycle.isEmpty) {
      await _finishGame();
      return;
    }
    _cursor++;
    if (_cursor >= _deckCycle.length) {
      if (widget.isDailyQuotaSession) {
        if (_isBossPhase) {
          await _finishGame(wasBossVictory: true);
          return;
        }
        await _handleEndOfQuotaCycle();
        return;
      }
      _rebuildDeckCycle();
    }
    _questionNonce++;
    _loadCurrentChoices();
  }

  Future<void> _handleEndOfQuotaCycle() async {
    if (_isCheckingBoss) return;
    _isCheckingBoss = true;
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final statsProvider = Provider.of<StatsProvider>(context, listen: false);
      final deckProvider = Provider.of<DeckProvider>(context, listen: false);

      if (!statsProvider.todayBossCompleted) {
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
            directionMode: _directionMode,
          );
          setState(() {
            _isBossPhase = true;
            _deckCycle = bossItems;
            _cursor = 0;
            _bossTotalCount = bossItems.length;
            _bossRemainingCount = bossItems.length;
            _questionNonce++;
          });
          _loadCurrentChoices();
          return;
        }
      }
    } finally {
      _isCheckingBoss = false;
    }

    if (mounted) {
      await _finishGame(wasQuotaCompleted: true);
    }
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || _isGameOver || _isTimerPaused) return;
      if (_remainingMs <= 100) {
        _finishGame();
      } else {
        setState(() {
          _remainingMs -= 100;
        });
      }
    });
  }

  Future<void> _finishGame({
    bool wasBossVictory = false,
    bool wasQuotaCompleted = false,
  }) async {
    _tickTimer?.cancel();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _bonusPopupTimer?.cancel();
    if (_isGameOver) return;

    setState(() {
      if (!wasBossVictory && !wasQuotaCompleted) {
        _remainingMs = 0;
      }
      _wasBossVictory = wasBossVictory;
      _didFinishDailyQuota = wasQuotaCompleted || wasBossVictory;
      _isGameOver = true;
      _isLocked = false;
      _isModalOpen = false;
      _showBigCorrectAnswer = false;
      _zoomedChoice = null;
    });

    final statsProvider = Provider.of<StatsProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);

    final isRecord = await statsProvider.recordTimeAttackScore(_score);
    await settingsProvider.updateBestTimeAttackScore(_score);

    if (!mounted) return;
    if (isRecord) {
      setState(() {
        _isNewRecord = true;
      });
    }
  }

  void _handleAnswer(String choice) {
    if (_isLocked || _isGameOver || _eliminatedChoices.contains(choice)) return;

    final storage = Provider.of<StorageService>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final streakProvider = Provider.of<StreakProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    final item = _currentItem;
    final card = item.card;
    final now = DateTime.now();
    final isCorrect = choice.trim() == _correctAnswer;
    final wrongMode = settingsProvider.timeAttackWrongAnswerMode;
    final isRetryMode =
        wrongMode == TimeAttackWrongAnswerMode.retryUntilCorrect;

    // En mode « Réessayer jusqu'à trouver », on enregistre l'échec FSRS (rating 1)
    // une seule fois dès le premier essai erroné, puis on laisse l'utilisateur
    // continuer jusqu'à trouver la bonne réponse sans double pénalité.
    final shouldRecordFsrs = !(isCorrect && _hasFailedCurrentCard) &&
        !(!isCorrect && isRetryMode && _hasFailedCurrentCard);

    if (shouldRecordFsrs) {
      final wasNewCard = card.reps == 0;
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
      final rating = isCorrect ? 4 : 1;

      final today = DateTime(now.year, now.month, now.day);
      final dueDay =
          DateTime(card.dueDate.year, card.dueDate.month, card.dueDate.day);
      final isCardDue = !dueDay.isAfter(today);

      if (!_isBossPhase || !isCorrect || isCardDue) {
        final result = FsrsService.calculateNextReview(
          reps: card.reps,
          interval: card.interval,
          ease: card.ease,
          stability: card.hasFsrsState ? card.stability : null,
          difficulty: card.hasFsrsState ? card.difficulty : null,
          lapses: card.lapses,
          lastReviewed: card.lastReviewed,
          rating: rating,
          desiredRetention: settingsProvider.desiredRetention,
          maxIntervalDays: settingsProvider.maxIntervalDays,
          weights: settingsProvider.fsrsWeights,
          referenceTime: now,
        );
        card.reps = result.reps;
        card.interval = result.interval;
        card.ease = result.ease;
        card.stability = result.stability;
        card.difficulty = result.difficulty;
        card.lapses = result.lapses;
        card.dueDate = result.dueDate;
        card.lastReviewed = now;
      } else {
        card.ease =
            double.parse((card.ease + 0.05).clamp(1.3, 3.0).toStringAsFixed(2));
        if (card.hasFsrsState) {
          card.difficulty = (card.difficulty - 0.15).clamp(1.0, 10.0);
        }
        card.lastReviewed = now;
      }
      if (!isCorrect) {
        card.recordFail(now: now);
      }

      storage.saveCard(card);
      storage.appendReviewLog(
        ReviewLogEntry(
          cardKey: StorageService.buildCardKey(deckName, card.front),
          timestampMs: now.toUtc().millisecondsSinceEpoch,
          rating: rating,
          elapsedDays: elapsedDays,
          prevReps: prevReps,
          source: _isBossPhase ? 'boss' : 'time_attack',
        ),
      );
      statsProvider.recordReview(
          rating: rating, wasNewCard: wasNewCard, nowOverride: now);
      final todayReviewed = statsProvider.getStatsForDate(now).reviewedCount;
      streakProvider.recordReview(
        nowOverride: now,
        todayReviewedCount: todayReviewed,
        minCardsForStreak: settingsProvider.minCardsForStreak,
      );
    }

    if (!isCorrect && isRetryMode) {
      HapticFeedback.mediumImpact();
      final isFirstFail = !_hasFailedCurrentCard;
      setState(() {
        _eliminatedChoices.add(choice);
        _zoomedChoice = null;
        if (isFirstFail) {
          _hasFailedCurrentCard = true;
          _answeredCount++;
          _combo = 0;
          if (_isBossPhase) {
            _bossMissNonce++;
          }
        }
      });
      return;
    }

    if (_isBossPhase) {
      if (isCorrect) {
        _bossRemainingCount = max(0, _bossRemainingCount - 1);
        _bossHitNonce++;
        if (_bossRemainingCount == 0) {
          statsProvider.recordBossVictory(nowOverride: now);
        }
      } else {
        _bossMissNonce++;
        _deckCycle.add(
          item.copyWith(instanceKey: '${card.id}_ta_boss_retry_${++_requeueSeq}'),
        );
      }
    }

    if (isCorrect) {
      HapticFeedback.lightImpact();
      _bonusPopupTimer?.cancel();
      final countAsCleanWin = !_hasFailedCurrentCard;
      setState(() {
        _isLocked = true;
        _zoomedChoice = null;
        _selectedAnswer = choice;
        if (countAsCleanWin) {
          if (_bonusTimeMs > 0) {
            _remainingMs += _bonusTimeMs;
            _showBonusPopup = true;
          }
          _score++;
          _answeredCount++;
          _combo++;
          if (_combo > _bestCombo) _bestCombo = _combo;
        }
      });
      if (countAsCleanWin && _bonusTimeMs > 0) {
        _bonusPopupTimer = Timer(const Duration(milliseconds: 700), () {
          if (mounted) setState(() => _showBonusPopup = false);
        });
      }
    } else {
      HapticFeedback.mediumImpact();
      setState(() {
        _isLocked = true;
        _zoomedChoice = null;
        _selectedAnswer = choice;
        _answeredCount++;
        _combo = 0;
      });
    }

    // Phase 1 (450ms) : feedback vert/rouge sur les choix (chrono en pause)
    final durationMs = (settingsProvider.qcmGoodAnswerDuration * 1000).round();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _phase1Timer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || _isGameOver) return;
      setState(() {
        _showBigCorrectAnswer = true;
      });

      // Phase 2 (durée QCM configurée, ~1s) : grande carte bonne réponse (chrono en pause)
      _phase2Timer = Timer(Duration(milliseconds: durationMs), () {
        if (!mounted || _isGameOver) return;
        _advanceToNextCard();
      });
    });
  }

  Future<void> _skipToTomorrow() async {
    if (_isLocked || _isGameOver || _deckCycle.isEmpty) return;
    HapticFeedback.lightImpact();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();

    final storage = Provider.of<StorageService>(context, listen: false);
    final card = _currentItem.card;
    final now = DateTime.now();
    card.dueDate = DateTime(now.year, now.month, now.day + 1);
    await storage.saveCard(card);

    if (!mounted) return;
    _sessionItems.removeWhere((item) => item.card.id == card.id);
    _deckCycle.removeWhere((item) => item.card.id == card.id);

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

    if (_deckCycle.isEmpty) {
      await _finishGame();
      return;
    }
    _cursor = _cursor % _deckCycle.length;
    _questionNonce++;
    _loadCurrentChoices();
  }

  Future<void> _openEditModal() async {
    if (_isLocked || _isGameOver || _deckCycle.isEmpty) return;
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();

    final item = _currentItem;
    final storage = Provider.of<StorageService>(context, listen: false);
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);

    setState(() {
      _isModalOpen = true;
      _zoomedChoice = null;
    });

    bool? saved;
    try {
      saved = await EditCardModal.show(
        context,
        initialFront: item.card.front,
        initialBack: item.card.back,
        isReversedDisplay: item.isReversed,
        onSave: (newFront, newBack) async {
          item.card.front = newFront.trim();
          item.card.back = newBack.trim();
          await deckProvider.updateCard(item.card);
          await storage.saveCard(item.card);
        },
      );
    } finally {
      if (mounted) {
        setState(() => _isModalOpen = false);
      }
    }

    if (saved == true && mounted && !_isGameOver) {
      _loadCurrentChoices();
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

  Future<void> _confirmDeleteCard() async {
    if (_isLocked || _isGameOver || _deckCycle.isEmpty) return;
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();

    final card = _currentItem.card;
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);

    setState(() {
      _isModalOpen = true;
      _zoomedChoice = null;
    });

    bool deleted = false;
    try {
      await showDialog<void>(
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
                await deckProvider.deleteCard(card.id);
                deleted = true;
              },
              child: const Text('Supprimer 🗑️', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isModalOpen = false);
      }
    }

    if (!mounted || !deleted || _isGameOver) return;

    _sessionItems.removeWhere((item) => item.card.id == card.id);
    _deckCycle.removeWhere((item) => item.card.id == card.id);
    _localPoolCards.removeWhere((c) => c.id == card.id);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Catppuccin.mantle,
        duration: Duration(milliseconds: 1200),
        content: Text('🗑️ Carte supprimée !', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
      ),
    );

    if (_deckCycle.isEmpty) {
      await _finishGame();
      return;
    }
    _cursor = _cursor % _deckCycle.length;
    _questionNonce++;
    _loadCurrentChoices();
  }

  void _restartGame() {
    HapticFeedback.lightImpact();
    _tickTimer?.cancel();
    _phase1Timer?.cancel();
    _phase2Timer?.cancel();
    _bonusPopupTimer?.cancel();
    _sessionItems = List<ReviewItem>.from(widget.sessionItems);
    _localPoolCards = List<Flashcard>.from(widget.poolCards);
    setState(() {
      _remainingMs = _initialTimeMs;
      _isGameOver = false;
      _isLocked = false;
      _isModalOpen = false;
      _showBigCorrectAnswer = false;
      _showBonusPopup = false;
      _zoomedChoice = null;
      _score = 0;
      _answeredCount = 0;
      _combo = 0;
      _bestCombo = 0;
      _isNewRecord = false;
      _isBossPhase = false;
      _wasBossVictory = false;
      _didFinishDailyQuota = false;
      _bossTotalCount = 0;
      _bossRemainingCount = 0;
      _bossHitNonce = 0;
      _bossMissNonce = 0;
      _requeueSeq = 0;
      _questionNonce = 0;
    });
    _rebuildDeckCycle();
    _loadCurrentChoices();
    _startTicker();
  }

  String _formatTimer(int ms) {
    final totalTenths = (ms / 100).ceil().clamp(0, 99999);
    final totalSeconds = totalTenths ~/ 10;
    final tenths = totalTenths % 10;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.$tenths';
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
    if (_isGameOver || _deckCycle.isEmpty) {
      return _buildGameOverScreen();
    }

    final double progress = (_initialTimeMs > 0 ? _remainingMs / _initialTimeMs : 0.0).clamp(0.0, 1.0);
    final int warnRedMs = min(15000, (_initialTimeMs * 0.15).round());
    final int warnPeachMs = min(40000, (_initialTimeMs * 0.35).round());
    final Color timerColor = _remainingMs <= warnRedMs
        ? Catppuccin.red
        : _remainingMs <= warnPeachMs
            ? Catppuccin.peach
            : Catppuccin.green;

    final item = _currentItem;
    final transitionKey = '${item.instanceKey}_${item.isReversed}_$_questionNonce';

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          Provider.of<DeckProvider>(context, listen: false).loadDecks();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Time Attack ⏱️',
            style: TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.w900),
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                if (_isLocked) return;
                HapticFeedback.lightImpact();
                setState(() {
                  _directionMode = _directionMode.next;
                });
                Provider.of<SettingsProvider>(context, listen: false)
                    .setCardDirectionMode(_directionMode);
                _rebuildDeckCycle();
                _questionNonce++;
                _loadCurrentChoices();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: Catppuccin.mantle,
                    duration: const Duration(milliseconds: 900),
                    content: Text(
                      '${_directionMode.emoji} Sens : ${_directionMode.label}',
                      style: const TextStyle(color: Catppuccin.lavender, fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              },
              icon: Text(_directionMode.emoji, style: const TextStyle(fontSize: 15)),
              label: Text(
                _directionMode.shortLabel,
                style: TextStyle(
                  color: _directionMode == CardDirectionMode.normal
                      ? Catppuccin.overlay
                      : Catppuccin.lavender,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(right: 10.0, left: 2.0),
              child: Center(
                child: Text(
                  "(ง'̀-'́)ง",
                  style: TextStyle(
                    color: Catppuccin.peach,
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
                // --- BANDEAU CHRONO COMPACT + SCORE / COMBO ---
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Catppuccin.mantle,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _isTimerPaused ? Catppuccin.sky : timerColor,
                      width: 2.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            _formatTimer(_remainingMs),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: timerColor,
                            ),
                          ),
                          if (_isTimerPaused) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Catppuccin.sky.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Catppuccin.sky),
                              ),
                              child: const Text(
                                '⏸',
                                style: TextStyle(
                                  color: Catppuccin.sky,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          AnimatedOpacity(
                            duration: const Duration(milliseconds: 180),
                            opacity: _showBonusPopup ? 1.0 : 0.0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Catppuccin.green,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '+${_bonusSeconds}s ⚡',
                                style: const TextStyle(
                                  color: Catppuccin.crust,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Catppuccin.surface0,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '🎯 $_score  •  🔥 ×$_combo',
                              style: const TextStyle(
                                color: Catppuccin.text,
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: Catppuccin.surface0,
                          valueColor: AlwaysStoppedAnimation<Color>(timerColor),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // --- BOSS HEADER OU FINE BARRE D'ACTIONS RAPIDES ---
                if (_isBossPhase) ...[
                  BossBattleHeader(
                    hpRemaining: _bossRemainingCount,
                    maxHp: _bossTotalCount,
                    cardFailCount: item.card.recentFailCount(),
                    hitNonce: _bossHitNonce,
                    missNonce: _bossMissNonce,
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildQuickActionChip(
                        icon: Icons.next_plan_outlined,
                        label: 'Demain',
                        color: Catppuccin.lavender,
                        onTap: _skipToTomorrow,
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionChip(
                        icon: Icons.edit_outlined,
                        label: 'Modifier',
                        color: Catppuccin.sky,
                        onTap: _openEditModal,
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionChip(
                        icon: Icons.delete_outline_rounded,
                        label: 'Supprimer',
                        color: Catppuccin.red,
                        onTap: _confirmDeleteCard,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],

                // --- QUESTION BOX AVEC ANIMATION DE TRANSITION (IDENTIQUE AU MODE QCM) ---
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
                      key: ValueKey('question_$transitionKey'),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Catppuccin.mantle,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: _isBossPhase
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
                          if (_isBossPhase)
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

                // --- ZONE DES RÉPONSES + GRANDE RÉPONSE + ZOOM LONG-PRESS ---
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
                            : _buildChoicesColumn(transitionKey),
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
                                    child: SingleChildScrollView(
                                      physics: const BouncingScrollPhysics(),
                                      child: AdaptiveText(
                                        _zoomedChoice!,
                                        maxFontSize: 28,
                                        minFontSize: 15,
                                        maxLines: 12,
                                        fontWeight: FontWeight.w900,
                                        color: Catppuccin.text,
                                      ),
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
            child: _buildChoiceButton(_currentChoices[i]),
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
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: AdaptiveText(
                  _correctAnswer ?? '',
                  maxFontSize: 28,
                  minFontSize: 15,
                  maxLines: 8,
                  fontWeight: FontWeight.w900,
                  color: Catppuccin.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChoiceButton(String choice) {
    Color bg = Catppuccin.mantle;
    Color border = Catppuccin.surface0;
    Color textCol = Catppuccin.text;
    final isEliminated = _eliminatedChoices.contains(choice);

    if (_isLocked) {
      if (choice.trim() == _correctAnswer) {
        bg = Catppuccin.green;
        border = const Color(0xFF40A02B);
        textCol = Catppuccin.crust;
      } else if (choice == _selectedAnswer) {
        bg = Catppuccin.red;
        border = const Color(0xFFD20F39);
        textCol = Catppuccin.crust;
      } else if (isEliminated) {
        bg = Catppuccin.red.withValues(alpha: 0.14);
        border = Catppuccin.red.withValues(alpha: 0.45);
        textCol = Catppuccin.subtext;
      }
    } else if (isEliminated) {
      bg = Catppuccin.red.withValues(alpha: 0.16);
      border = Catppuccin.red.withValues(alpha: 0.6);
      textCol = Catppuccin.subtext;
    }

    final isDisabled = _isLocked || isEliminated;

    return GestureDetector(
      onTap: isDisabled ? null : () => _handleAnswer(choice),
      onLongPressStart: (_) {
        if (isDisabled) return;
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

  Widget _buildGameOverScreen() {
    final accuracy = _answeredCount == 0
        ? 0
        : ((_score / _answeredCount) * 100).round();
    final bestScore = Provider.of<StatsProvider>(context).allTimeBestTimeAttackScore;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          Provider.of<DeckProvider>(context, listen: false).loadDecks();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Time Attack — Terminé !',
            style: TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.w900),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _wasBossVictory
                      ? '🏆 VICTOIRE BOSS ! 🏆'
                      : _didFinishDailyQuota
                          ? '🎯 Quota du jour terminé !'
                          : '⏱️ Temps écoulé !',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: _wasBossVictory
                        ? Catppuccin.yellow
                        : _didFinishDailyQuota
                            ? Catppuccin.green
                            : Catppuccin.peach,
                  ),
                ),
                if (_isNewRecord) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Catppuccin.yellow,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      '🏆 NOUVEAU RECORD PERSONNEL !',
                      style: TextStyle(
                        color: Catppuccin.crust,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Catppuccin.mantle,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: Catppuccin.peach, width: 3.5),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '$_score pts',
                        style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.green,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          Column(
                            children: [
                              Text('$accuracy%', style: const TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.w900, fontSize: 18)),
                              const Text('Précision', style: TextStyle(color: Catppuccin.subtext, fontSize: 12)),
                            ],
                          ),
                          Column(
                            children: [
                              Text('×$_bestCombo', style: const TextStyle(color: Catppuccin.mauve, fontWeight: FontWeight.w900, fontSize: 18)),
                              const Text('Meilleur combo', style: TextStyle(color: Catppuccin.subtext, fontSize: 12)),
                            ],
                          ),
                          Column(
                            children: [
                              Text('$bestScore', style: const TextStyle(color: Catppuccin.yellow, fontWeight: FontWeight.w900, fontSize: 18)),
                              const Text('Record 🏆', style: TextStyle(color: Catppuccin.subtext, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                KawaiiButton.secondary(
                  height: 52,
                  onPressed: _restartGame,
                  child: const Text('Rejouer 🔥'),
                ),
                const SizedBox(height: 12),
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
