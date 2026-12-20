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
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:provider/provider.dart';

Future<MultiProvider> _buildDashboardHarness() async {
  final storage = StorageService();
  for (final name in const ['Eco', 'Droit', 'Maths', 'Physique']) {
    final deck = await storage.createDeck(name, mode: FsrsMode.longTermDays);
    await storage.addCardsToDeck([
      Flashcard()..front = 'Q1_$name'..back = 'R1'..dueDate = DateTime.now(),
    ], deck);
  }

  final deckProvider = DeckProvider(storage);
  await deckProvider.loadDecks();

  return MultiProvider(
    providers: [
      Provider<StorageService>.value(value: storage),
      ChangeNotifierProvider.value(value: deckProvider),
      ChangeNotifierProvider.value(value: SettingsProvider(enablePersistence: false)),
      ChangeNotifierProvider.value(value: StreakProvider(enablePersistence: false)),
      ChangeNotifierProvider.value(value: StatsProvider(enablePersistence: false)),
      ChangeNotifierProvider.value(value: ReviewProvider()),
    ],
    child: const MaterialApp(home: DashboardScreen()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.8.0 - Accueil responsive sans scroll & Verrouillage orientation', () {
    testWidgets('DashboardScreen tient entièrement sans scroll en Portrait (360x680)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(await _buildDashboardHarness());
      await tester.pumpAndSettle();

      expect(find.text('Progression'), findsOneWidget);
      expect(find.text('Révision Classique 🃏'), findsOneWidget);
      expect(find.text('Entraînement QCM 📝'), findsOneWidget);
      final taFinder = find.textContaining('Time Attack ⏱️');
      expect(taFinder, findsOneWidget);

      final bottomRight = tester.getBottomRight(taFinder);
      expect(bottomRight.dy, lessThanOrEqualTo(680.0));
    });

    testWidgets('DashboardScreen tient entièrement sans scroll en Paysage (760x360)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(760, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(await _buildDashboardHarness());
      await tester.pumpAndSettle();

      expect(find.text('Progression'), findsOneWidget);
      expect(find.text('Révision Classique 🃏'), findsOneWidget);
      expect(find.text('Entraînement QCM 📝'), findsOneWidget);
      final taFinder = find.textContaining('Time Attack ⏱️');
      expect(taFinder, findsOneWidget);

      final bottomRight = tester.getBottomRight(taFinder);
      expect(bottomRight.dy, lessThanOrEqualTo(360.0));
    });

    testWidgets('SettingsScreen active le verrouillage de rotation et choisit le sens', (WidgetTester tester) async {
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
        find.text('Orientation de l\'écran'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Libre'), findsOneWidget);
      expect(settings.isOrientationLocked, isFalse);

      await tester.tap(find.text('Verrouiller la rotation'));
      await tester.pumpAndSettle();

      expect(find.text('Verrouillée'), findsOneWidget);
      expect(settings.isOrientationLocked, isTrue);
      expect(settings.screenOrientationMode, ScreenOrientationMode.portraitUp);

      await tester.ensureVisible(find.text('Paysage ←'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paysage ←'));
      await tester.pumpAndSettle();

      expect(settings.screenOrientationMode, ScreenOrientationMode.landscapeLeft);
    });
  });
}
