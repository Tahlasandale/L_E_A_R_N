import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/services/storage_service.dart';

void main() {
  group('StorageService & Import CSV', () {
    test('addCardsToDeck ajoute bien les cartes au paquet et les conserve', () async {
      final storage = StorageService();
      final deck = await storage.createDeck('Allemand');

      final card1 = Flashcard()..front = 'Hund'..back = 'Chien';
      final card2 = Flashcard()..front = 'Katze'..back = 'Chat';

      await storage.addCardsToDeck([card1, card2], deck);

      final cards = await storage.getCardsForDeck(deck.id);
      expect(cards.length, 2);
      expect(cards.map((c) => c.front), containsAll(['Hund', 'Katze']));
      expect(deck.allCards.length, 2);
    });

    test('DeckProvider.importCsv ajoute les cartes et met à jour le paquet', () async {
      final storage = StorageService();
      final provider = DeckProvider(storage);
      await provider.loadDecks();

      final deck = await provider.createDeck('Espagnol');
      const csv = "perro,chien\ngato,chat\ncasa,maison";

      final count = await provider.importCsv(deck: deck, csvContent: csv);
      expect(count, 3);

      final updatedDeck = provider.decks.firstWhere((d) => d.id == deck.id);
      expect(updatedDeck.allCards.length, 3);
      expect(updatedDeck.allCards.map((c) => c.front), containsAll(['perro', 'gato', 'casa']));
    });

    test('DeckProvider créé par défaut en jours, reporte à demain et réinitialise FSRS proprement', () async {
      final storage = StorageService();
      final provider = DeckProvider(storage);
      await provider.loadDecks();

      final deck = await provider.createDeck('Test FSRS');
      expect(deck.mode, FsrsMode.longTermDays);

      final card = await provider.addCard(deck: deck, front: 'Q', back: 'A');
      card.reps = 4;
      card.interval = 12.0;
      card.stability = 12.0;
      card.difficulty = 4.5;
      card.lapses = 2;
      await provider.updateCard(card);

      final ref = DateTime(2026, 12, 1, 14, 0);
      await provider.skipCardToTomorrow(card, now: ref);
      expect(card.dueDate, DateTime(2026, 12, 2));

      await provider.resetCardFsrs(card, now: ref);
      expect(card.reps, 0);
      expect(card.interval, 0.0);
      expect(card.stability, 0.0);
      expect(card.lapses, 0);
      expect(card.dueDate, DateTime(2026, 12, 1));
    });
  });
}
