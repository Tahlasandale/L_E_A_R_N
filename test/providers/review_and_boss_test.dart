import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReviewProvider - Multi-flip, Skip Demain, Direction & QCM Aléatoire', () {
    test('flipCard permet de retourner la carte plusieurs fois tout en gardant hasRevealedCurrentCard = true', () {
      final card = Flashcard()..id = 1..front = 'Q'..back = 'A';
      final provider = ReviewProvider();
      provider.initSession(cards: [card]);

      expect(provider.isFlipped, isFalse);
      expect(provider.hasRevealedCurrentCard, isFalse);

      provider.flipCard();
      expect(provider.isFlipped, isTrue);
      expect(provider.hasRevealedCurrentCard, isTrue);

      // Re-retourner côté Question
      provider.flipCard();
      expect(provider.isFlipped, isFalse);
      expect(provider.hasRevealedCurrentCard, isTrue);

      // Re-retourner côté Réponse
      provider.flipCard();
      expect(provider.isFlipped, isTrue);
      expect(provider.hasRevealedCurrentCard, isTrue);
    });

    test('skipCurrentCardToTomorrow décale dueDate à demain 00:00 sans modifier FSRS ni stats', () async {
      final tempDir = Directory.systemTemp.createTempSync('kawaii_skip_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final streak = StreakProvider(customDirectoryPath: tempDir.path);

      final deck = await storage.createDeck('SkipTest');
      final now = DateTime(2026, 11, 30, 15, 45);
      final c1 = Flashcard()
        ..front = 'Q1'
        ..back = 'A1'
        ..reps = 4
        ..interval = 10.0
        ..ease = 2.6
        ..dueDate = now.subtract(const Duration(hours: 2))
        ..lastReviewed = now.subtract(const Duration(days: 5));
      final c2 = Flashcard()
        ..front = 'Q2'
        ..back = 'A2'
        ..dueDate = now;
      await storage.addCardsToDeck([c1, c2], deck);

      final provider = ReviewProvider();
      provider.initSession(cards: [c1, c2]);
      final initialEpoch = provider.cardTransitionEpoch;

      await provider.skipCurrentCardToTomorrow(storage: storage, now: now);

      expect(c1.dueDate, DateTime(2026, 12, 1, 0, 0));
      expect(c1.reps, 4);
      expect(c1.interval, 10.0);
      expect(c1.ease, 2.6);
      expect(stats.getStatsForDate(now).reviewedCount, 0);
      expect(streak.currentStreak, 0);
      expect(provider.currentCard?.front, 'Q2');
      expect(provider.cardTransitionEpoch, greaterThan(initialEpoch));

      await storage.flushMirrorBackup();
    });

    test('cycleDirectionMode bascule Normal -> Inversé -> Aléatoire -> Normal en direct', () {
      final c1 = Flashcard()..id = 1..front = 'F1'..back = 'B1';
      final c2 = Flashcard()..id = 2..front = 'F2'..back = 'B2';
      final provider = ReviewProvider(random: Random(7));
      provider.initSession(cards: [c1, c2], directionMode: CardDirectionMode.normal);

      expect(provider.directionMode, CardDirectionMode.normal);
      expect(provider.currentItem?.isReversed, isFalse);

      provider.cycleDirectionMode();
      expect(provider.directionMode, CardDirectionMode.reversed);
      expect(provider.currentItem?.isReversed, isTrue);
      expect(provider.currentItem?.displayFront, 'B1');

      provider.cycleDirectionMode();
      expect(provider.directionMode, CardDirectionMode.random);

      provider.cycleDirectionMode();
      expect(provider.directionMode, CardDirectionMode.normal);
      expect(provider.currentItem?.isReversed, isFalse);
    });

    test('QCM distracteurs sont mélangés et inversés correctement quand isReversed == true', () {
      final cards = [
        for (int i = 0; i < 10; i++)
          Flashcard()..id = i + 1..front = 'Front_$i'..back = 'Back_$i',
      ];
      final provider = ReviewProvider(random: Random(123));
      final items = cards
          .map((c) => ReviewItem(
                card: c,
                isReversed: true,
                deckMode: FsrsMode.intensiveMinutes,
                instanceKey: '${c.id}_rev',
              ))
          .toList();
      provider.initSession(items: items);

      final choices = provider.generateQcmChoicesForItem(item: items.first);
      expect(choices.length, 4);
      // En sens inversé, la bonne réponse affichée est card.front !
      expect(choices.contains('Front_0'), isTrue);
      expect(choices.every((c) => c.startsWith('Front_')), isTrue);
      // Avec un seed aléatoire, les distracteurs ne doivent pas être figés à [Front_1, Front_2, Front_3]
      expect(
        choices.toSet().containsAll({'Front_0', 'Front_1', 'Front_2', 'Front_3'}),
        isFalse,
      );
    });
  });

  group('Boss Duel - Sélection Top 3 Paquets Sélectionnés & Cohérence FSRS', () {
    test('getTopFailedCardsLastWeek filtre uniquement les paquets sélectionnés et les 7 derniers jours', () async {
      final storage = StorageService();
      final now = DateTime.utc(2026, 11, 30, 12, 0);

      final selectedDeck = await storage.createDeck('Sélectionné');
      final otherDeck = await storage.createDeck('Autre');

      final c1 = Flashcard()..front = 'C1'..back = 'B1';
      c1.recordFail(now: now.subtract(const Duration(days: 1)));

      final c2 = Flashcard()..front = 'C2'..back = 'B2';
      c2.recordFail(now: now.subtract(const Duration(days: 2)));
      c2.recordFail(now: now.subtract(const Duration(days: 1)));
      c2.recordFail(now: now.subtract(const Duration(hours: 4)));

      final c3Old = Flashcard()..front = 'C3Old'..back = 'B3';
      c3Old.recordFail(now: now.subtract(const Duration(days: 10))); // > 7 jours

      final c4 = Flashcard()..front = 'C4'..back = 'B4';
      c4.recordFail(now: now.subtract(const Duration(days: 3)));
      c4.recordFail(now: now.subtract(const Duration(days: 1)));

      final c5 = Flashcard()..front = 'C5'..back = 'B5';
      c5.recordFail(now: now.subtract(const Duration(hours: 1)));

      final cOther = Flashcard()..front = 'Other'..back = 'BO';
      for (int i = 0; i < 5; i++) {
        cOther.recordFail(now: now.subtract(Duration(hours: i + 1)));
      }

      await storage.addCardsToDeck([c1, c2, c3Old, c4, c5], selectedDeck);
      await storage.addCardsToDeck([cOther], otherDeck);

      final top3 = await storage.getTopFailedCardsLastWeek(
        deckIds: [selectedDeck.id],
        limit: 3,
        now: now,
      );

      expect(top3.length, 3);
      expect(top3[0].front, 'C2'); // 3 échecs
      expect(top3[1].front, 'C4'); // 2 échecs
      expect(top3[2].front, 'C5'); // 1 échec le plus récent
      expect(top3.any((c) => c.front == 'Other'), isFalse);
      expect(top3.any((c) => c.front == 'C3Old'), isFalse);
    });

    test('rateBossCard gère échec (FSRS rating 1 + réinjection) et réussite sans double-inflation', () async {
      final tempDir = Directory.systemTemp.createTempSync('kawaii_boss_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final streak = StreakProvider(customDirectoryPath: tempDir.path);
      final now = DateTime(2026, 11, 30, 18, 0);

      // Carte 1 : déjà révisée plus tôt aujourd'hui (dueDate dans le futur)
      final alreadyReviewedCard = Flashcard()
        ..id = 1
        ..front = 'B1'
        ..back = 'A1'
        ..reps = 4
        ..interval = 12.0
        ..ease = 2.4
        ..dueDate = now.add(const Duration(days: 12))
        ..lastReviewed = now.subtract(const Duration(hours: 1));

      // Carte 2 : encore due
      final dueCard = Flashcard()
        ..id = 2
        ..front = 'B2'
        ..back = 'A2'
        ..reps = 2
        ..interval = 3.0
        ..ease = 2.5
        ..dueDate = now.subtract(const Duration(hours: 2));

      final provider = ReviewProvider();
      provider.startBossDuel([
        ReviewItem(
          card: alreadyReviewedCard,
          isReversed: false,
          deckMode: FsrsMode.longTermDays,
          instanceKey: 'boss_1',
        ),
        ReviewItem(
          card: dueCard,
          isReversed: false,
          deckMode: FsrsMode.longTermDays,
          instanceKey: 'boss_2',
        ),
      ]);

      expect(provider.isBossMode, isTrue);
      expect(provider.bossHpRemaining, 2);

      // Échec sur Carte 1 -> FSRS rating 1 (interval 0j, due today) + réinjectée + PV restent à 2
      provider.rateBossCard(
        rating: 1,
        storage: storage,
        streakProvider: streak,
        statsProvider: stats,
        now: now,
      );
      expect(alreadyReviewedCard.interval, 0.0);
      expect(alreadyReviewedCard.lapses, 1);
      expect(alreadyReviewedCard.recentFailCount(now: now), 1);
      expect(provider.bossHpRemaining, 2);
      expect(provider.currentCard?.id, 2);

      // Réussite sur Carte 2 (due) -> FSRS standard + PV passe à 1
      provider.rateBossCard(
        rating: 3,
        storage: storage,
        streakProvider: streak,
        statsProvider: stats,
        now: now,
      );
      expect(dueCard.reps, 3);
      expect(dueCard.interval, greaterThan(3.0));
      expect(provider.bossHpRemaining, 1);

      // Remettons Carte 1 avec une future dueDate pour vérifier l'anti-double-inflation
      alreadyReviewedCard.interval = 10.0;
      alreadyReviewedCard.ease = 2.4;
      alreadyReviewedCard.dueDate = now.add(const Duration(days: 10));

      provider.rateBossCard(
        rating: 3,
        storage: storage,
        streakProvider: streak,
        statsProvider: stats,
        now: now,
      );
      // Intervalle non multiplié deux fois, légère consolidation d'ease (+0.02)
      expect(alreadyReviewedCard.interval, 10.0);
      expect(alreadyReviewedCard.ease, closeTo(2.42, 0.001));
      expect(provider.bossHpRemaining, 0);
      expect(provider.isBossDefeated, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(stats.getStatsForDate(now).bossCompleted, isTrue);
      expect(streak.currentStreak, 1);

      await storage.flushMirrorBackup();
    });
  });
}
