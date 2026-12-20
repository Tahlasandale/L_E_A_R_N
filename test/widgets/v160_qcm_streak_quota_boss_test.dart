import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:learn_flashcards/models/daily_stats.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/qcm_screen.dart';
import 'package:learn_flashcards/screens/stats_screen.dart';
import 'package:learn_flashcards/screens/time_attack_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:learn_flashcards/widgets/stats_story_card.dart';
import 'package:provider/provider.dart';

class _BossMockStorage extends StorageService {
  final List<Flashcard> bossCards;

  _BossMockStorage(this.bossCards);

  @override
  Future<List<Deck>> getAllDecks() async => [];

  @override
  Future<List<Flashcard>> getAllCards() async => bossCards;

  @override
  Future<void> saveCard(Flashcard card) async {}

  @override
  Future<List<Flashcard>> getTopFailedCardsLastWeek({
    List<Id>? deckIds,
    int limit = 3,
    DateTime? now,
  }) async {
    return bossCards.take(limit).toList();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.6.0 - Série QCM, Boss Duel universel & Heatmap dynamique', () {
    testWidgets('QcmScreen suit la série en direct, enregistre le record et lance le Boss Duel en fin de quota', (WidgetTester tester) async {
      final bossCard = Flashcard()
        ..id = 99
        ..front = 'Boss Question ?'
        ..back = 'Boss Reponse'
        ..dueDate = DateTime.now();
      final storage = _BossMockStorage([bossCard]);
      final deckProvider = DeckProvider(storage);
      final reviewProvider = ReviewProvider();
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);

      final c1 = Flashcard()..id = 1..front = 'Q1'..back = 'R1'..dueDate = DateTime.now();
      final c2 = Flashcard()..id = 2..front = 'Q2'..back = 'R2'..dueDate = DateTime.now();
      final c3 = Flashcard()..id = 3..front = 'Q3'..back = 'R3'..dueDate = DateTime.now();
      final c4 = Flashcard()..id = 4..front = 'Q4'..back = 'R4'..dueDate = DateTime.now();
      final pool = [c1, c2, c3, c4, bossCard];

      reviewProvider.initSession(cards: [c1, c2]);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: reviewProvider),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: MaterialApp(
            home: QcmScreen(
              poolCards: pool,
              isDailyQuotaSession: true,
              sessionDeckIds: const [1],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Q1 -> R1 -> série ×1
      await tester.tap(find.text('R1'));
      await tester.pump();
      expect(find.text('🔥 ×1'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      // Q2 -> R2 -> série ×2 et record enregistré
      await tester.tap(find.text('R2'));
      await tester.pump();
      expect(find.text('🔥 ×2'), findsOneWidget);
      expect(stats.allTimeBestQcmStreak, 2);
      expect(settings.bestQcmStreak, 2);

      // Fin quota -> Boss Duel déclenché automatiquement !
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.text('⚔️ DUEL DU BOSS'), findsOneWidget);
      expect(find.text('Boss Question ?'), findsOneWidget);

      // Vaincre le Boss -> Victoire Boss + badge record QCM
      await tester.tap(find.text('Boss Reponse'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      expect(find.text('🏆 Boss Vaincu !'), findsOneWidget);
      expect(find.textContaining('NOUVEAU RECORD SÉRIE QCM : ×3'), findsOneWidget);
    });

    testWidgets('TimeAttackScreen en session quota présente le quota puis le Boss Duel puis termine en victoire', (WidgetTester tester) async {
      final bossCard = Flashcard()
        ..id = 99
        ..front = 'Boss TA ?'
        ..back = 'Boss TA Rep'
        ..dueDate = DateTime.now();
      final storage = _BossMockStorage([bossCard]);
      final deckProvider = DeckProvider(storage);
      final settings = SettingsProvider(enablePersistence: false);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);

      final c1 = Flashcard()..id = 1..front = 'Q1'..back = 'R1'..dueDate = DateTime.now();
      final c2 = Flashcard()..id = 2..front = 'Q2'..back = 'R2'..dueDate = DateTime.now();
      final c3 = Flashcard()..id = 3..front = 'Q3'..back = 'R3'..dueDate = DateTime.now();
      final c4 = Flashcard()..id = 4..front = 'Q4'..back = 'R4'..dueDate = DateTime.now();
      final pool = [c1, c2, c3, c4, bossCard];

      final items = [c1, c2]
          .map((c) => ReviewItem(
                card: c,
                isReversed: false,
                deckMode: FsrsMode.longTermDays,
                instanceKey: '${c.id}_ta_quota',
              ))
          .toList();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: MaterialApp(
            home: TimeAttackScreen(
              sessionItems: items,
              poolCards: pool,
              random: Random(1),
              isDailyQuotaSession: true,
              sessionDeckIds: const [1],
            ),
          ),
        ),
      );
      await tester.pump();

      // Q1 -> R1
      await tester.tap(find.text('R1'));
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      // Q2 -> R2 -> fin quota -> Boss Duel
      await tester.tap(find.text('R2'));
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      expect(find.text('⚔️ QUESTION BOSS'), findsOneWidget);
      expect(find.text('Boss TA ?'), findsOneWidget);

      // Vaincre le Boss -> écran Victoire Boss !
      await tester.tap(find.text('Boss TA Rep'));
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      expect(find.text('🏆 VICTOIRE BOSS ! 🏆'), findsOneWidget);
      expect(stats.todayBossCompleted, isTrue);
    });

    testWidgets('StatsScreen et StatsStoryCard affichent la série QCM et la légende de seuil dynamique', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final refDate = DateTime(2026, 12, 10, 14, 0);
      final settings = SettingsProvider(enablePersistence: false);
      await settings.setMinCardsForStreak(10);
      final streak = StreakProvider(enablePersistence: false);
      final stats = StatsProvider(enablePersistence: false);
      await stats.recordQcmStreak(14, nowOverride: refDate);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
          ],
          child: MaterialApp(
            home: StatsScreen(nowOverride: refDate),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Série QCM'), findsOneWidget);
      expect(find.text('×14'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Seuil : 10/j'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Seuil : 10/j'), findsOneWidget);

      final heatmap = List<DailyStatsEntry>.generate(
        98,
        (i) => DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: i % 3 == 0 ? 15 : 5),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatsStoryCard(
                date: refDate,
                currentStreak: 4,
                bestStreak: 12,
                todayReviewed: 15,
                todayNewCards: 3,
                accuracyPercent: 90,
                bestTimeAttackScore: 22,
                bestQcmStreak: 14,
                totalReviewsAllTime: 300,
                bossCompletedToday: true,
                heatmapEntries: heatmap,
                minCardsForStreak: 10,
                reviewedToday: true,
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(StatsStoryCard)), const Size(360, 640));
      expect(find.text('Meilleure série QCM : ×14'), findsOneWidget);
    });
  });
}
