import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../widgets/kawaii_button.dart';

/// Mode Survie "Time Attack" :
/// Durée initiale et bonus par bonne réponse configurables dans les réglages.
/// Met à jour FSRS (rating 4 sur bonne réponse, rating 1 + failTimestamp sur erreur),
/// la streak quotidienne et les statistiques + record personnel.
class TimeAttackScreen extends StatefulWidget {
  final List<ReviewItem> sessionItems;
  final List<Flashcard> poolCards;
  final Random? random;

  const TimeAttackScreen({
    super.key,
    required this.sessionItems,
    required this.poolCards,
    this.random,
  });

  @override
  State<TimeAttackScreen> createState() => _TimeAttackScreenState();
}

class _TimeAttackScreenState extends State<TimeAttackScreen> {
  late final int _initialTimeMs;
  late final int _bonusSeconds;
  late final int _bonusTimeMs;

  late final Random _rng;
  late List<ReviewItem> _deckCycle;
  int _cursor = 0;

  Timer? _tickTimer;
  Timer? _feedbackTimer;
  Timer? _bonusPopupTimer;

  int _remainingMs = 0;
  bool _isGameOver = false;
  bool _isLocked = false;
  bool _showBonusPopup = false;

  int _score = 0;
  int _answeredCount = 0;
  int _combo = 0;
  int _bestCombo = 0;
  bool _isNewRecord = false;

  List<String> _currentChoices = [];
  String? _selectedAnswer;
  String? _correctAnswer;
  late CardDirectionMode _directionMode;

  @override
  void initState() {
    super.initState();
    _rng = widget.random ?? Random();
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
    _feedbackTimer?.cancel();
    _bonusPopupTimer?.cancel();
    super.dispose();
  }

  void _rebuildDeckCycle() {
    _deckCycle = widget.sessionItems.map((item) {
      final isRev = switch (_directionMode) {
        CardDirectionMode.normal => false,
        CardDirectionMode.reversed => true,
        CardDirectionMode.random => _rng.nextBool(),
      };
      return item.copyWith(isReversed: isRev);
    }).toList();
    if (widget.random == null) {
      _deckCycle.shuffle(_rng);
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
      final shuffledPool = List<Flashcard>.from(widget.poolCards)..shuffle(_rng);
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
      _selectedAnswer = null;
      _isLocked = false;
    });
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || _isGameOver) return;
      if (_remainingMs <= 100) {
        _finishGame();
      } else {
        setState(() {
          _remainingMs -= 100;
        });
      }
    });
  }

  Future<void> _finishGame() async {
    _tickTimer?.cancel();
    _feedbackTimer?.cancel();
    _bonusPopupTimer?.cancel();
    if (_isGameOver) return;

    setState(() {
      _remainingMs = 0;
      _isGameOver = true;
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
    if (_isLocked || _isGameOver) return;

    final storage = Provider.of<StorageService>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final streakProvider = Provider.of<StreakProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    final item = _currentItem;
    final card = item.card;
    final now = DateTime.now();
    final isCorrect = choice.trim() == _correctAnswer;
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

    // Mise à jour FSRS immédiate + streak + stats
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
        source: 'time_attack',
      ),
    );
    statsProvider.recordReview(rating: rating, wasNewCard: wasNewCard, nowOverride: now);
    final todayReviewed = statsProvider.getStatsForDate(now).reviewedCount;
    streakProvider.recordReview(
      nowOverride: now,
      todayReviewedCount: todayReviewed,
      minCardsForStreak: settingsProvider.minCardsForStreak,
    );

    if (isCorrect) {
      HapticFeedback.lightImpact();
      _bonusPopupTimer?.cancel();
      setState(() {
        _isLocked = true;
        _selectedAnswer = choice;
        if (_bonusTimeMs > 0) {
          _remainingMs += _bonusTimeMs;
          _showBonusPopup = true;
        }
        _score++;
        _answeredCount++;
        _combo++;
        if (_combo > _bestCombo) _bestCombo = _combo;
      });
      if (_bonusTimeMs > 0) {
        _bonusPopupTimer = Timer(const Duration(milliseconds: 700), () {
          if (mounted) setState(() => _showBonusPopup = false);
        });
      }
    } else {
      HapticFeedback.mediumImpact();
      setState(() {
        _isLocked = true;
        _selectedAnswer = choice;
        _answeredCount++;
        _combo = 0;
      });
    }

    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(Duration(milliseconds: isCorrect ? 220 : 550), () {
      if (!mounted || _isGameOver) return;
      _cursor++;
      if (_cursor >= _deckCycle.length) {
        _rebuildDeckCycle();
      }
      _loadCurrentChoices();
    });
  }

  void _restartGame() {
    HapticFeedback.lightImpact();
    _tickTimer?.cancel();
    _feedbackTimer?.cancel();
    _bonusPopupTimer?.cancel();
    setState(() {
      _remainingMs = _initialTimeMs;
      _isGameOver = false;
      _isLocked = false;
      _showBonusPopup = false;
      _score = 0;
      _answeredCount = 0;
      _combo = 0;
      _bestCombo = 0;
      _isNewRecord = false;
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

  @override
  Widget build(BuildContext context) {
    if (_isGameOver) {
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
              ),
              onPressed: () {
                HapticFeedback.lightImpact();
                setState(() {
                  _directionMode = _directionMode.next;
                });
                Provider.of<SettingsProvider>(context, listen: false)
                    .setCardDirectionMode(_directionMode);
                _rebuildDeckCycle();
                _loadCurrentChoices();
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
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- HEADER ARCADE CHRONO + COMBO ---
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Catppuccin.mantle,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: timerColor, width: 2.5),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            _formatTimer(_remainingMs),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: timerColor,
                            ),
                          ),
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
                                  fontSize: 13,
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
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: Catppuccin.surface0,
                          valueColor: AlwaysStoppedAnimation<Color>(timerColor),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // --- QUESTION ---
                Expanded(
                  flex: 4,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Catppuccin.mantle,
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: item.isReversed ? Catppuccin.mauve : Catppuccin.peach,
                        width: 3.5,
                      ),
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: AdaptiveText(
                          item.displayFront,
                          maxFontSize: 25,
                          minFontSize: 16,
                          maxLines: 6,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.text,
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // --- 4 CHOIX ---
                Expanded(
                  flex: 5,
                  child: Column(
                    children: [
                      for (int i = 0; i < _currentChoices.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        Expanded(
                          child: _buildChoiceButton(_currentChoices[i]),
                        ),
                      ],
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

  Widget _buildChoiceButton(String choice) {
    Color bg = Catppuccin.mantle;
    Color border = Catppuccin.surface0;
    Color textCol = Catppuccin.text;

    if (_isLocked) {
      if (choice.trim() == _correctAnswer) {
        bg = Catppuccin.green;
        border = Catppuccin.green;
        textCol = Catppuccin.crust;
      } else if (choice == _selectedAnswer) {
        bg = Catppuccin.red;
        border = Catppuccin.red;
        textCol = Catppuccin.crust;
      }
    }

    return GestureDetector(
      onTap: _isLocked ? null : () => _handleAnswer(choice),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 3),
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
                const Text(
                  '⏱️ Temps écoulé !',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Catppuccin.peach,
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
