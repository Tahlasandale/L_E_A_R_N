import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/dashboard_screen.dart';
import 'package:learn_flashcards/screens/deck_detail_screen.dart';
import 'package:learn_flashcards/screens/deck_manager_screen.dart';
import 'package:learn_flashcards/screens/qcm_screen.dart';
import 'package:learn_flashcards/screens/review_screen.dart';
import 'package:learn_flashcards/screens/settings_screen.dart';
import 'package:learn_flashcards/screens/stats_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:learn_flashcards/theme/catppuccin.dart';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final fontData = file.readAsBytesSync();
  final fontLoader = FontLoader(family);
  fontLoader.addFont(Future.value(ByteData.view(
    fontData.buffer,
    fontData.offsetInBytes,
    fontData.lengthInBytes,
  )));
  await fontLoader.load();
}

Widget _wrapScreen({
  required Widget home,
  required StorageService storage,
  required DeckProvider deckProvider,
  required ReviewProvider reviewProvider,
  required SettingsProvider settingsProvider,
  StreakProvider? streakProvider,
  StatsProvider? statsProvider,
}) {
  final streak = streakProvider ??
      (StreakProvider()
        ..resetForTest(
          currentStreak: 5,
          bestStreak: 12,
          lastReviewDate: DateTime.now(),
        ));

  final stats = statsProvider ?? StatsProvider();

  return MultiProvider(
    providers: [
      Provider<StorageService>.value(value: storage),
      ChangeNotifierProvider.value(value: settingsProvider),
      ChangeNotifierProvider.value(value: streak),
      ChangeNotifierProvider.value(value: stats),
      ChangeNotifierProvider.value(value: deckProvider),
      ChangeNotifierProvider.value(value: reviewProvider),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Catppuccin.themeData.copyWith(
        textTheme: Catppuccin.themeData.textTheme.apply(
          fontFamily: 'Nunito',
          fontFamilyFallback: const ['NotoColorEmoji', 'DroidSansFallback', 'DejaVuSans', 'NotoSansThai', 'Roboto'],
        ),
      ),
      home: home,
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    await _loadFont('Nunito', 'test/assets/fonts/Nunito.ttf');
    await _loadFont('Roboto', 'test/assets/fonts/Roboto-Regular.ttf');
    await _loadFont('MaterialIcons', 'test/assets/fonts/MaterialIcons-Regular.otf');
    await _loadFont('DroidSansFallback', 'test/assets/fonts/DroidSansFallback.ttf');
    await _loadFont('NotoColorEmoji', 'test/assets/fonts/NotoColorEmoji.ttf');
    await _loadFont('DejaVuSans', 'test/assets/fonts/DejaVuSans.ttf');
    await _loadFont('NotoSansThai', 'test/assets/fonts/NotoSansThai.ttf');
  });

  void setMobileView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<Map<String, dynamic>> setupTestData() async {
    final storage = StorageService();
    final refNow = DateTime(2026, 11, 30, 12, 0);

    // 1. Vocabulaire Japonais
    final deckJap = await storage.createDeck('Vocabulaire Japonais', mode: FsrsMode.longTermDays);
    final japCards = [
      Flashcard()..front = '桜 (Sakura)'..back = 'Fleur de cerisier'..reps = 3..interval = 5..stability = 5.2..difficulty = 4.6..ease = 2.5..dueDate = DateTime(2026, 11, 30)..lastReviewed = DateTime(2026, 11, 25),
      Flashcard()..front = '猫 (Neko)'..back = 'Chat'..reps = 4..interval = 12..stability = 12.4..difficulty = 4.1..ease = 2.6..dueDate = DateTime(2026, 11, 29)..lastReviewed = DateTime(2026, 11, 17),
      Flashcard()..front = '水 (Mizu)'..back = 'Eau'..reps = 2..interval = 2..stability = 2.1..difficulty = 5.5..ease = 2.3..dueDate = DateTime(2026, 11, 28)..lastReviewed = DateTime(2026, 11, 26),
      Flashcard()..front = '山 (Yama)'..back = 'Montagne'..reps = 1..interval = 1..stability = 1.2..difficulty = 5.0..ease = 2.5..dueDate = DateTime(2026, 12, 1)..lastReviewed = refNow,
      Flashcard()..front = '川 (Kawa)'..back = 'Rivière'..reps = 5..interval = 24..stability = 24.8..difficulty = 3.5..ease = 2.7..dueDate = DateTime(2026, 12, 8)..lastReviewed = DateTime(2026, 11, 14),
      Flashcard()..front = '火 (Hi)'..back = 'Feu'..reps = 2..interval = 3..stability = 3.2..difficulty = 4.9..ease = 2.4..dueDate = DateTime(2026, 11, 30)..lastReviewed = DateTime(2026, 11, 27),
    ];
    await storage.addCardsToDeck(japCards, deckJap);

    // 2. Formules Trigonométrie
    final deckTrigo = await storage.createDeck('Formules Trigonométrie', mode: FsrsMode.longTermDays);
    final trigoCards = [
      Flashcard()..front = 'cos²(x) + sin²(x)'..back = '1'..reps = 6..interval = 30..stability = 31.0..difficulty = 2.9..ease = 2.8..dueDate = DateTime(2026, 11, 29)..lastReviewed = DateTime(2026, 10, 30),
      Flashcard()..front = 'tan(x)'..back = 'sin(x) / cos(x)'..reps = 3..interval = 6..stability = 6.1..difficulty = 4.5..ease = 2.5..dueDate = DateTime(2026, 11, 30)..lastReviewed = DateTime(2026, 11, 24),
      Flashcard()..front = 'cos(2x)'..back = 'cos²(x) - sin²(x)'..reps = 2..interval = 3..stability = 3.0..difficulty = 5.1..ease = 2.4..dueDate = DateTime(2026, 12, 3)..lastReviewed = refNow,
    ];
    await storage.addCardsToDeck(trigoCards, deckTrigo);

    // 3. Biologie Cellulaire
    final deckBio = await storage.createDeck('Biologie Cellulaire', mode: FsrsMode.longTermDays);
    final bioCards = [
      Flashcard()..front = 'Mitochondrie'..back = 'Centrale énergétique (ATP)'..reps = 5..interval = 14..stability = 14.2..difficulty = 4.0..ease = 2.6..dueDate = DateTime(2026, 11, 29)..lastReviewed = DateTime(2026, 11, 15),
      Flashcard()..front = 'Ribosome'..back = 'Synthèse des protéines'..reps = 3..interval = 7..stability = 7.1..difficulty = 4.6..ease = 2.5..dueDate = DateTime(2026, 12, 3)..lastReviewed = DateTime(2026, 11, 26),
      Flashcard()..front = 'Réticulum endoplasmique'..back = 'Transport des macromolécules'..reps = 1..interval = 1..stability = 1.2..difficulty = 5.2..ease = 2.4..dueDate = DateTime(2026, 11, 30)..lastReviewed = DateTime(2026, 11, 29),
    ];
    await storage.addCardsToDeck(bioCards, deckBio);

    // 4. Histoire Moderne (Inactif)
    final deckHist = await storage.createDeck('Histoire Moderne', mode: FsrsMode.longTermDays);
    deckHist.isActive = false;
    final histCards = [
      Flashcard()..front = 'Prise de la Bastille'..back = '14 juillet 1789'..reps = 8..interval = 45..stability = 46.5..difficulty = 2.7..ease = 2.8..dueDate = DateTime(2026, 12, 10)..lastReviewed = DateTime(2026, 10, 26),
    ];
    await storage.addCardsToDeck(histCards, deckHist);

    final deckProvider = DeckProvider(storage);
    await deckProvider.loadDecks();

    final settingsProvider = SettingsProvider();

    return {
      'storage': storage,
      'deckProvider': deckProvider,
      'settingsProvider': settingsProvider,
      'deckJap': deckJap,
      'deckTrigo': deckTrigo,
      'deckBio': deckBio,
      'japCards': japCards,
      'trigoCards': trigoCards,
    };
  }

  testWidgets('Screenshot: Dashboard Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final deckProvider = data['deckProvider'] as DeckProvider;
    final deckJap = data['deckJap'] as Deck;
    final deckTrigo = data['deckTrigo'] as Deck;

    deckProvider.clearSelection();
    deckProvider.toggleDeckSelection(deckJap.id);
    deckProvider.toggleDeckSelection(deckTrigo.id);

    final reviewProvider = ReviewProvider();

    await tester.pumpWidget(_wrapScreen(
      home: const DashboardScreen(),
      storage: data['storage'],
      deckProvider: deckProvider,
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/dashboard.png'),
    );
  });

  testWidgets('Screenshot: Decks Manager Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final reviewProvider = ReviewProvider();

    await tester.pumpWidget(_wrapScreen(
      home: const DeckManagerScreen(),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/decks.png'),
    );
  });

  testWidgets('Screenshot: Deck Detail Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final reviewProvider = ReviewProvider();
    final deckJap = data['deckJap'] as Deck;

    await tester.pumpWidget(_wrapScreen(
      home: DeckDetailScreen(deck: deckJap),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/deck_detail.png'),
    );
  });

  testWidgets('Screenshot: Review 3D Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final japCards = data['japCards'] as List<Flashcard>;

    final reviewProvider = ReviewProvider();
    reviewProvider.initSession(cards: [japCards[0], japCards[1], japCards[2]]);
    // Retourner la carte pour afficher le verso et les 4 boutons de notation
    reviewProvider.flipCard();

    await tester.pumpWidget(_wrapScreen(
      home: const ReviewScreen(),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/review.png'),
    );
  });

  testWidgets('Screenshot: QCM 4 Lines Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final japCards = data['japCards'] as List<Flashcard>;
    final trigoCards = data['trigoCards'] as List<Flashcard>;

    final reviewProvider = ReviewProvider(random: math.Random(42));
    reviewProvider.initSession(cards: [japCards[0], japCards[1]]);

    await tester.pumpWidget(_wrapScreen(
      home: QcmScreen(
        poolCards: [...japCards, ...trigoCards],
      ),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/qcm.png'),
    );
  });

  testWidgets('Screenshot: Settings Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final reviewProvider = ReviewProvider();

    await tester.pumpWidget(_wrapScreen(
      home: const SettingsScreen(),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
    ));

    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/settings.png'),
    );
  });

  testWidgets('Screenshot: Stats Screen', (WidgetTester tester) async {
    setMobileView(tester);
    final data = await setupTestData();
    final reviewProvider = ReviewProvider();
    final statsProvider = StatsProvider();
    final now = DateTime(2026, 11, 30, 12, 0);
    final entries = <String, dynamic>{};
    for (int i = 0; i < 42; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final y = day.year.toString().padLeft(4, '0');
      final m = day.month.toString().padLeft(2, '0');
      final d = day.day.toString().padLeft(2, '0');
      final key = '$y-$m-$d';
      final count = (i * 7 + 3) % 40;
      entries[key] = {
        'dateKey': key,
        'reviewedCount': count,
        'newCardsCount': count < 4 ? count : 4,
        'againCount': count ~/ 5,
        'hardCount': count ~/ 6,
        'goodCount': count - (count ~/ 5) - (count ~/ 6),
        'easyCount': 0,
        'bossCompleted': i % 4 == 0,
        'bestTimeAttackScore': i == 0 ? 24 : 0,
      };
    }
    await statsProvider.importJson({
      'allTimeBestTimeAttackScore': 24,
      'entries': entries,
    }, save: false, notify: false);

    await tester.pumpWidget(_wrapScreen(
      home: StatsScreen(nowOverride: now),
      storage: data['storage'],
      deckProvider: data['deckProvider'],
      reviewProvider: reviewProvider,
      settingsProvider: data['settingsProvider'],
      statsProvider: statsProvider,
    ));

    await tester.runAsync(() async {
      final element = tester.element(find.byType(StatsScreen));
      await precacheImage(const AssetImage('assets/boss/boss_mascot.png'), element);
    });
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/stats.png'),
    );
  });
}
