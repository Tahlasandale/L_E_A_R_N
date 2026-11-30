import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/review_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/review_screen.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:learn_flashcards/widgets/edit_card_modal.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EditCardModal & Boss Duel Integration', () {
    testWidgets('EditCardModal modifie recto/verso et valide les champs vides', (WidgetTester tester) async {
      String savedFront = '';
      String savedBack = '';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  EditCardModal.show(
                    context,
                    initialFront: 'Ancien R',
                    initialBack: 'Ancien V',
                    isReversedDisplay: true,
                    onSave: (f, b) async {
                      savedFront = f;
                      savedBack = b;
                    },
                  );
                },
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();

      expect(find.textContaining('sens inversé'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Nouveau R');
      await tester.enterText(fields.at(1), 'Nouveau V');
      await tester.tap(find.text('Enregistrer 💾'));
      await tester.pumpAndSettle();

      expect(savedFront, 'Nouveau R');
      expect(savedBack, 'Nouveau V');
    });

    testWidgets('ReviewScreen conserve les 4 boutons + lance le Boss Duel en fin de quota sur cartes ratées', (WidgetTester tester) async {
      final storage = StorageService();
      final deck = await storage.createDeck('BossDeck', mode: FsrsMode.longTermDays);
      final now = DateTime.now();

      final dueCard = Flashcard()
        ..front = 'Q Due'
        ..back = 'A Due'
        ..reps = 1
        ..interval = 1
        ..dueDate = now.subtract(const Duration(hours: 1));
      dueCard.recordFail(now: now.subtract(const Duration(days: 1)));

      await storage.addCardsToDeck([dueCard], deck);
      await storage.saveCard(dueCard);

      final deckProvider = DeckProvider(storage);
      await deckProvider.loadDecks();
      final settings = SettingsProvider();
      final streak = StreakProvider();
      final stats = StatsProvider();
      final reviewProvider = ReviewProvider();

      reviewProvider.initSession(
        items: deckProvider.buildReviewItems([dueCard]),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: streak),
            ChangeNotifierProvider.value(value: stats),
            ChangeNotifierProvider.value(value: deckProvider),
            ChangeNotifierProvider.value(value: reviewProvider),
          ],
          child: MaterialApp(
            home: ReviewScreen(
              isIntensiveMinutes: false,
              isDailyQuotaSession: true,
              sessionDeckIds: [deck.id],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Barre d'actions rapides + Flip + 4 boutons conservés
      expect(find.text('Demain'), findsOneWidget);
      expect(find.text('Modifier'), findsOneWidget);
      expect(find.text('Supprimer'), findsOneWidget);

      await tester.tap(find.text('Q Due'));
      await tester.pumpAndSettle();
      expect(find.text('A Due'), findsOneWidget);
      expect(find.text('Je sais'), findsOneWidget);
      expect(find.text('À revoir'), findsOneWidget);
      expect(find.text('Trop facile'), findsOneWidget);
      expect(find.text('Trop dur'), findsOneWidget);

      // Noter "Je sais" -> termine le quota -> déclenche le Boss Duel !
      await tester.tap(find.text('Je sais'));
      await tester.pumpAndSettle();

      expect(reviewProvider.isBossMode, isTrue);
      expect(find.text('⚔️ BOSS FINAL'), findsOneWidget);
      expect(find.text('Passer'), findsOneWidget);

      // Retourner et battre le Boss
      await tester.tap(find.text('Q Due'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Je sais'));
      await tester.pumpAndSettle();

      expect(find.textContaining('VICTOIRE'), findsOneWidget);
    });
  });
}
