import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/services/fsrs_service.dart';

void main() {
  group('FsrsService - Algorithme FSRS-4.5 en jours uniquement', () {
    test('Nouvelle carte : intervalles initiaux en jours cohérents et ordonnés', () {
      final now = DateTime(2026, 12, 1, 14, 30);

      final rAgain = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 1,
        referenceTime: now,
      );
      final rHard = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 2,
        referenceTime: now,
      );
      final rGood = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 3,
        referenceTime: now,
      );
      final rEasy = FsrsService.calculateNextReview(
        reps: 0,
        interval: 0.0,
        ease: 2.5,
        rating: 4,
        referenceTime: now,
      );

      // À revoir : révision le jour même (intervalle 0j), 1 lapse
      expect(rAgain.reps, 1);
      expect(rAgain.interval, 0.0);
      expect(rAgain.lapses, 1);
      expect(rAgain.stability, greaterThan(0.0));
      expect(rAgain.dueDate, DateTime(2026, 12, 1));

      // Hard / Good / Easy : intervalles en jours entiers croissants, alignés à minuit
      expect(rHard.interval, greaterThanOrEqualTo(1.0));
      expect(rGood.interval, greaterThan(rHard.interval));
      expect(rEasy.interval, greaterThan(rGood.interval));
      expect(rHard.lapses, 0);
      expect(rGood.lapses, 0);
      expect(rEasy.lapses, 0);

      expect(rHard.dueDate, DateTime(2026, 12, 1 + rHard.interval.round()));
      expect(rGood.dueDate, DateTime(2026, 12, 1 + rGood.interval.round()));
      expect(rEasy.dueDate, DateTime(2026, 12, 1 + rEasy.interval.round()));
    });

    test('Carte mature : stabilité et intervalle croissent plus vite avec Easy que Good et Hard', () {
      final last = DateTime(2026, 11, 20);
      final now = DateTime(2026, 11, 30, 18, 0); // 10 jours écoulés

      final rHard = FsrsService.calculateNextReview(
        reps: 4,
        interval: 10.0,
        ease: 2.5,
        stability: 10.0,
        difficulty: 5.0,
        lapses: 0,
        lastReviewed: last,
        rating: 2,
        referenceTime: now,
      );
      final rGood = FsrsService.calculateNextReview(
        reps: 4,
        interval: 10.0,
        ease: 2.5,
        stability: 10.0,
        difficulty: 5.0,
        lapses: 0,
        lastReviewed: last,
        rating: 3,
        referenceTime: now,
      );
      final rEasy = FsrsService.calculateNextReview(
        reps: 4,
        interval: 10.0,
        ease: 2.5,
        stability: 10.0,
        difficulty: 5.0,
        lapses: 0,
        lastReviewed: last,
        rating: 4,
        referenceTime: now,
      );

      expect(rHard.stability, lessThan(rGood.stability));
      expect(rGood.stability, lessThan(rEasy.stability));
      expect(rGood.interval, greaterThan(10.0));
      expect(rHard.interval, lessThanOrEqualTo(rGood.interval));
      expect(rEasy.interval, greaterThan(rGood.interval));

      // Difficulté diminue sur Easy, augmente sur Hard
      expect(rEasy.difficulty, lessThan(5.0));
      expect(rHard.difficulty, greaterThan(5.0));
    });

    test('Oubli (Rating 1) sur carte mature : baisse stabilité, augmente difficulté et lapses', () {
      final last = DateTime(2026, 11, 1);
      final now = DateTime(2026, 11, 21, 9, 0); // 20 jours écoulés

      final rAgain = FsrsService.calculateNextReview(
        reps: 5,
        interval: 20.0,
        ease: 2.5,
        stability: 20.0,
        difficulty: 5.0,
        lapses: 1,
        lastReviewed: last,
        rating: 1,
        referenceTime: now,
      );

      expect(rAgain.reps, 6);
      expect(rAgain.interval, 0.0);
      expect(rAgain.stability, lessThan(20.0));
      expect(rAgain.stability, greaterThanOrEqualTo(0.1));
      expect(rAgain.difficulty, greaterThan(5.0));
      expect(rAgain.lapses, 2);
      expect(rAgain.dueDate, DateTime(2026, 11, 21));
    });

    test('desiredRetention plus élevé raccourcit les intervalles, maxIntervalDays borne le plafond', () {
      final last = DateTime(2026, 11, 1);
      final now = DateTime(2026, 12, 1);

      final r95 = FsrsService.calculateNextReview(
        reps: 5,
        interval: 30.0,
        ease: 2.5,
        stability: 30.0,
        difficulty: 4.5,
        lastReviewed: last,
        rating: 3,
        desiredRetention: 0.95,
        referenceTime: now,
      );
      final r85 = FsrsService.calculateNextReview(
        reps: 5,
        interval: 30.0,
        ease: 2.5,
        stability: 30.0,
        difficulty: 4.5,
        lastReviewed: last,
        rating: 3,
        desiredRetention: 0.85,
        referenceTime: now,
      );

      expect(r95.interval, lessThan(r85.interval));

      final clamped = FsrsService.calculateNextReview(
        reps: 10,
        interval: 200.0,
        ease: 2.8,
        stability: 250.0,
        difficulty: 2.0,
        lastReviewed: DateTime(2026, 5, 1),
        rating: 4,
        desiredRetention: 0.80,
        maxIntervalDays: 180,
        referenceTime: now,
      );
      expect(clamped.interval, 180.0);
    });

    test('retrievability() décroît avec le temps écoulé et vaut 1.0 à t = 0', () {
      expect(FsrsService.retrievability(elapsedDays: 0.0, stability: 10.0), 1.0);
      final atS = FsrsService.retrievability(elapsedDays: 10.0, stability: 10.0);
      expect(atS, closeTo(0.90, 0.005));

      final at2S = FsrsService.retrievability(elapsedDays: 20.0, stability: 10.0);
      expect(at2S, lessThan(atS));
    });

    test('Hydratation FSRS depuis une carte legacy Long terme sans perte de planning', () {
      final card = Flashcard()
        ..front = 'Test'
        ..back = 'Test'
        ..reps = 4
        ..interval = 14.0
        ..ease = 2.6
        ..dueDate = DateTime(2026, 12, 10)
        ..lastReviewed = DateTime(2026, 11, 26);

      final hydrated = FsrsService.initializeFsrsFromLegacyLongTerm(card);
      expect(hydrated.stability, closeTo(14.0, 0.1));
      expect(hydrated.difficulty, inInclusiveRange(1.0, 10.0));
      expect(hydrated.lapses, 0);
      // L'intervalle et la dueDate existants ne sont pas modifiés
      expect(card.interval, 14.0);
      expect(card.dueDate, DateTime(2026, 12, 10));
    });

    test('Migration depuis ancien mode Minutes -> Jours convertit proprement sans écraser l\'état', () {
      final now = DateTime(2026, 12, 1, 10, 0);
      final card = Flashcard()
        ..front = 'Commande'
        ..back = 'ls -la'
        ..reps = 5
        ..interval = 2880.0 // 48 heures = 2 jours en minutes
        ..ease = 2.5
        ..dueDate = DateTime(2026, 12, 3, 15, 0)
        ..lastReviewed = DateTime(2026, 11, 30, 15, 0);

      FsrsService.migrateLegacyMinutesCard(card, referenceTime: now);
      expect(card.interval, 2.0);
      expect(card.stability, closeTo(2.0, 0.1));
      expect(card.difficulty, inInclusiveRange(1.0, 10.0));
      expect(card.dueDate, DateTime(2026, 12, 3));

      // Petite carte en minutes (< 1 jour) devient interval 1 jour minimum si déjà revue
      final smallCard = Flashcard()
        ..front = 'Petite'
        ..back = 'rep'
        ..reps = 2
        ..interval = 6.0 // 6 minutes
        ..ease = 2.3
        ..dueDate = now.add(const Duration(minutes: 6))
        ..lastReviewed = now;
      FsrsService.migrateLegacyMinutesCard(smallCard, referenceTime: now);
      expect(smallCard.interval, 1.0);
      expect(smallCard.stability, greaterThanOrEqualTo(0.4));
    });

    test('previewIntervals retourne les 4 aperçus (1..4) en jours', () {
      final now = DateTime(2026, 12, 1, 12, 0);
      final card = Flashcard()
        ..front = 'Q'
        ..back = 'A'
        ..reps = 3
        ..interval = 7.0
        ..stability = 7.0
        ..difficulty = 5.0
        ..lastReviewed = DateTime(2026, 11, 24);

      final previews = FsrsService.previewIntervals(card, referenceTime: now);
      expect(previews.keys, containsAll([1, 2, 3, 4]));
      expect(previews[1], 0);
      expect(previews[2]!, greaterThanOrEqualTo(1));
      expect(previews[3]!, greaterThanOrEqualTo(previews[2]!));
      expect(previews[4]!, greaterThan(previews[3]!));
    });

    test('findCriticalDueDate / calculateCriticalThreshold restent fonctionnels pour les notifications', () {
      final now = DateTime(2026, 12, 1, 10, 0);
      final c1 = Flashcard()
        ..front = 'A'
        ..back = 'B'
        ..dueDate = DateTime(2026, 12, 2);
      final c2 = Flashcard()
        ..front = 'C'
        ..back = 'D'
        ..dueDate = DateTime(2026, 12, 2);
      final c3 = Flashcard()
        ..front = 'E'
        ..back = 'F'
        ..dueDate = DateTime(2026, 12, 5);

      expect(FsrsService.calculateCriticalThreshold(10), 2);
      final critical = FsrsService.findCriticalDueDate([c1, c2, c3], now: now);
      expect(critical, DateTime(2026, 12, 2));
    });
  });
}
