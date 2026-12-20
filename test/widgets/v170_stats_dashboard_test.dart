import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/dashboard_screen.dart';
import 'package:learn_flashcards/screens/settings_screen.dart';
import 'package:learn_flashcards/screens/stats_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.7.0 - Accueil configurable, Camembert & Temps 7 jours', () {
    testWidgets('DashboardScreen affiche Jamais vues par défaut et respecte 1..3 slots configurables', (WidgetTester tester) async {
      final storage = StorageService();
      final deck = await storage.createDeck('Eco', mode: FsrsMode.longTermDays);
      final now = DateTime.now();
      await storage.addCardsToDeck([
        Flashcard()..front = 'U1'..back = 'R1'..reps = 0..dueDate = now,
        Flashcard()..front = 'U2'..back = 'R2'..reps = 0..dueDate = now,
        Flashcard()..front = 'K1'..back = 'R3'..reps = 3..dueDate = now.add(const Duration(days: 5)),
        Flashcard()..front = 'D1'..back = 'R4'..reps = 2..dueDate = now.subtract(const Duration(days: 1)),
      ], deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);
      final review = ReviewProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
            ChangeNotifierProvider.value(value: review),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Défaut v1.7.0 : Jamais vues (2), À réviser (3), Série (0)
      expect(find.text('Jamais vues'), findsOneWidget);
      expect(find.text('Total cartes'), findsNothing);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('À réviser'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Série'), findsOneWidget);

      // Passer à 2 slots : Cartes sues (1) et % Retenu (50%)
      await settings.setDashboardStatCount(2);
      await settings.setDashboardStatSlot(0, DashboardStatType.knownCards);
      await settings.setDashboardStatSlot(1, DashboardStatType.retentionRate);
      await tester.pumpAndSettle();

      expect(find.text('Cartes sues'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Retenu'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('À réviser'), findsNothing);
    });

    testWidgets('SettingsScreen permet de régler le nombre de slots (1..3) de l Accueil', (WidgetTester tester) async {
      final storage = StorageService();
      final deckProvider = DeckProvider(storage);
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Interface & Affichage'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Statistiques de l\'Accueil'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Slot 1'), findsOneWidget);
      expect(find.text('Slot 2'), findsOneWidget);
      expect(find.text('Slot 3'), findsOneWidget);

      await tester.tap(find.text('2 stats'));
      await tester.pumpAndSettle();
      expect(settings.dashboardStatCount, 2);
      expect(find.text('Slot 3'), findsNothing);
    });

    testWidgets('StatsScreen affiche le camembert global des cartes et le diagramme de temps 7 jours', (WidgetTester tester) async {
      final refDate = DateTime(2026, 12, 10, 14, 0);
      final storage = StorageService();
      final deck = await storage.createDeck('Droit', mode: FsrsMode.longTermDays);
      await storage.addCardsToDeck([
        Flashcard()..front = 'U1'..back = 'R1'..reps = 0..dueDate = refDate,
        Flashcard()..front = 'U2'..back = 'R2'..reps = 0..dueDate = refDate,
        Flashcard()..front = 'K1'..back = 'R3'..reps = 3..dueDate = refDate.add(const Duration(days: 5)),
        Flashcard()..front = 'D1'..back = 'R4'..reps = 2..dueDate = refDate.subtract(const Duration(days: 1)),
      ], deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);

      // 900s auj (15m) + 500s hier = 1400s / 7 = 200s (3m/j), total 23m
      await stats.addTimeSpentSeconds(900, nowOverride: refDate);
      await stats.addTimeSpentSeconds(500, nowOverride: refDate.subtract(const Duration(days: 1)));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: MaterialApp(home: StatsScreen(nowOverride: refDate)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('État global des cartes'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('maîtrisées'), findsOneWidget);
      expect(find.textContaining('50% retenues'), findsOneWidget);
      expect(find.text('3 à réviser'), findsOneWidget);
      expect(find.text('Sues (retenues)'), findsOneWidget);
      expect(find.text('Non sues (à revoir)'), findsOneWidget);
      expect(find.text('Jamais vues'), findsOneWidget);
      expect(find.text('Auj. : En attente'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Temps passé (7 derniers jours)'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Temps passé (7 derniers jours)'), findsOneWidget);
      expect(find.text('Moy. : 3m/j'), findsOneWidget);
      expect(find.text('Aujourd\'hui : 15m  •  Total 7j : 23m'), findsOneWidget);
    });
  });
}
