import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/widgets/card_detail_sheet.dart';

void main() {
  group('CardDetailSheet - Inspecteur FSRS de carte en jours', () {
    testWidgets('Affiche le contenu complet et toutes les statistiques FSRS en jours', (WidgetTester tester) async {
      final now = DateTime(2026, 12, 1, 12, 0);
      final card = Flashcard()
        ..id = 1
        ..front = 'Quelle est la complexité moyenne du Quicksort ?'
        ..back = 'O(n log n)'
        ..reps = 6
        ..interval = 14.0
        ..stability = 14.5
        ..difficulty = 4.2
        ..lapses = 1
        ..dueDate = DateTime(2026, 12, 10)
        ..lastReviewed = DateTime(2026, 11, 26);
      card.recordFail(now: DateTime.utc(2026, 11, 28, 10));

      bool edited = false;
      bool skipped = false;
      bool reset = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CardDetailSheet(
                card: card,
                referenceTime: now,
                onEdit: () => edited = true,
                onSkipTomorrow: () => skipped = true,
                onResetFsrs: () => reset = true,
              ),
            ),
          ),
        ),
      );

      // Recto & Verso complets
      expect(find.text('Quelle est la complexité moyenne du Quicksort ?'), findsOneWidget);
      expect(find.text('O(n log n)'), findsOneWidget);

      // Statistiques FSRS en jours
      expect(find.text('En cours'), findsOneWidget);
      expect(find.text('14 j'), findsOneWidget);
      expect(find.text('14.5 j'), findsOneWidget);
      expect(find.text('4.2 / 10'), findsOneWidget);
      expect(find.text('6'), findsOneWidget); // reps
      expect(find.text('1'), findsWidgets); // lapses / 7j fails
      expect(find.textContaining('Dans 9 j'), findsOneWidget);
      expect(find.textContaining('%'), findsWidgets); // Rétention estimée

      // Actions rapides
      await tester.ensureVisible(find.text('Modifier'));
      await tester.tap(find.text('Modifier'));
      expect(edited, isTrue);

      await tester.ensureVisible(find.text('Demain'));
      await tester.tap(find.text('Demain'));
      expect(skipped, isTrue);

      await tester.ensureVisible(find.text('Reset FSRS'));
      await tester.tap(find.text('Reset FSRS'));
      expect(reset, isTrue);
    });

    testWidgets('Affiche le statut Nouvelle pour une carte jamais révisée', (WidgetTester tester) async {
      final now = DateTime(2026, 12, 1, 12, 0);
      final card = Flashcard()
        ..id = 2
        ..front = 'TCP port HTTP'
        ..back = '80'
        ..reps = 0
        ..interval = 0.0
        ..dueDate = DateTime(2026, 12, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CardDetailSheet(
                card: card,
                referenceTime: now,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Nouvelle'), findsOneWidget);
      expect(find.text('Aujourd\'hui'), findsOneWidget);
      expect(find.text('Jamais révisée'), findsOneWidget);
    });
  });
}
