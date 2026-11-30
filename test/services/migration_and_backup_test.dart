import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/daily_stats.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('kawaii_migration_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Flashcard fail history helpers', () {
    test('recordFail ajoute des timestamps et recentFailCount filtre sur 7 jours', () {
      final card = Flashcard()
        ..front = 'Q'
        ..back = 'A';
      final now = DateTime.utc(2026, 11, 30, 12, 0);

      // Échec il y a 10 jours (hors fenêtre 7 jours)
      card.recordFail(now: now.subtract(const Duration(days: 10)));
      // Deux échecs dans les 7 derniers jours
      card.recordFail(now: now.subtract(const Duration(days: 3)));
      card.recordFail(now: now.subtract(const Duration(hours: 2)));
      // Très vieux (> 30 jours) purgé automatiquement
      card.failTimestamps.insert(
        0,
        now.subtract(const Duration(days: 45)).millisecondsSinceEpoch,
      );
      card.recordFail(now: now);

      expect(card.recentFailCount(now: now, windowDays: 7), 3);
      expect(
        card.failTimestamps.any(
          (ts) => ts < now.subtract(const Duration(days: 31)).millisecondsSinceEpoch,
        ),
        isFalse,
      );
      expect(card.lastFailTimestamp, now.millisecondsSinceEpoch);
    });
  });

  group('Migrations Zéro-Perte & Backup Universel v3', () {
    test('Rétrocompatibilité v2 (format v1.1.7) -> importe 100% sans perte', () async {
      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);

      final v2Json = jsonEncode({
        'app': 'Kawaii Flashcards',
        'version': 2,
        'exportedAt': '2026-11-17T20:00:00.000',
        'settings': {
          'desiredRetention': 0.92,
          'qcmGoodAnswerDuration': 1.5,
        },
        'streak': {
          'currentStreak': 7,
          'bestStreak': 14,
          'lastReviewDate': DateTime.now().toIso8601String(),
        },
        'decks': [
          {
            'name': 'Réseaux',
            'mode': 'longTermDays',
            'isActive': true,
            'createdAt': '2026-10-01T09:00:00.000',
            'cards': [
              {
                'front': 'Port HTTPS',
                'back': '443',
                'reps': 6,
                'interval': 12.5,
                'ease': 2.65,
                'dueDate': '2026-12-05T09:00:00.000',
                'lastReviewed': '2026-11-23T09:00:00.000',
              },
            ],
          },
        ],
      });

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      final statsProvider = StatsProvider(customDirectoryPath: tempDir.path);

      final result = await storage.importFullBackupJson(
        v2Json,
        onSettingsImport: (s) => settings.importJson(s),
        onStatsImport: (st) => statsProvider.importJson(st),
      );

      expect(result['decksAdded'], 1);
      expect(result['cardsAdded'], 1);

      final decks = await storage.getAllDecks();
      expect(decks.length, 1);
      expect(decks.first.name, 'Réseaux');
      expect(decks.first.mode, FsrsMode.longTermDays);
      expect(decks.first.createdAt, DateTime.parse('2026-10-01T09:00:00.000'));

      final cards = await storage.getCardsForDeck(decks.first.id);
      expect(cards.length, 1);
      expect(cards.first.reps, 6);
      expect(cards.first.interval, 12.5);
      expect(cards.first.ease, 2.65);
      expect(cards.first.failTimestamps, isEmpty);

      expect(settings.desiredRetention, 0.92);
      expect(settings.qcmGoodAnswerDuration, 1.5);
      // Nouveaux réglages initialisés aux valeurs par défaut sûres
      expect(settings.dailyNewCardsLimit, 20);
      expect(settings.dailyReviewCardsLimit, 50);
    });

    test('Round-trip v3 complet préserve failTimestamps, dailyStats et limites', () async {
      final sourceStorage = StorageService();
      sourceStorage.configureDirectoryForTest(tempDir.path);

      final deck = await sourceStorage.createDeck('Linux', mode: FsrsMode.intensiveMinutes);
      final now = DateTime.now();
      final card = Flashcard()
        ..front = 'Lister fichiers cachés'
        ..back = 'ls -la'
        ..reps = 4
        ..interval = 30.0
        ..ease = 2.4
        ..dueDate = now
        ..lastReviewed = now;
      card.recordFail(now: now.subtract(const Duration(days: 1)));
      card.recordFail(now: now.subtract(const Duration(hours: 3)));
      await sourceStorage.addCardsToDeck([card], deck);
      await sourceStorage.saveCard(card);

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.setDailyNewCardsLimit(35);
      await settings.setDailyReviewCardsLimit(80);
      await settings.setCardDirectionMode(CardDirectionMode.reversed);
      await settings.updateBestTimeAttackScore(42);

      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: now);
      await stats.recordBossVictory(nowOverride: now);
      await stats.recordTimeAttackScore(42, nowOverride: now);

      final jsonV3 = await sourceStorage.exportFullBackupJson(
        extraSettings: settings.toJson(),
        dailyStatsData: stats.toJson(),
      );
      final decoded = jsonDecode(jsonV3) as Map<String, dynamic>;
      expect(decoded['version'], 3);

      // Import dans un tout nouveau StorageService + Providers vierges
      final targetDir = Directory.systemTemp.createTempSync('kawaii_migration_target_');
      addTearDown(() => targetDir.deleteSync(recursive: true));

      final targetStorage = StorageService();
      targetStorage.configureDirectoryForTest(targetDir.path);
      final targetSettings = SettingsProvider(customDirectoryPath: targetDir.path);
      final targetStats = StatsProvider(customDirectoryPath: targetDir.path);

      await targetStorage.importFullBackupJson(
        jsonV3,
        onSettingsImport: (s) => targetSettings.importJson(s),
        onStatsImport: (st) => targetStats.importJson(st),
      );

      final restoredDecks = await targetStorage.getAllDecks();
      expect(restoredDecks.length, 1);
      final restoredCards = await targetStorage.getCardsForDeck(restoredDecks.first.id);
      expect(restoredCards.length, 1);
      expect(restoredCards.first.failTimestamps.length, 2);

      expect(targetSettings.dailyNewCardsLimit, 35);
      expect(targetSettings.dailyReviewCardsLimit, 80);
      expect(targetSettings.cardDirectionMode, CardDirectionMode.reversed);
      expect(targetSettings.bestTimeAttackScore, 42);

      expect(targetStats.todayReviewedCount, 1);
      expect(targetStats.todayNewCardsCount, 1);
      expect(targetStats.todayBossCompleted, true);
      expect(targetStats.allTimeBestTimeAttackScore, 42);
    });

    test('Anti-Wipe Shield empêche une base vide d\'écraser vault_backup.json', () async {
      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);

      final deck = await storage.createDeck('Important');
      await storage.addCardsToDeck([
        Flashcard()..front = 'Q1'..back = 'A1'..dueDate = DateTime.now(),
      ], deck);
      await storage.flushMirrorBackup();

      final mirrorFile = File('${tempDir.path}/vault_backup.json');
      expect(mirrorFile.existsSync(), isTrue);
      final beforeContent = mirrorFile.readAsStringSync();
      expect(beforeContent, contains('Important'));

      // Nouveau StorageService vide pointant sur le même dossier
      final emptyStorage = StorageService();
      emptyStorage.configureDirectoryForTest(tempDir.path);
      final wrote = await emptyStorage.writeMirrorBackupNow(allowEmptyOverwrite: false);

      expect(wrote, isFalse);
      expect(mirrorFile.readAsStringSync(), beforeContent);

      // En revanche, un écrasement explicite (suppression du dernier paquet) est autorisé
      final forced = await emptyStorage.writeMirrorBackupNow(allowEmptyOverwrite: true);
      expect(forced, isTrue);
      final afterDecoded = jsonDecode(mirrorFile.readAsStringSync()) as Map<String, dynamic>;
      expect((afterDecoded['decks'] as List), isEmpty);
    });

    test('Écritures concurrentes sérialisées + rotation .prev.json sans corruption', () async {
      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);

      final deck = await storage.createDeck('Concurrence');
      await storage.flushMirrorBackup();

      // Lancer 20 mutations rapides en parallèle sans attendre entre elles
      final futures = <Future<void>>[];
      for (int i = 0; i < 20; i++) {
        final card = Flashcard()
          ..id = i + 10
          ..front = 'Question $i'
          ..back = 'Réponse $i'
          ..dueDate = DateTime.now();
        card.deck.value = deck;
        futures.add(storage.saveCard(card));
      }
      await Future.wait(futures);
      await storage.flushMirrorBackup();

      final mirrorFile = File('${tempDir.path}/vault_backup.json');
      final prevFile = File('${tempDir.path}/vault_backup.prev.json');

      expect(mirrorFile.existsSync(), isTrue);
      expect(prevFile.existsSync(), isTrue);

      final parsed = jsonDecode(mirrorFile.readAsStringSync()) as Map<String, dynamic>;
      final cards = ((parsed['decks'] as List).first as Map)['cards'] as List;
      expect(cards.length, 20);
      // .prev.json doit aussi être un JSON valide
      expect(() => jsonDecode(prevFile.readAsStringSync()), returnsNormally);
    });

    test('Récupération multi-sources choisit .prev.json si vault_backup.json est corrompu', () async {
      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);

      // Écrire un backup valide dans .prev.json et un JSON tronqué dans vault_backup.json
      final validBackup = jsonEncode({
        'app': 'Kawaii Flashcards',
        'version': 3,
        'exportedAt': '2026-11-30T10:00:00.000',
        'decks': [
          {
            'name': 'Sauvetage',
            'mode': 'intensiveMinutes',
            'isActive': true,
            'createdAt': '2026-11-01T10:00:00.000',
            'cards': [
              {'front': 'A', 'back': 'B', 'reps': 3, 'interval': 10.0, 'ease': 2.5},
            ],
          },
        ],
      });

      File('${tempDir.path}/vault_backup.prev.json').writeAsStringSync(validBackup);
      File('${tempDir.path}/vault_backup.json').writeAsStringSync('{"app": "Kawaii", "decks": [CORRUPT');

      await storage.restoreBestMirrorForTest(tempDir.path);

      expect(storage.didAutoRestoreFromMirror, isTrue);
      final decks = await storage.getAllDecks();
      expect(decks.length, 1);
      expect(decks.first.name, 'Sauvetage');
      expect((await storage.getCardsForDeck(decks.first.id)).length, 1);
    });

    test('Snapshot pré-migration crée default.isar.pre_v3.bak avant montée de version', () async {
      final dummyIsar = File('${tempDir.path}/default.isar')..writeAsStringSync('LEGACY_ISAR_BYTES');
      expect(dummyIsar.existsSync(), isTrue);

      final storage = StorageService();
      await storage.runPreMigrationSnapshotIfNeededForTest(tempDir.path);

      final snapshot = File('${tempDir.path}/default.isar.pre_v3.bak');
      final schemaFile = File('${tempDir.path}/schema_version.json');

      expect(snapshot.existsSync(), isTrue);
      expect(snapshot.readAsStringSync(), 'LEGACY_ISAR_BYTES');
      expect(schemaFile.existsSync(), isTrue);
      final schema = jsonDecode(schemaFile.readAsStringSync()) as Map<String, dynamic>;
      expect(schema['version'], StorageService.currentSchemaVersion);
    });

    test('Fusion intelligente dailyStats conserve le max par jour et merge failTimestamps', () async {
      final storage = StorageService();
      storage.configureDirectoryForTest(tempDir.path);

      final deck = await storage.createDeck('Merge');
      final card = Flashcard()
        ..front = 'F'
        ..back = 'B'
        ..reps = 2
        ..dueDate = DateTime.now();
      card.recordFail(now: DateTime.utc(2026, 11, 28, 10));
      await storage.addCardsToDeck([card], deck);
      await storage.saveCard(card);

      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final day = DateTime(2026, 11, 28);
      await stats.recordReview(rating: 3, wasNewCard: true, nowOverride: day);

      final incomingJson = jsonEncode({
        'version': 3,
        'dailyStats': {
          '2026-11-28': DailyStatsEntry(
            dateKey: '2026-11-28',
            reviewedCount: 12,
            newCardsCount: 4,
            goodCount: 10,
            bossCompleted: true,
          ).toJson(),
        },
        'decks': [
          {
            'name': 'Merge',
            'mode': 'intensiveMinutes',
            'cards': [
              {
                'front': 'F',
                'back': 'B',
                'reps': 2,
                'failTimestamps': [
                  DateTime.utc(2026, 11, 29, 15).millisecondsSinceEpoch,
                ],
              },
            ],
          },
        ],
      });

      await storage.importFullBackupJson(
        incomingJson,
        onStatsImport: (st) => stats.importJson(st),
      );

      final cards = await storage.getCardsForDeck(deck.id);
      expect(cards.first.failTimestamps.length, 2);
      expect(stats.getStatsForDate(day).reviewedCount, 12);
      expect(stats.getStatsForDate(day).bossCompleted, isTrue);
    });
  });
}
