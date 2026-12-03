import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/daily_stats.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/stats_screen.dart';
import 'package:learn_flashcards/screens/time_attack_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:learn_flashcards/widgets/stats_story_card.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StatsStoryCard & Partage Story 9:16', () {
    testWidgets('StatsStoryCard rend un format Story 360x640 avec toutes les KPIs', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final heatmap = List<DailyStatsEntry>.generate(
        98,
        (i) => DailyStatsEntry(dateKey: '2026-09-01', reviewedCount: i % 5 == 0 ? 12 : 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatsStoryCard(
                date: DateTime(2026, 12, 2),
                currentStreak: 12,
                bestStreak: 25,
                todayReviewed: 42,
                todayNewCards: 8,
                accuracyPercent: 88,
                bestTimeAttackScore: 19,
                totalReviewsAllTime: 520,
                bossCompletedToday: true,
                heatmapEntries: heatmap,
                minCardsForStreak: 5,
                reviewedToday: true,
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(StatsStoryCard)), const Size(360, 640));
      expect(find.text('12 jours de série'), findsOneWidget);
      expect(find.text('42 rév.'), findsOneWidget);
      expect(find.text('88%'), findsOneWidget);
      expect(find.text('19 pts'), findsOneWidget);
      expect(find.text('520'), findsOneWidget);
      expect(find.text('🏆 Boss vaincu'), findsOneWidget);
    });

    testWidgets('Le bouton Partager de StatsScreen capture un PNG valide 9:16', (WidgetTester tester) async {
      final refDate = DateTime(2026, 12, 2, 14, 0);
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);
      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: refDate);
      await streak.recordReview(nowOverride: refDate, todayReviewedCount: 1, minCardsForStreak: 1);

      Uint8List? capturedBytes;
      String? capturedName;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: MaterialApp(
            home: StatsScreen(
              nowOverride: refDate,
              onShareStoryOverride: (bytes, fileName) async {
                capturedBytes = bytes;
                capturedName = fileName;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share_rounded));
      // Pump un frame pour débloquer WidgetsBinding.instance.endOfFrame
      await tester.pump();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (capturedBytes == null && DateTime.now().isBefore(deadline)) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();

      expect(capturedName, 'kawaii_flashcards_story_2026-12-02.png');
      expect(capturedBytes, isNotNull);
      expect(capturedBytes!.length, greaterThan(100));
      // En-tête magique PNG : 0x89 'P' 'N' 'G'
      expect(capturedBytes!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  group('TimeAttackScreen - Durées configurables & Seuil Streak', () {
    testWidgets('Utilise la durée/bonus personnalisés (45s / +5s) et attend minCardsForStreak avant de valider la streak', (WidgetTester tester) async {
      final storage = StorageService();
      final deck = await storage.createDeck('TA Custom', mode: FsrsMode.longTermDays);
      final cards = [
        Flashcard()..front = 'Q1'..back = 'A1'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q2'..back = 'A2'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q3'..back = 'A3'..dueDate = DateTime.now(),
        Flashcard()..front = 'Q4'..back = 'A4'..dueDate = DateTime.now(),
      ];
      await storage.addCardsToDeck(cards, deck);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();
      final settings = SettingsProvider(enablePersistence: false);
      await settings.setTimeAttackInitialSeconds(45);
      await settings.setTimeAttackBonusSeconds(5);
      await settings.setMinCardsForStreak(3);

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

      expect(find.text('00:45.0'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('00:43.0'), findsOneWidget);

      // Carte 1 (bonne réponse A1) -> +5s ⚡ (00:48.0), chrono en pause pendant 450ms + 1000ms, 1/3 -> streak encore 0
      await tester.tap(find.text('A1'));
      await tester.pump();
      expect(find.text('+5s ⚡'), findsOneWidget);
      expect(find.text('00:48.0'), findsOneWidget);
      expect(stats.todayReviewedCount, 1);
      expect(streak.currentStreak, 0);

      // Phase 1 (450ms) + Phase 2 (1000ms) -> GRANDE RÉPONSE puis Q2 (chrono resté à 00:48.0 !)
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('EXCELLENT ! 🎉'), findsOneWidget);
      expect(find.text('00:48.0'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();

      // Carte 2 (bonne réponse A2) -> 2/3 -> streak encore 0
      await tester.tap(find.text('A2'));
      await tester.pump();
      expect(stats.todayReviewedCount, 2);
      expect(streak.currentStreak, 0);

      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      // Carte 3 (A3) -> 3/3 -> streak validée à 1 !
      await tester.tap(find.text('A3'));
      await tester.pump();
      expect(stats.todayReviewedCount, 3);
      expect(streak.currentStreak, 1);
      expect(streak.reviewedToday, isTrue);

      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
    });
  });
}
