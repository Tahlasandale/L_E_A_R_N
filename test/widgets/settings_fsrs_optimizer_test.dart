import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/review_log.dart';
import 'package:learn_flashcards/providers/deck_provider.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/providers/streak_provider.dart';
import 'package:learn_flashcards/screens/settings_screen.dart';
import 'package:learn_flashcards/services/fsrs_service.dart';
import 'package:learn_flashcards/services/storage_service.dart';
import 'package:provider/provider.dart';

Widget _buildSettingsTestApp({
  required StorageService storage,
  required SettingsProvider settings,
}) {
  return MultiProvider(
    providers: [
      Provider<StorageService>.value(value: storage),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ChangeNotifierProvider<DeckProvider>(create: (_) => DeckProvider(storage)),
      ChangeNotifierProvider<StatsProvider>(create: (_) => StatsProvider()),
      ChangeNotifierProvider<StreakProvider>(create: (_) => StreakProvider()),
    ],
    child: const MaterialApp(
      home: SettingsScreen(),
    ),
  );
}

Future<void> _seedSyntheticLogs(StorageService storage) async {
  final rng = Random(123);
  final fastW = List<double>.from(FsrsService.defaultWeights);
  fastW[0] = 0.15;
  fastW[1] = 0.45;
  fastW[2] = 0.90;
  fastW[3] = 3.0;

  final base = DateTime.utc(2026, 9, 1, 10, 0);
  for (int c = 0; c < 40; c++) {
    var t = base.add(Duration(hours: c));
    double s = 0.0;
    double d = 5.0;
    for (int step = 0; step < 3; step++) {
      final elapsed = step == 0 ? 0.0 : (2 + rng.nextInt(5) * step).toDouble();
      if (step > 0) t = t.add(Duration(days: elapsed.round()));
      int rating;
      if (step == 0) {
        rating = 3;
        s = FsrsService.initialStability(rating, weights: fastW);
        d = FsrsService.initialDifficulty(rating, weights: fastW);
      } else {
        final r = FsrsService.retrievability(elapsedDays: elapsed, stability: s);
        rating = rng.nextDouble() < r ? 3 : 1;
        d = FsrsService.nextDifficulty(d, rating, weights: fastW);
        s = rating == 1
            ? FsrsService.nextForgetStability(difficulty: d, stability: s, retrievabilityValue: r, weights: fastW)
            : FsrsService.nextRecallStability(difficulty: d, stability: s, retrievabilityValue: r, grade: rating, weights: fastW);
      }
      await storage.appendReviewLog(ReviewLogEntry(
        cardKey: 'eco::card_$c',
        timestampMs: t.millisecondsSinceEpoch,
        rating: rating,
        elapsedDays: elapsed,
        prevReps: step,
      ));
    }
  }
}

void main() {
  group('SettingsScreen - Carte Auto-Optimisation FSRS (Anki)', () {
    testWidgets('Affiche compteur, switch dimanche et SnackBar sous seuil', (WidgetTester tester) async {
      final storage = StorageService();
      final settings = SettingsProvider(enablePersistence: false);

      await tester.pumpWidget(_buildSettingsTestApp(storage: storage, settings: settings));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algorithme FSRS'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Auto-Optimisation FSRS (Anki)'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Auto-Optimisation FSRS (Anki)'), findsOneWidget);
      expect(find.text('Par défaut'), findsOneWidget);
      expect(find.textContaining('0 / 50 révisions'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(Switch),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(settings.autoOptimizeFsrs, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(settings.autoOptimizeFsrs, isFalse);

      await tester.scrollUntilVisible(
        find.text('Optimiser maintenant ⚡'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Optimiser maintenant ⚡'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Optimiser maintenant ⚡'));
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.textContaining('Pas encore assez de données'), findsOneWidget);
    });

    testWidgets('Optimise avec données suffisantes, affiche rapport, modale 17 poids et réinitialisation', (WidgetTester tester) async {
      final storage = StorageService();
      await _seedSyntheticLogs(storage);
      final settings = SettingsProvider(enablePersistence: false);

      await tester.pumpWidget(_buildSettingsTestApp(storage: storage, settings: settings));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algorithme FSRS'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Optimiser maintenant ⚡'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Optimiser maintenant ⚡'));
      await tester.pumpAndSettle();
      expect(find.text('Prêt ✅'), findsOneWidget);

      await tester.tap(find.text('Optimiser maintenant ⚡'));
      await tester.pump();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (settings.lastOptimizationReport == null && DateTime.now().isBefore(deadline)) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        await Future.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(settings.lastOptimizationReport, isNotNull);
      expect(settings.hasCustomFsrsWeights, isTrue);
      expect(find.text('Personnalisé ✨'), findsOneWidget);
      expect(find.textContaining('Log-Loss :'), findsOneWidget);

      // Ouvrir modale des 17 poids
      await tester.scrollUntilVisible(
        find.text('Voir les 17 poids'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Voir les 17 poids'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Voir les 17 poids'));
      await tester.pumpAndSettle();
      expect(find.text('Paramètres FSRS-4.5 (17 poids)'), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();

      // Réinitialiser
      await tester.ensureVisible(find.text('Réinitialiser'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Réinitialiser'));
      await tester.pumpAndSettle();
      expect(find.text('Réinitialiser les poids FSRS ?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Réinitialiser'));
      await tester.pumpAndSettle();

      expect(settings.hasCustomFsrsWeights, isFalse);
      expect(settings.lastOptimizationReport, isNull);
    });
  });
}
