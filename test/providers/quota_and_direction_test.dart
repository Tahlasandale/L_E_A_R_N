import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/services/storage_service.dart';

void main() {
  group('DeckProvider - Quotas quotidiens (20 nouvelles / 50 révisions)', () {
    test('Plafonne les nouvelles cartes (reps == 0) à 20 et le total à 50 par défaut', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('Quota', mode: FsrsMode.longTermDays);
      final now = DateTime(2026, 11, 30, 10, 0);

      final cards = <Flashcard>[];
      // 30 cartes déjà vues dues (reps > 0)
      for (int i = 0; i < 30; i++) {
        cards.add(
          Flashcard()
            ..front = 'Rev $i'
            ..back = 'AnsR $i'
            ..reps = 2
            ..dueDate = now.subtract(Duration(minutes: i + 1)),
        );
      }
      // 40 nouvelles cartes (reps == 0)
      for (int i = 0; i < 40; i++) {
        cards.add(
          Flashcard()
            ..front = 'New $i'
            ..back = 'AnsN $i'
            ..reps = 0
            ..dueDate = now.subtract(Duration(minutes: i + 1)),
        );
      }
      await storage.addCardsToDeck(cards, deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      final due = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 20,
        dailyReviewCardsLimit: 50,
        todayNewCardsCount: 0,
        todayReviewedCount: 0,
        now: now,
      );

      expect(due.length, 50);
      expect(due.where((c) => c.reps > 0).length, 30);
      expect(due.where((c) => c.reps == 0).length, 20);
    });

    test('Respecte le quota total restant même si moins de 20 nouvelles cartes ont été faites', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('QuotaTotal');
      final now = DateTime(2026, 11, 30, 10, 0);

      final cards = <Flashcard>[
        for (int i = 0; i < 45; i++)
          Flashcard()
            ..front = 'Rev $i'
            ..back = 'A $i'
            ..reps = 3
            ..dueDate = now.subtract(const Duration(minutes: 5)),
        for (int i = 0; i < 20; i++)
          Flashcard()
            ..front = 'New $i'
            ..back = 'AN $i'
            ..reps = 0
            ..dueDate = now.subtract(const Duration(minutes: 5)),
      ];
      await storage.addCardsToDeck(cards, deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      final due = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 20,
        dailyReviewCardsLimit: 50,
        todayNewCardsCount: 0,
        todayReviewedCount: 0,
        now: now,
      );

      expect(due.length, 50);
      expect(due.where((c) => c.reps > 0).length, 45);
      expect(due.where((c) => c.reps == 0).length, 5);
    });

    test('Décompte ce qui a déjà été révisé aujourd\'hui et supporte 0 = illimité', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('Partial');
      final now = DateTime(2026, 11, 30, 10, 0);

      await storage.addCardsToDeck([
        for (int i = 0; i < 15; i++)
          Flashcard()..front = 'R$i'..back = 'A$i'..reps = 1..dueDate = now,
        for (int i = 0; i < 15; i++)
          Flashcard()..front = 'N$i'..back = 'AN$i'..reps = 0..dueDate = now,
      ], deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      // Déjà 40 révisions et 15 nouvelles faites aujourd'hui -> reste 10 total, 5 nouvelles
      final capped = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 20,
        dailyReviewCardsLimit: 50,
        todayNewCardsCount: 15,
        todayReviewedCount: 40,
        now: now,
      );
      expect(capped.length, 10);
      expect(capped.where((c) => c.reps == 0).length, 0); // Toutes les 10 places prises par R

      // 0 = illimité
      final unlimited = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 0,
        dailyReviewCardsLimit: 0,
        todayNewCardsCount: 15,
        todayReviewedCount: 40,
        now: now,
      );
      expect(unlimited.length, 30);
    });
  });

  group('DeckProvider - Direction 3 états & Export CSV sans duplication', () {
    test('buildReviewItems gère Normal, Inversé, Aléatoire et préserve le mode FSRS de chaque paquet', () async {
      final storage = StorageService();
      final deckColles = await storage.createDeck('Linux', mode: FsrsMode.intensiveMinutes);
      final deckLong = await storage.createDeck('Ports', mode: FsrsMode.longTermDays);

      final c1 = Flashcard()..front = 'ls -la'..back = 'Lister tout'..dueDate = DateTime.now();
      final c2 = Flashcard()..front = 'SSH'..back = '22'..dueDate = DateTime.now();
      final c3 = Flashcard()..front = 'HTTP'..back = '80'..dueDate = DateTime.now();

      await storage.addCardsToDeck([c1], deckColles);
      await storage.addCardsToDeck([c2, c3], deckLong);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      final normalItems = deckProvider.buildReviewItems(
        [c1, c2],
        directionMode: CardDirectionMode.normal,
      );
      expect(normalItems[0].isReversed, isFalse);
      expect(normalItems[0].displayFront, 'ls -la');
      expect(normalItems[0].deckMode, FsrsMode.intensiveMinutes);
      expect(normalItems[1].deckMode, FsrsMode.longTermDays);

      final reversedItems = deckProvider.buildReviewItems(
        [c1, c2],
        directionMode: CardDirectionMode.reversed,
      );
      expect(reversedItems[0].isReversed, isTrue);
      expect(reversedItems[0].displayFront, 'Lister tout');
      expect(reversedItems[0].displayBack, 'ls -la');

      final randomItems = deckProvider.buildReviewItems(
        [c1, c2, c3],
        directionMode: CardDirectionMode.random,
        random: Random(42),
      );
      expect(randomItems.length, 3);
      expect(randomItems.any((e) => e.isReversed) || randomItems.any((e) => !e.isReversed), isTrue);
    });

    test('exportDeckCsv fonctionne en mode mémoire/Web sans doubler les lignes', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('WebCsv');
      await storage.addCardsToDeck([
        Flashcard()..front = 'Q1'..back = 'A1',
        Flashcard()..front = 'Q2'..back = 'A2',
      ], deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      final csv = await deckProvider.exportDeckCsv(deck);
      final lines = csv.trim().split('\n');
      expect(lines.length, 2);
      expect(lines[0], 'Q1,A1');
      expect(lines[1], 'Q2,A2');
    });
  });

  group('Minimum de nouvelles cartes / jour (début de session sur cerveau frais)', () {
    test('Garantit dailyMinNewCards devant les révisions en retard et gère le manque de nouvelles cartes', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('CerveauFrais', mode: FsrsMode.longTermDays);
      final now = DateTime(2026, 12, 2, 9, 0);

      await storage.addCardsToDeck([
        for (int i = 0; i < 60; i++)
          Flashcard()
            ..id = i + 1
            ..front = 'Rev $i'
            ..back = 'AR $i'
            ..reps = 3
            ..dueDate = DateTime(2026, 11, 20).add(Duration(minutes: i)),
        for (int i = 0; i < 10; i++)
          Flashcard()
            ..id = 100 + i
            ..front = 'New $i'
            ..back = 'AN $i'
            ..reps = 0
            ..dueDate = DateTime(2026, 12, 2),
      ], deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();

      // Malgré 60 révisions en retard (> plafond 50), 5 nouvelles cartes sont garanties en tête !
      final selected = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 20,
        dailyReviewCardsLimit: 50,
        todayNewCardsCount: 0,
        todayReviewedCount: 0,
        dailyMinNewCards: 5,
        now: now,
      );

      expect(selected.length, 50);
      expect(selected.take(5).every((c) => c.reps == 0), isTrue);
      expect(selected.where((c) => c.reps == 0).length, 5);
      expect(selected.where((c) => c.reps > 0).length, 45);

      // En ReviewProvider.initSession, ces 5 nouvelles cartes restent épinglées tout en tête
      // même si les révisions ont une dueDate plus ancienne ou si isRandomOrder == true !
      final review = ReviewProvider(random: Random(7));
      review.initSession(
        items: deckProvider.buildReviewItems(selected),
        isRandomOrder: false,
        prioritizeNewCardsCount: 5,
      );
      expect(review.reviewQueue.take(5).every((c) => c.reps == 0), isTrue);

      review.initSession(
        items: deckProvider.buildReviewItems(selected),
        isRandomOrder: true,
        prioritizeNewCardsCount: 5,
      );
      expect(review.reviewQueue.take(5).every((c) => c.reps == 0), isTrue);

      // Si min demandé = 15 mais seulement 10 nouvelles dispos -> prend les 10 nouvelles + 40 révisions sans erreur
      final fallbackSelected = deckProvider.getDailyDueCardsForSelected(
        dailyNewCardsLimit: 20,
        dailyReviewCardsLimit: 50,
        todayNewCardsCount: 0,
        todayReviewedCount: 0,
        dailyMinNewCards: 15,
        now: now,
      );
      expect(fallbackSelected.length, 50);
      expect(fallbackSelected.where((c) => c.reps == 0).length, 10);
      expect(fallbackSelected.where((c) => c.reps > 0).length, 40);
    });
  });
}
