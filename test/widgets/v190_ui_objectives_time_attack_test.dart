import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/widgets/card_breakdown_pie_card.dart';
import 'package:learn_flashcards/widgets/settings_section_card.dart';
import 'package:learn_flashcards/widgets/stats_objectives_card.dart';

void main() {
  group('v1.9.0 TimeAttackWrongAnswerMode', () {
    test('défaut nextCard et persistance JSON round-trip', () async {
      final settings = SettingsProvider(enablePersistence: false);
      expect(settings.timeAttackWrongAnswerMode, TimeAttackWrongAnswerMode.nextCard);

      await settings.setTimeAttackWrongAnswerMode(
        TimeAttackWrongAnswerMode.retryUntilCorrect,
      );
      expect(
        settings.timeAttackWrongAnswerMode,
        TimeAttackWrongAnswerMode.retryUntilCorrect,
      );

      final exported = settings.toJson();
      final restored = SettingsProvider(enablePersistence: false);
      await restored.importJson(exported, save: false);
      expect(
        restored.timeAttackWrongAnswerMode,
        TimeAttackWrongAnswerMode.retryUntilCorrect,
      );
    });
  });

  group('v1.9.0 ObjectiveProgress & StatsObjectivesCard', () {
    test('calcule correctement les paliers débloqués et le ratio', () {
      final p0 = ObjectiveProgress.compute(
        currentValue: 0,
        tiers: [3, 7, 14],
      );
      expect(p0.unlockedCount, 0);
      expect(p0.nextTarget, 3);
      expect(p0.isMaxed, isFalse);
      expect(p0.progressRatio, 0.0);

      final p1 = ObjectiveProgress.compute(
        currentValue: 5,
        tiers: [3, 7, 14],
      );
      expect(p1.unlockedCount, 1);
      expect(p1.nextTarget, 7);
      expect(p1.isMaxed, isFalse);
      expect(p1.progressRatio, closeTo(0.5, 0.001));

      final pMax = ObjectiveProgress.compute(
        currentValue: 20,
        tiers: [3, 7, 14],
      );
      expect(pMax.unlockedCount, 3);
      expect(pMax.isMaxed, isTrue);
      expect(pMax.progressRatio, 1.0);
    });

    testWidgets('affiche les objectifs progressifs et le nombre de paliers', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatsObjectivesCard(
                bestStreak: 7,
                totalReviews: 120,
                knownCards: 30,
                bestQcmStreak: 15,
                bestTimeAttackScore: 25,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Objectifs progressifs'), findsOneWidget);
      expect(find.text('Série (record)'), findsOneWidget);
      expect(find.text('Meilleure série QCM'), findsOneWidget);
      expect(find.text('8 / 26 paliers'), findsOneWidget);
    });
  });

  group('v1.9.0 CardBreakdownPieCard cohérence %', () {
    testWidgets('affiche le même % maîtrisées au centre et dans la légende', (tester) async {
      const stats = CardBreakdownStats(
        totalCards: 200,
        knownCards: 80,
        toReviewCards: 20,
        unseenCards: 100,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CardBreakdownPieCard(stats: stats),
          ),
        ),
      );

      // 80 / 200 = 40% au centre ET 80 (40%) dans la légende,
      // et 80 / 100 vues = 80% retenues dans le pied de carte.
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('maîtrisées'), findsOneWidget);
      expect(find.text('80 (40%)'), findsOneWidget);
      expect(find.textContaining('80% retenues'), findsOneWidget);
    });
  });

  group('v1.9.0 SettingsSectionCard dépliable', () {
    testWidgets('se déploie au clic pour révéler le contenu', (tester) async {
      bool expanded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return SettingsSectionCard(
                  emoji: '🧠',
                  title: 'Algorithme FSRS',
                  subtitle: 'Rétention 90%',
                  backgroundColor: const Color(0xFF262033),
                  borderColor: const Color(0xFF6E579C),
                  accentColor: Colors.purpleAccent,
                  isExpanded: expanded,
                  isLast: true,
                  onToggle: () => setState(() => expanded = !expanded),
                  child: const Text('Contenu FSRS interne'),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('Contenu FSRS interne'), findsNothing);
      await tester.tap(find.text('Algorithme FSRS'));
      await tester.pumpAndSettle();
      expect(find.text('Contenu FSRS interne'), findsOneWidget);
    });
  });
}
