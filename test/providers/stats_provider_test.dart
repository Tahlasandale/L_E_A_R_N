import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/daily_stats.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StatsProvider - Statistiques Quotidiennes & Heatmap GitHub', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('kawaii_stats_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('recordReview met à jour révisions, nouvelles cartes, notes et précision', () async {
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final day = DateTime(2026, 11, 30, 14, 0);

      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: day);
      await stats.recordReview(rating: 1, wasNewCard: false, nowOverride: day);
      await stats.recordReview(rating: 4, wasNewCard: true, nowOverride: day);
      await stats.recordReview(rating: 2, wasNewCard: false, nowOverride: day);

      final entry = stats.getStatsForDate(day);
      expect(entry.reviewedCount, 4);
      expect(entry.newCardsCount, 2);
      expect(entry.againCount, 1);
      expect(entry.hardCount, 1);
      expect(entry.goodCount, 1);
      expect(entry.easyCount, 1);
      expect(entry.accuracy, closeTo(0.75, 0.001));
    });

    test('recordBossVictory et recordTimeAttackScore persistent sur disque', () async {
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final day = DateTime(2026, 11, 30, 18, 0);

      await stats.recordBossVictory(nowOverride: day);
      final isRecord1 = await stats.recordTimeAttackScore(12, nowOverride: day);
      final isRecord2 = await stats.recordTimeAttackScore(9, nowOverride: day);

      expect(isRecord1, isTrue);
      expect(isRecord2, isFalse);
      expect(stats.getStatsForDate(day).bossCompleted, isTrue);
      expect(stats.allTimeBestTimeAttackScore, 12);
      expect(stats.totalBossDefeated, 1);

      // Recharger depuis le disque dans une nouvelle instance
      final reloaded = StatsProvider(customDirectoryPath: tempDir.path);
      await reloaded.init();
      expect(reloaded.getStatsForDate(day).bossCompleted, isTrue);
      expect(reloaded.allTimeBestTimeAttackScore, 12);
      expect(reloaded.totalBossDefeated, 1);
    });

    test('getHeatmapEntries génère une grille continue de N semaines avec niveaux d\'intensité 0..4', () async {
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final refDay = DateTime(2026, 11, 30); // Lundi

      // 2 révisions -> niveau 1
      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: refDay);
      await stats.recordReview(rating: 3, wasNewCard: false, nowOverride: refDay);

      // 40 révisions la veille -> niveau 4
      final yesterday = refDay.subtract(const Duration(days: 1));
      for (int i = 0; i < 40; i++) {
        await stats.recordReview(rating: 3, wasNewCard: false, nowOverride: yesterday);
      }

      final grid = stats.getHeatmapEntries(weeks: 12, nowOverride: refDay);
      expect(grid.length, 12 * 7);

      final todayEntry = grid.firstWhere(
        (e) => e.dateKey == DailyStatsEntry.formatDateKey(refDay),
      );
      final yesterdayEntry = grid.firstWhere(
        (e) => e.dateKey == DailyStatsEntry.formatDateKey(yesterday),
      );
      expect(todayEntry.intensityLevel, 1);
      expect(yesterdayEntry.intensityLevel, 4);
    });

    test('importJson fusionne de manière non destructive', () async {
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final day = DateTime(2026, 11, 29);
      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: day);

      await stats.importJson({
        'entries': {
          '2026-11-29': {
            'dateKey': '2026-11-29',
            'reviewedCount': 10,
            'newCardsCount': 3,
            'goodCount': 8,
            'againCount': 2,
            'bossCompleted': true,
            'bestTimeAttackScore': 15,
          },
          '2026-11-25': {
            'dateKey': '2026-11-25',
            'reviewedCount': 5,
            'goodCount': 5,
          },
        },
      });

      expect(stats.getStatsForDate(day).reviewedCount, 10);
      expect(stats.getStatsForDate(day).bossCompleted, isTrue);
      expect(stats.getStatsForDate(DateTime(2026, 11, 25)).reviewedCount, 5);
    });
  });
}
