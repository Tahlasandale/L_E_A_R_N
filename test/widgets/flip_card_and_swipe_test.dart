import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/swipe_mapping.dart';
import 'package:learn_flashcards/widgets/flip_card_3d.dart';
import 'package:learn_flashcards/widgets/swipeable_review_card.dart';

void main() {
  group('FlipCard3D - Zéro spoiler au changement de carte & Multi-flip', () {
    testWidgets('Changer de cardKey remet instantanément la carte côté QUESTION sans jamais montrer le verso de la nouvelle carte', (WidgetTester tester) async {
      bool isFlipped = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    FlipCard3D(
                      cardKey: 1,
                      frontText: 'Question 1',
                      backText: 'Réponse 1',
                      isFlipped: isFlipped,
                      onFlip: () => setState(() => isFlipped = !isFlipped),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      // Carte 1 est initialement retournée (côté RÉPONSE)
      expect(find.text('Réponse 1'), findsOneWidget);
      expect(find.text('Question 1'), findsNothing);

      // Passage brutal à Carte 2 (cardKey: 2, isFlipped: false)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FlipCard3D(
              cardKey: 2,
              frontText: 'Question 2',
              backText: 'Réponse 2 SECRET',
              isFlipped: false,
              onFlip: () {},
            ),
          ),
        ),
      );

      // Vérifier immédiatement (t=0, t=50ms, t=150ms, t=400ms) que le verso de Carte 2 n'apparaît JAMAIS !
      expect(find.text('Question 2'), findsOneWidget);
      expect(find.text('Réponse 2 SECRET'), findsNothing);

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Question 2'), findsOneWidget);
      expect(find.text('Réponse 2 SECRET'), findsNothing);

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Question 2'), findsOneWidget);
      expect(find.text('Réponse 2 SECRET'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('Question 2'), findsOneWidget);
      expect(find.text('Réponse 2 SECRET'), findsNothing);
    });

    testWidgets('Un tap permet de retourner la carte plusieurs fois (Question <-> Réponse)', (WidgetTester tester) async {
      bool isFlipped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return FlipCard3D(
                  cardKey: 10,
                  frontText: 'Ma Question',
                  backText: 'Ma Réponse',
                  isFlipped: isFlipped,
                  onFlip: () => setState(() => isFlipped = !isFlipped),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('Ma Question'), findsOneWidget);

      // 1er tap -> Réponse
      await tester.tap(find.byType(FlipCard3D));
      await tester.pumpAndSettle();
      expect(find.text('Ma Réponse'), findsOneWidget);

      // 2e tap -> re-retourne côté Question
      await tester.tap(find.byType(FlipCard3D));
      await tester.pumpAndSettle();
      expect(find.text('Ma Question'), findsOneWidget);

      // 3e tap -> re-retourne côté Réponse
      await tester.tap(find.byType(FlipCard3D));
      await tester.pumpAndSettle();
      expect(find.text('Ma Réponse'), findsOneWidget);
    });
  });

  group('SwipeableReviewCard - Gestes 4 directions', () {
    testWidgets('Bloque la notation par swipe si canSwipe == false', (WidgetTester tester) async {
      int? rated;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SwipeableReviewCard(
                canSwipe: false,
                onSwiped: (r) => rated = r,
                child: const SizedBox(width: 300, height: 340, child: Text('Carte')),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byType(SwipeableReviewCard), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(rated, isNull);
    });

    testWidgets('Déclenche par défaut Droite=3 (Je sais), Gauche=2 (Trop dur), Haut=4 (Trop facile), Bas=1 (À revoir)', (WidgetTester tester) async {
      final List<int> ratings = [];

      Widget buildCard() {
        return MaterialApp(
          home: Scaffold(
            body: Center(
              child: SwipeableReviewCard(
                canSwipe: true,
                onSwiped: ratings.add,
                child: const SizedBox(width: 300, height: 340, child: Text('Carte')),
              ),
            ),
          ),
        );
      }

      // Droite -> 3 (Je sais)
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(ratings.last, 3);

      // Gauche -> 2 (Trop dur)
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(ratings.last, 2);

      // Haut -> 4 (Trop facile)
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(ratings.last, 4);

      // Bas -> 1 (À revoir)
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(ratings.last, 1);

      expect(ratings, [3, 2, 4, 1]);
    });

    testWidgets('Respecte un SwipeMapping personnalisé depuis les paramètres', (WidgetTester tester) async {
      final customMapping = SwipeMapping.defaults.assign(SwipeDirection.left, 1); // Gauche = 1, Bas = 2
      final List<int> ratings = [];

      Widget buildCustomCard() {
        return MaterialApp(
          home: Scaffold(
            body: Center(
              child: SwipeableReviewCard(
                canSwipe: true,
                swipeMapping: customMapping,
                onSwiped: ratings.add,
                child: const SizedBox(width: 300, height: 340, child: Text('Carte')),
              ),
            ),
          ),
        );
      }

      // Gauche -> 1
      await tester.pumpWidget(buildCustomCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(ratings.last, 1);

      // Bas -> 2
      await tester.pumpWidget(buildCustomCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(ratings.last, 2);
    });

    testWidgets('SwipeMapping.disabled ignore les 4 directions sans déclencher onSwiped', (WidgetTester tester) async {
      final List<int> ratings = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SwipeableReviewCard(
                canSwipe: true,
                swipeMapping: SwipeMapping.disabled,
                onSwiped: ratings.add,
                child: const SizedBox(width: 300, height: 340, child: Text('Carte')),
              ),
            ),
          ),
        ),
      );

      for (final offset in const [
        Offset(180, 0),
        Offset(-180, 0),
        Offset(0, -180),
        Offset(0, 180),
      ]) {
        await tester.drag(find.byType(SwipeableReviewCard), offset);
        await tester.pumpAndSettle();
      }

      expect(ratings, isEmpty);
    });

    testWidgets('Direction mise sur Aucun (0) ignore ce swipe tout en gardant les autres actifs', (WidgetTester tester) async {
      final partialMapping = SwipeMapping.defaults.assign(
        SwipeDirection.left,
        SwipeMapping.noneRating,
      );
      final List<int> ratings = [];

      Widget buildCard() {
        return MaterialApp(
          home: Scaffold(
            body: Center(
              child: SwipeableReviewCard(
                canSwipe: true,
                swipeMapping: partialMapping,
                onSwiped: ratings.add,
                child: const SizedBox(width: 300, height: 340, child: Text('Carte')),
              ),
            ),
          ),
        );
      }

      // Gauche désactivé -> aucun callback
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(ratings, isEmpty);

      // Droite toujours actif -> 3 (Je sais)
      await tester.pumpWidget(buildCard());
      await tester.drag(find.byType(SwipeableReviewCard), const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(ratings, [3]);
    });
  });
}
