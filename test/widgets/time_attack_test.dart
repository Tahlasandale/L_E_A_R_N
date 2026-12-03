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

Future<({
  StorageService storage,
  DeckProvider deckProvider,
  SettingsProvider settings,
  StreakProvider streak,
  StatsProvider stats,
  List<Flashcard> cards,
  List<ReviewItem> items,
})> _setupTimeAttackHarness({String firstBack = 'A1'}) async {
  final storage = StorageService();
  final deck = await storage.createDeck('TA', mode: FsrsMode.longTermDays);

  final cards = [
    Flashcard()..front = 'Q1'..back = firstBack..dueDate = DateTime.now(),
    Flashcard()..front = 'Q2'..back = 'A2'..dueDate = DateTime.now(),
    Flashcard()..front = 'Q3'..back = 'A3'..dueDate = DateTime.now(),
    Flashcard()..front = 'Q4'..back = 'A4'..dueDate = DateTime.now(),
  ];
  await storage.addCardsToDeck(cards, deck);

  final deckProvider = DeckProvider(storage);
  await deckProvider.loadDecks();
  final settings = SettingsProvider(enablePersistence: false);
  final streak = StreakProvider(enablePersistence: false);
  final stats = StatsProvider(enablePersistence: false);

  final items = cards
      .map((c) => ReviewItem(
            card: c,
            isReversed: false,
            deckMode: FsrsMode.longTermDays,
            instanceKey: '${c.id}_ta',
          ))
      .toList();

  return (
    storage: storage,
    deckProvider: deckProvider,
    settings: settings,
    streak: streak,
    stats: stats,
    cards: cards,
    items: items,
  );
}

Widget _wrapTimeAttack({
  required StorageService storage,
  required DeckProvider deckProvider,
  required SettingsProvider settings,
  required StreakProvider streak,
  required StatsProvider stats,
  required List<ReviewItem> items,
  required List<Flashcard> cards,
}) {
  return MultiProvider(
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
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TimeAttackScreen - Interface QCM, pause chrono & FSRS', () {
    testWidgets('Met le chrono en pause pendant la révélation 2 phases (EXCELLENT / BONNE RÉPONSE), met à jour FSRS et passe à Game Over à 0s', (WidgetTester tester) async {
      final h = await _setupTimeAttackHarness();

      await tester.pumpWidget(_wrapTimeAttack(
        storage: h.storage,
        deckProvider: h.deckProvider,
        settings: h.settings,
        streak: h.streak,
        stats: h.stats,
        items: h.items,
        cards: h.cards,
      ));
      await tester.pump();

      // Départ à 02:00.0
      expect(find.text('02:00.0'), findsOneWidget);

      // Laisser passer 2 secondes -> 01:58.0
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('01:58.0'), findsOneWidget);

      // Taper la bonne réponse (A1 pour Q1) -> +10s ⚡, chrono 02:08.0 & pause immédiate
      await tester.tap(find.text('A1'));
      await tester.pump();
      expect(find.text('+10s ⚡'), findsOneWidget);
      expect(find.text('02:08.0'), findsOneWidget);
      expect(find.text('⏸'), findsOneWidget);
      expect(h.cards.first.reps, 1);
      expect(h.stats.todayReviewedCount, 1);
      expect(h.streak.currentStreak, 1);

      // Phase 2 (à +500ms) : "EXCELLENT ! 🎉" affiché sous Q1, chrono TOUJOURS en pause à 02:08.0
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('EXCELLENT ! 🎉'), findsOneWidget);
      expect(find.text('Q1'), findsOneWidget);
      expect(find.text('02:08.0'), findsOneWidget);

      // Milieu de Phase 2 (+500ms -> 1.0s total) : chrono toujours figé à 02:08.0
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('EXCELLENT ! 🎉'), findsOneWidget);
      expect(find.text('02:08.0'), findsOneWidget);

      String currentTimerText() {
        return tester
            .widget<Text>(
              find.byWidgetPredicate(
                (w) => w is Text && RegExp(r'^\d{2}:\d{2}\.\d$').hasMatch(w.data ?? ''),
              ),
            )
            .data!;
      }

      // Fin Phase 2 (+500ms -> 1.5s total) + transition -> Q2 affichée et chrono reprend !
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Q2'), findsOneWidget);
      expect(find.text('EXCELLENT ! 🎉'), findsNothing);
      expect(find.text('⏸'), findsNothing);

      final timerAfterTransition = currentTimerText();
      // Laisser couler 1s -> le chrono a bien repris (< 02:08.0 et différent de timerAfterTransition)
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('02:08.0'), findsNothing);
      expect(currentTimerText(), isNot(timerAfterTransition));

      final timerBeforeWrong = currentTimerText();
      // Taper une mauvaise réponse sur Q2 (A1 != A2) -> BONNE RÉPONSE en pause
      await tester.tap(find.text('A1'));
      await tester.pump();
      expect(h.cards[1].reps, 1);
      expect(h.cards[1].recentFailCount(), 1);
      expect(find.text('⏸'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('BONNE RÉPONSE : 💡'), findsOneWidget);
      expect(currentTimerText(), timerBeforeWrong);

      // Fin Phase 2 -> Q3, puis laisser s'écouler le chrono jusqu'à Game Over
      await tester.pump(const Duration(seconds: 150));
      await tester.pumpAndSettle();
      expect(find.textContaining('Temps écoulé'), findsOneWidget);
      expect(find.text('Rejouer 🔥'), findsOneWidget);
    });

    testWidgets('Appui long sur un choix ouvre Aperçu agrandi avec texte complet et le ferme au relâchement', (WidgetTester tester) async {
      const longAnswer = 'Une réponse très détaillée avec beaucoup de contexte pour vérifier l aperçu complet';
      final h = await _setupTimeAttackHarness(firstBack: longAnswer);

      await tester.pumpWidget(_wrapTimeAttack(
        storage: h.storage,
        deckProvider: h.deckProvider,
        settings: h.settings,
        streak: h.streak,
        stats: h.stats,
        items: h.items,
        cards: h.cards,
      ));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(tester.getCenter(find.text(longAnswer)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Aperçu agrandi'), findsOneWidget);
      expect(find.text('Relâche pour revenir à la liste 👆'), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Aperçu agrandi'), findsNothing);

      // Fermer proprement le timer avant fin de test
      await tester.pump(const Duration(seconds: 130));
      await tester.pumpAndSettle();
    });

    testWidgets('Actions rapides Demain (sans modifier FSRS) et Modifier (pause chrono)', (WidgetTester tester) async {
      final h = await _setupTimeAttackHarness();

      await tester.pumpWidget(_wrapTimeAttack(
        storage: h.storage,
        deckProvider: h.deckProvider,
        settings: h.settings,
        streak: h.streak,
        stats: h.stats,
        items: h.items,
        cards: h.cards,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Q1'), findsOneWidget);
      await tester.tap(find.text('Demain'));
      await tester.pumpAndSettle();

      // Carte 1 reportée sans modifier reps/stats, passage à Q2
      expect(h.cards.first.reps, 0);
      expect(h.stats.todayReviewedCount, 0);
      expect(find.text('Q2'), findsOneWidget);

      // Vérifier pause pendant la modale Modifier
      final chronoBeforeModal = find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').contains(':'),
      );
      final displayedBefore = (tester.widget<Text>(chronoBeforeModal.first)).data!;

      await tester.tap(find.text('Modifier'));
      await tester.pumpAndSettle();
      expect(find.text('⏸'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text(displayedBefore), findsOneWidget);

      // Annuler la modale -> fin de session propre
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(find.text('⏸'), findsNothing);

      await tester.pump(const Duration(seconds: 130));
      await tester.pumpAndSettle();
    });
  });
}
