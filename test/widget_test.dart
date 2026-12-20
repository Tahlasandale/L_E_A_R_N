import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/main_navigation_screen.dart';
import 'package:learn_flashcards/screens/settings_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:learn_flashcards/widgets/adaptive_text.dart';
import 'package:learn_flashcards/widgets/flip_card_3d.dart';
import 'package:learn_flashcards/widgets/kawaii_button.dart';

class _FakeStorageService extends StorageService {
  @override
  Future<List<Deck>> getAllDecks() async => [];

  @override
  Future<List<Flashcard>> getAllCards() async => [];
}

void main() {
  testWidgets('KawaiiButton réagit au clic et affiche son contenu', (WidgetTester tester) async {
    bool clicked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: KawaiiButton(
              onPressed: () => clicked = true,
              child: const Text('Bouton Test'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Bouton Test'), findsOneWidget);

    await tester.tap(find.text('Bouton Test'));
    await tester.pumpAndSettle();

    expect(clicked, isTrue);
  });

  testWidgets('FlipCard3D affiche la question et déclenche le retournement', (WidgetTester tester) async {
    bool flipped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FlipCard3D(
              frontText: 'Question Front',
              backText: 'Réponse Back',
              isFlipped: false,
              onFlip: () => flipped = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Question Front'), findsOneWidget);
    expect(find.text('QUESTION'), findsOneWidget);

    // Tap pour retourner
    await tester.tap(find.text('Question Front'));
    await tester.pumpAndSettle();

    expect(flipped, isTrue);
  });

  testWidgets('FlipCard3D gère un texte très long avec défilement sans déborder', (WidgetTester tester) async {
    final longQuestion = 'Question très longue avec beaucoup de détails techniques et mathématiques ' * 5;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FlipCard3D(
              frontText: longQuestion,
              backText: 'Réponse',
              isFlipped: false,
              onFlip: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.text(longQuestion), findsOneWidget);

    // Faire défiler verticalement
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -100));
    await tester.pumpAndSettle();
  });

  testWidgets('AdaptiveText affiche le texte sur une ligne sans déborder', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 100,
              child: AdaptiveText('Texte très long pour tester l\'ajustement'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Texte très long pour tester l\'ajustement'), findsOneWidget);
  });

  testWidgets('AdaptiveText supporte les retours à la ligne avec maxLines > 1', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 100,
              child: AdaptiveText(
                'Question mathématique avec formule longue',
                maxLines: 3,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Question mathématique avec formule longue'), findsOneWidget);
  });

  testWidgets('MainNavigationScreen permet de naviguer au swipe entre Accueil, Mes Paquets, Stats et Réglages', (WidgetTester tester) async {
    final fakeStorage = _FakeStorageService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<StorageService>.value(value: fakeStorage),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => DeckProvider(fakeStorage)),
          ChangeNotifierProvider(create: (_) => ReviewProvider()),
          ChangeNotifierProvider(create: (_) => StreakProvider()),
          ChangeNotifierProvider(create: (_) => StatsProvider()),
        ],
        child: const MaterialApp(
          home: MainNavigationScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Au départ, sur l'accueil
    expect(find.text('Flashcards ⚡'), findsOneWidget);
    expect(find.text('Nouveau Paquet 📚'), findsNothing);
    expect(find.text('Taux de Rétention FSRS'), findsNothing);

    // Swipe vers la gauche -> affiche Mes Paquets
    await tester.flingFrom(const Offset(600, 120), const Offset(-450, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Mes Paquets 📚'), findsOneWidget);

    // Swipe vers la gauche -> affiche Stats
    await tester.flingFrom(const Offset(600, 120), const Offset(-450, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Statistiques 📊'), findsOneWidget);

    // Swipe vers la gauche -> affiche Réglages
    await tester.flingFrom(const Offset(600, 120), const Offset(-450, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Algorithme FSRS'), findsOneWidget);

    // Swipe vers la droite -> revient à Stats
    await tester.flingFrom(const Offset(200, 120), const Offset(450, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Statistiques 📊'), findsOneWidget);

    // Tap sur le bouton Accueil de la barre de navigation
    await tester.tap(find.text('Accueil'));
    await tester.pumpAndSettle();

    expect(find.text('Flashcards ⚡'), findsOneWidget);
  });

  testWidgets('SettingsScreen affiche le taux de rétention et réagit aux préréglages', (WidgetTester tester) async {
    final settingsProvider = SettingsProvider();
    final fakeStorage = _FakeStorageService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<StorageService>.value(value: fakeStorage),
          ChangeNotifierProvider(create: (_) => DeckProvider(fakeStorage)),
          ChangeNotifierProvider.value(value: settingsProvider),
        ],
        child: const MaterialApp(
          home: SettingsScreen(),
        ),
      ),
    );

    await tester.tap(find.text('Algorithme FSRS'));
    await tester.pumpAndSettle();

    expect(find.text('Taux de Rétention FSRS'), findsOneWidget);
    expect(find.text('90%'), findsWidgets); // Badge header + carte
    expect(find.text('90% 🎯'), findsOneWidget); // Preset chip

    // Tap sur le preset 95%
    await tester.tap(find.text('95% ⚡'));
    await tester.pumpAndSettle();

    expect(settingsProvider.desiredRetention, 0.95);
    expect(find.text('95%'), findsWidgets); // Badge mis à jour
  });
}
