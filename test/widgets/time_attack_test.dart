import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/time_attack_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TimeAttackScreen - Mode Survie 2 min (+10s / bonne réponse) & FSRS', () {
    testWidgets('Démarre à 02:00, ajoute +10s et met à jour FSRS sur bonne réponse, puis affiche Game Over à 0s', (WidgetTester tester) async {
      final storage = StorageService();
      final deck = await storage.createDeck('TA', mode: FsrsMode.longTermDays);

      final cards = [
        Flashcard()..front = 'Q1'..back = 'A1'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q2'..back = 'A2'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q3'..back = 'A3'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q4'..back = 'A4'..dueDate = DateTime.now(),
      ];
      await storage.addCardsToDeck(cards, deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();
      final settings = SettingsProvider();
      final streak = StreakProvider();
      final stats = StatsProvider();

      final items = cards
          .map((c) => ReviewItem(
                card: c,
                isReversed: false,
                deckMode: FsrsMode.longTermDays,
                instanceKey: '${c.id}_ta',
              ))
          .toList();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
            ChangeNotifierProvider.value(value: deckProvider),
          ],
          child: MaterialApp(
            home: TimeAttackScreen(
              sessionItems: items,
              poolCards: cards,
              random: Random(1),
            ),
          ),
        ),
      );
      await tester.pump();

      // Départ à 02:00.0
      expect(find.text('02:00.0'), findsOneWidget);

      // Laisser passer 2 secondes -> 01:58.0
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('01:58.0'), findsOneWidget);

      // Taper la bonne réponse (A1 pour Q1)
      await tester.tap(find.text('A1'));
      await tester.pump();

      // Popup +10s ⚡ visible et chrono remonté (02:08.0), FSRS mis à jour !
      expect(find.text('+10s ⚡'), findsOneWidget);
      expect(find.text('02:08.0'), findsOneWidget);
      expect(cards.first.reps, 1);
      expect(stats.todayReviewedCount, 1);
      expect(streak.currentStreak, 1);

      // Laisser finir le flash de 220ms
      await tester.pump(const Duration(milliseconds: 250));

      // Taper une mauvaise réponse sur Q2 (A1 != A2)
      await tester.tap(find.text('A1'));
      await tester.pump();
      expect(cards[1].reps, 1);
      expect(cards[1].recentFailCount(), 1);
      await tester.pump(const Duration(milliseconds: 600));

      // Avancer jusqu'à la fin des 128s restantes -> Game Over
      await tester.pump(const Duration(seconds: 130));
      await tester.pumpAndSettle();
      expect(find.textContaining('Temps écoulé'), findsOneWidget);
      expect(find.text('Rejouer 🔥'), findsOneWidget);
    });
  });
}
