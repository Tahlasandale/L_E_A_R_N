import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/review_log.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/services/fsrs_optimizer_service.dart';
import 'package:learn_flashcards/services/fsrs_service.dart';

void main() {
  group('SettingsProvider - Planification Auto-Optimisation du Dimanche', () {
    test('sundayKeyForDate calcule correctement le dimanche le plus récent', () {
      // 2026-12-01 est un Mardi -> dimanche précédent : 2026-11-29
      expect(SettingsProvider.sundayKeyForDate(DateTime(2026, 12, 1)), '2026-11-29');
      // 2026-12-06 est un Dimanche -> lui-même : 2026-12-06
      expect(SettingsProvider.sundayKeyForDate(DateTime(2026, 12, 6)), '2026-12-06');
      // 2026-12-07 est un Lundi -> dimanche précédent : 2026-12-06
      expect(SettingsProvider.sundayKeyForDate(DateTime(2026, 12, 7)), '2026-12-06');
    });

    test('Respecte switch OFF et seuils minimum même le dimanche', () {
      final settings = SettingsProvider();
      final sunday = DateTime(2026, 12, 6, 11, 0);

      // En dessous des seuils -> false
      expect(
        settings.shouldRunSundayAutoOptimization(
          now: sunday,
          totalReviews: 30,
          multiDayTransitions: 10,
          firstReviewLogDate: DateTime(2026, 12, 1),
        ),
        isFalse,
      );

      // Au-dessus des seuils le dimanche -> true
      expect(
        settings.shouldRunSundayAutoOptimization(
          now: sunday,
          totalReviews: 60,
          multiDayTransitions: 25,
          firstReviewLogDate: DateTime(2026, 12, 1),
        ),
        isTrue,
      );

      // Si autoOptimizeFsrs désactivé -> false
      settings.setAutoOptimizeFsrs(false);
      expect(
        settings.shouldRunSundayAutoOptimization(
          now: sunday,
          totalReviews: 60,
          multiDayTransitions: 25,
          firstReviewLogDate: DateTime(2026, 12, 1),
        ),
        isFalse,
      );
    });

    test('Attend le premier dimanche, ne tourne qu\'une fois par semaine et rattrape les dimanches manqués', () async {
      final dir = Directory.systemTemp.createTempSync('kawaii_sunday_sched_');
      try {
        final settings = SettingsProvider(customDirectoryPath: dir.path);
        final firstLog = DateTime(2026, 12, 1, 9, 0); // Mardi

        // 1. Vendredi de la même semaine (avant le 1er dimanche 2026-12-06) -> attend dimanche
        expect(
          settings.shouldRunSundayAutoOptimization(
            now: DateTime(2026, 12, 4, 18, 0),
            totalReviews: 80,
            multiDayTransitions: 30,
            firstReviewLogDate: firstLog,
          ),
          isFalse,
        );

        // 2. Dimanche 2026-12-06 -> déclenche !
        final sunday1 = DateTime(2026, 12, 6, 10, 0);
        expect(
          settings.shouldRunSundayAutoOptimization(
            now: sunday1,
            totalReviews: 80,
            multiDayTransitions: 30,
            firstReviewLogDate: firstLog,
          ),
          isTrue,
        );

        await settings.applyOptimizationReport(
          FsrsOptimizationReport(
            ranAt: sunday1,
            totalReviewsAnalyzed: 80,
            multiDayTransitions: 30,
            logLossBefore: 0.55,
            logLossAfter: 0.48,
            rmseBefore: 0.14,
            rmseAfter: 0.08,
            improved: true,
            weights: FsrsService.defaultWeights,
          ),
          sundayKey: SettingsProvider.sundayKeyForDate(sunday1),
        );

        // 3. Plus tard le même dimanche ou lundi -> déjà fait pour cette semaine !
        expect(
          settings.shouldRunSundayAutoOptimization(
            now: DateTime(2026, 12, 6, 21, 0),
            totalReviews: 85,
            multiDayTransitions: 35,
            firstReviewLogDate: firstLog,
          ),
          isFalse,
        );
        expect(
          settings.shouldRunSundayAutoOptimization(
            now: DateTime(2026, 12, 7, 9, 0),
            totalReviews: 85,
            multiDayTransitions: 35,
            firstReviewLogDate: firstLog,
          ),
          isFalse,
        );

        // 4. L'utilisateur n'ouvre pas le dimanche 2026-12-13, mais réouvre le mardi 2026-12-15 -> rattrapage !
        expect(
          settings.shouldRunSundayAutoOptimization(
            now: DateTime(2026, 12, 15, 8, 30),
            totalReviews: 120,
            multiDayTransitions: 50,
            firstReviewLogDate: firstLog,
          ),
          isTrue,
        );

        // 5. Premier dimanche manqué sans aucun run préalable -> rattrapage le lundi 2026-12-07 !
        final freshSettings = SettingsProvider();
        expect(
          freshSettings.shouldRunSundayAutoOptimization(
            now: DateTime(2026, 12, 7, 14, 0),
            totalReviews: FsrsOptimizerService.minTotalReviews,
            multiDayTransitions: FsrsOptimizerService.minMultiDayTransitions,
            firstReviewLogDate: DateTime(2026, 12, 1, 9, 0),
          ),
          isTrue,
        );
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
