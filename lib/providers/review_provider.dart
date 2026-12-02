import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/deck.dart';
import '../models/flashcard.dart';
import '../models/review_item.dart';
import '../models/review_log.dart';
import '../services/fsrs_service.dart';
import '../services/storage_service.dart';
import 'deck_provider.dart';
import 'stats_provider.dart';
import 'streak_provider.dart';

class ReviewProvider with ChangeNotifier {
  final Random? random;
  ReviewProvider({this.random});

  List<ReviewItem> _reviewQueue = [];
  int _currentIndex = 0;
  bool _isFlipped = false;
  bool _hasRevealedCurrentCard = false;
  bool _isRandomOrder = false;
  CardDirectionMode _directionMode = CardDirectionMode.normal;
  int _cardTransitionEpoch = 0;
  int _requeueSeq = 0;

  // État Boss Duel de fin de session
  bool _isBossMode = false;
  int _bossInitialCount = 0;
  int _bossDefeatedCount = 0;

  List<Flashcard> get reviewQueue => _reviewQueue.map((e) => e.card).toList();
  List<ReviewItem> get reviewItems => List.unmodifiable(_reviewQueue);
  int get currentIndex => _currentIndex;
  bool get isFlipped => _isFlipped;
  bool get hasRevealedCurrentCard => _hasRevealedCurrentCard;
  bool get isRandomOrder => _isRandomOrder;
  CardDirectionMode get directionMode => _directionMode;
  int get cardTransitionEpoch => _cardTransitionEpoch;

  bool get isBossMode => _isBossMode;
  int get bossInitialCount => _bossInitialCount;
  int get bossDefeatedCount => _bossDefeatedCount;
  int get bossHpRemaining => (_bossInitialCount - _bossDefeatedCount).clamp(0, _bossInitialCount);
  bool get isBossDefeated => _isBossMode && _bossInitialCount > 0 && _bossDefeatedCount >= _bossInitialCount;

  ReviewItem? get currentItem =>
      (_currentIndex >= 0 && _currentIndex < _reviewQueue.length)
          ? _reviewQueue[_currentIndex]
          : null;

  Flashcard? get currentCard => currentItem?.card;

  bool get isSessionFinished => _currentIndex >= _reviewQueue.length;
  int get totalInSession => _reviewQueue.length;
  int get progressNumber => _currentIndex + 1;

  bool get canGoPrevious => _currentIndex > 0;
  bool get canGoNext => _currentIndex < _reviewQueue.length - 1;

  Random get _rng => random ?? Random();

  /// Recule à la carte précédente dans la session
  void previousCard() {
    if (!canGoPrevious) return;
    _currentIndex--;
    _resetFlipForNewCard();
    notifyListeners();
  }

  /// Avance à la carte suivante dans la session
  void nextCard() {
    if (!canGoNext) return;
    _currentIndex++;
    _resetFlipForNewCard();
    notifyListeners();
  }

  void _resetFlipForNewCard() {
    _isFlipped = false;
    _hasRevealedCurrentCard = false;
    _cardTransitionEpoch++;
  }

  /// Supprime définitivement la carte courante de la base et toutes ses occurrences de la file
  Future<void> deleteCurrentCard({
    required StorageService storage,
    DeckProvider? deckProvider,
  }) async {
    final card = currentCard;
    if (card == null) return;

    final cardId = card.id;
    if (deckProvider != null) {
      await deckProvider.deleteCard(cardId);
    } else {
      await storage.deleteCard(cardId);
    }

    int removedBefore = 0;
    for (int i = 0; i < _currentIndex && i < _reviewQueue.length; i++) {
      if (_reviewQueue[i].card.id == cardId) {
        removedBefore++;
      }
    }
    _reviewQueue.removeWhere((item) => item.card.id == cardId);
    _currentIndex = (_currentIndex - removedBefore).clamp(0, _reviewQueue.length);
    if (_currentIndex >= _reviewQueue.length && _reviewQueue.isNotEmpty) {
      _currentIndex = _reviewQueue.length - 1;
    }
    _resetFlipForNewCard();

    notifyListeners();
  }

  /// Met à jour le recto et le verso de la carte courante sans perturber la file de révision
  Future<void> updateCurrentCard({
    required String front,
    required String back,
    required StorageService storage,
    DeckProvider? deckProvider,
  }) async {
    final card = currentCard;
    if (card == null) return;

    card.front = front.trim();
    card.back = back.trim();

    if (deckProvider != null) {
      await deckProvider.updateCard(card);
    } else {
      await storage.saveCard(card);
    }

    notifyListeners();
  }

  /// Reporte la carte courante à demain 00:00 (heure locale) sans modifier FSRS ni stats
  Future<void> skipCurrentCardToTomorrow({
    required StorageService storage,
    DateTime? now,
  }) async {
    final card = currentCard;
    if (card == null) return;

    final ref = now ?? DateTime.now();
    card.dueDate = DateTime(ref.year, ref.month, ref.day + 1);
    await storage.saveCard(card);

    final cardId = card.id;
    // Retirer la carte courante et toute copie restante à partir de _currentIndex
    int idx = _currentIndex;
    while (idx < _reviewQueue.length) {
      if (_reviewQueue[idx].card.id == cardId) {
        _reviewQueue.removeAt(idx);
      } else {
        idx++;
      }
    }
    _resetFlipForNewCard();
    notifyListeners();
  }

  /// Initialise la file d'attente pour la session.
  /// `prioritizeNewCardsCount` épingle les N premières nouvelles cartes garanties tout en tête (sur cerveau frais).
  void initSession({
    List<Flashcard>? cards,
    List<ReviewItem>? items,
    bool isRandomOrder = false,
    CardDirectionMode directionMode = CardDirectionMode.normal,
    FsrsMode defaultMode = FsrsMode.longTermDays,
    int prioritizeNewCardsCount = 0,
  }) {
    _isBossMode = false;
    _bossInitialCount = 0;
    _bossDefeatedCount = 0;
    _isRandomOrder = isRandomOrder;
    _directionMode = directionMode;
    _currentIndex = 0;
    _requeueSeq = 0;
    _resetFlipForNewCard();

    final List<ReviewItem> queue;
    if (items != null) {
      queue = List<ReviewItem>.from(items);
    } else {
      final source = cards ?? const <Flashcard>[];
      queue = <ReviewItem>[];
      for (int i = 0; i < source.length; i++) {
        final c = source[i];
        final isRev = switch (directionMode) {
          CardDirectionMode.normal => false,
          CardDirectionMode.reversed => true,
          CardDirectionMode.random => _rng.nextBool(),
        };
        queue.add(
          ReviewItem(
            card: c,
            isReversed: isRev,
            deckMode: defaultMode,
            instanceKey: '${c.id}_${isRev ? "rev" : "fwd"}_$i',
          ),
        );
      }
    }

    if (prioritizeNewCardsCount > 0 && queue.isNotEmpty) {
      final int pinCount = min(prioritizeNewCardsCount, queue.length);
      final pinned = queue.sublist(0, pinCount);
      final rest = queue.sublist(pinCount);
      if (isRandomOrder) {
        pinned.shuffle(_rng);
        rest.shuffle(_rng);
      } else {
        rest.sort((a, b) => a.card.dueDate.compareTo(b.card.dueDate));
      }
      _reviewQueue = [...pinned, ...rest];
    } else {
      if (isRandomOrder) {
        queue.shuffle(_rng);
      } else {
        queue.sort((a, b) => a.card.dueDate.compareTo(b.card.dueDate));
      }
      _reviewQueue = queue;
    }

    notifyListeners();
  }

  /// Démarre la phase Boss Duel avec jusqu'à 3 cartes les plus ratées des 7 derniers jours
  void startBossDuel(List<ReviewItem> bossItems) {
    _isBossMode = true;
    _bossInitialCount = bossItems.length;
    _bossDefeatedCount = 0;
    _currentIndex = 0;
    _requeueSeq = 0;
    _reviewQueue = List<ReviewItem>.from(bossItems);
    _resetFlipForNewCard();
    notifyListeners();
  }

  void exitBossMode() {
    _isBossMode = false;
    _bossInitialCount = 0;
    _bossDefeatedCount = 0;
    _reviewQueue = [];
    _currentIndex = 0;
    _resetFlipForNewCard();
    notifyListeners();
  }

  /// Bascule l'ordre aléatoire en direct durant la session
  void toggleRandomOrder() {
    _isRandomOrder = !_isRandomOrder;
    if (_reviewQueue.isNotEmpty && _currentIndex < _reviewQueue.length) {
      final current = _reviewQueue[_currentIndex];
      final remaining = _reviewQueue.sublist(_currentIndex + 1);
      if (_isRandomOrder) {
        remaining.shuffle(_rng);
      } else {
        remaining.sort((a, b) => a.card.dueDate.compareTo(b.card.dueDate));
      }
      _reviewQueue = [
        ..._reviewQueue.sublist(0, _currentIndex),
        current,
        ...remaining,
      ];
    }
    notifyListeners();
  }

  /// Fait cycler le sens d'affichage (Normal -> Inversé -> Aléatoire) en direct dans la session
  CardDirectionMode cycleDirectionMode([CardDirectionMode? explicitMode]) {
    _directionMode = explicitMode ?? _directionMode.next;
    for (int i = _currentIndex; i < _reviewQueue.length; i++) {
      final old = _reviewQueue[i];
      final bool isRev = switch (_directionMode) {
        CardDirectionMode.normal => false,
        CardDirectionMode.reversed => true,
        CardDirectionMode.random => _rng.nextBool(),
      };
      _reviewQueue[i] = old.copyWith(
        isReversed: isRev,
        instanceKey: '${old.card.id}_${isRev ? "rev" : "fwd"}_dir_${++_requeueSeq}',
      );
    }
    _resetFlipForNewCard();
    notifyListeners();
    return _directionMode;
  }

  /// Retourne la carte librement dans les deux sens (multi-flip illimité)
  void flipCard() {
    _isFlipped = !_isFlipped;
    if (_isFlipped) {
      _hasRevealedCurrentCard = true;
    }
    notifyListeners();
  }

  static double _elapsedDaysForLog(Flashcard card, DateTime ref) {
    final prevLast = card.lastReviewed;
    if (prevLast == null) return 0.0;
    final today = DateTime(ref.year, ref.month, ref.day);
    final lastDay = DateTime(prevLast.year, prevLast.month, prevLast.day);
    final diff = today.difference(lastDay).inDays;
    return diff < 0 ? 0.0 : diff.toDouble();
  }

  /// Note la carte courante et applique l'algorithme FSRS-4.5 en jours
  FsrsResult? rateCurrentCard({
    required int rating,
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
    List<double>? fsrsWeights,
    String source = 'review',
    int minCardsForStreak = 1,
    StorageService? storage,
    StreakProvider? streakProvider,
    StatsProvider? statsProvider,
    DateTime? now,
  }) {
    final item = currentItem;
    if (item == null) return null;
    final card = item.card;
    final ref = now ?? DateTime.now();
    final wasNewCard = card.reps == 0;
    final prevReps = card.reps;
    final elapsedDays = _elapsedDaysForLog(card, ref);
    final deckName = card.deck.value?.name ?? 'default';

    final result = FsrsService.calculateNextReview(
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
      referenceTime: ref,
    );

    card.reps = result.reps;
    card.interval = result.interval;
    card.ease = result.ease;
    card.stability = result.stability;
    card.difficulty = result.difficulty;
    card.lapses = result.lapses;
    card.dueDate = result.dueDate;
    card.lastReviewed = ref;

    if (rating == 1) {
      card.recordFail(now: ref);
      _reviewQueue.add(
        item.copyWith(
          instanceKey: '${card.id}_again_${++_requeueSeq}',
        ),
      );
    }

    storage?.saveCard(card);
    storage?.appendReviewLog(
      ReviewLogEntry(
        cardKey: StorageService.buildCardKey(deckName, card.front),
        timestampMs: ref.toUtc().millisecondsSinceEpoch,
        rating: rating.clamp(1, 4),
        elapsedDays: elapsedDays,
        prevReps: prevReps,
        source: source,
      ),
    );
    statsProvider?.recordReview(
      rating: rating,
      wasNewCard: wasNewCard,
      nowOverride: ref,
    );
    streakProvider?.recordReview(
      nowOverride: ref,
      todayReviewedCount: statsProvider?.getStatsForDate(ref).reviewedCount ?? 1,
      minCardsForStreak: minCardsForStreak,
    );

    _currentIndex++;
    _resetFlipForNewCard();

    notifyListeners();
    return result;
  }

  /// Note une carte pendant le Boss Duel en maintenant une cohérence stricte avec FSRS-4.5
  FsrsResult? rateBossCard({
    required int rating,
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
    List<double>? fsrsWeights,
    int minCardsForStreak = 1,
    StorageService? storage,
    StreakProvider? streakProvider,
    StatsProvider? statsProvider,
    DateTime? now,
  }) {
    final item = currentItem;
    if (item == null) return null;
    final card = item.card;
    final ref = now ?? DateTime.now();
    final prevReps = card.reps;
    final elapsedDays = _elapsedDaysForLog(card, ref);
    final deckName = card.deck.value?.name ?? 'default';

    FsrsResult result;

    if (rating == 1) {
      // Échec face au Boss : pénalité FSRS standard + réinjection dans le duel
      result = FsrsService.calculateNextReview(
        reps: card.reps,
        interval: card.interval,
        ease: card.ease,
        stability: card.hasFsrsState ? card.stability : null,
        difficulty: card.hasFsrsState ? card.difficulty : null,
        lapses: card.lapses,
        lastReviewed: card.lastReviewed,
        rating: 1,
        desiredRetention: desiredRetention,
        maxIntervalDays: maxIntervalDays,
        weights: fsrsWeights,
        referenceTime: ref,
      );
      card.reps = result.reps;
      card.interval = result.interval;
      card.ease = result.ease;
      card.stability = result.stability;
      card.difficulty = result.difficulty;
      card.lapses = result.lapses;
      card.dueDate = result.dueDate;
      card.lastReviewed = ref;
      card.recordFail(now: ref);
      _reviewQueue.add(
        item.copyWith(
          instanceKey: '${card.id}_boss_retry_${++_requeueSeq}',
        ),
      );
    } else {
      final today = DateTime(ref.year, ref.month, ref.day);
      final dueDay = DateTime(card.dueDate.year, card.dueDate.month, card.dueDate.day);
      final isCardDue = !dueDay.isAfter(today);
      if (isCardDue) {
        result = FsrsService.calculateNextReview(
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
          referenceTime: ref,
        );
        card.reps = result.reps;
        card.interval = result.interval;
        card.ease = result.ease;
        card.stability = result.stability;
        card.difficulty = result.difficulty;
        card.lapses = result.lapses;
        card.dueDate = result.dueDate;
        card.lastReviewed = ref;
      } else {
        // Carte déjà révisée plus tôt aujourd'hui : micro-consolidation sans double-inflation d'intervalle
        final double easeDelta = rating == 4 ? 0.05 : (rating == 3 ? 0.02 : 0.0);
        card.ease = double.parse((card.ease + easeDelta).clamp(1.3, 3.0).toStringAsFixed(2));
        if (card.hasFsrsState && rating >= 3) {
          card.difficulty = (card.difficulty - (rating == 4 ? 0.15 : 0.05)).clamp(1.0, 10.0);
        }
        card.lastReviewed = ref;
        result = FsrsResult(
          reps: card.reps,
          interval: card.interval,
          ease: card.ease,
          stability: card.stability,
          difficulty: card.difficulty,
          lapses: card.lapses,
          dueDate: card.dueDate,
        );
      }
      _bossDefeatedCount++;
    }

    storage?.saveCard(card);
    storage?.appendReviewLog(
      ReviewLogEntry(
        cardKey: StorageService.buildCardKey(deckName, card.front),
        timestampMs: ref.toUtc().millisecondsSinceEpoch,
        rating: rating.clamp(1, 4),
        elapsedDays: elapsedDays,
        prevReps: prevReps,
        source: 'boss',
      ),
    );
    streakProvider?.recordReview(
      nowOverride: ref,
      todayReviewedCount: max(
        1,
        (statsProvider?.getStatsForDate(ref).reviewedCount ?? 0) + 1,
      ),
      minCardsForStreak: minCardsForStreak,
    );
    if (isBossDefeated) {
      statsProvider?.recordBossVictory(nowOverride: ref);
    }

    _currentIndex++;
    _resetFlipForNewCard();
    notifyListeners();
    return result;
  }

  /// Génère 4 choix uniques pour un `ReviewItem` (en respectant `isReversed` et en mélangeant les distracteurs)
  List<String> generateQcmChoicesForItem({
    required ReviewItem item,
    List<Flashcard>? allPoolCards,
    Random? random,
  }) {
    final rng = random ?? _rng;
    String answerOf(Flashcard c) =>
        (item.isReversed ? c.front : c.back).trim();

    final correctAnswer = answerOf(item.card);
    final Set<String> distractors = {};

    // 1. Chercher d'abord dans la file de révision MÉLANGÉE (évite les distracteurs répétitifs)
    final shuffledQueue = List<ReviewItem>.from(_reviewQueue)..shuffle(rng);
    for (final qItem in shuffledQueue) {
      final answer = answerOf(qItem.card);
      if (answer != correctAnswer && answer.isNotEmpty) {
        distractors.add(answer);
      }
      if (distractors.length >= 3) break;
    }

    // 2. Compléter dans le pool global si nécessaire
    if (distractors.length < 3 && allPoolCards != null) {
      final shuffledPool = List<Flashcard>.from(allPoolCards)..shuffle(rng);
      for (final card in shuffledPool) {
        final answer = answerOf(card);
        if (answer != correctAnswer && answer.isNotEmpty) {
          distractors.add(answer);
        }
        if (distractors.length >= 3) break;
      }
    }

    final choices = <String>[correctAnswer, ...distractors.take(3)]..shuffle(rng);
    return choices;
  }

  /// Wrapper rétrocompatible pour générer 4 choix uniques
  List<String> generateQcmChoices({
    required Flashcard currentCard,
    List<Flashcard>? allPoolCards,
    Random? random,
  }) {
    final item = currentItem?.card.id == currentCard.id
        ? currentItem!
        : ReviewItem(
            card: currentCard,
            isReversed: false,
            deckMode: FsrsMode.longTermDays,
            instanceKey: '${currentCard.id}_qcm',
          );
    return generateQcmChoicesForItem(
      item: item,
      allPoolCards: allPoolCards,
      random: random,
    );
  }

  /// Gère la réponse au QCM
  bool handleQcmAnswer({
    required String selectedAnswer,
    double desiredRetention = 0.90,
    int maxIntervalDays = 365,
    List<double>? fsrsWeights,
    StorageService? storage,
  }) {
    final item = currentItem;
    if (item == null) return false;

    final isCorrect = selectedAnswer.trim() == item.displayBack.trim();
    final rating = isCorrect ? 4 : 1;

    rateCurrentCard(
      rating: rating,
      desiredRetention: desiredRetention,
      maxIntervalDays: maxIntervalDays,
      fsrsWeights: fsrsWeights,
      source: 'qcm',
      storage: storage,
    );

    return isCorrect;
  }
}
