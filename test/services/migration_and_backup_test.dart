import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/daily_stats.dart';
import 'package:learn_flashcards/models/deck.dart';
import 'package:learn_flashcards/models/flashcard.dart';
import 'package:learn_flashcards/models/review_item.dart';
import 'package:learn_flashcards/models/review_log.dart';
import 'package:learn_flashcards/models/swipe_mapping.dart';
import 'package:learn_flashcards/providers/settings_provider.dart';
import 'package:learn_flashcards/providers/stats_provider.dart';
import 'package:learn_flashcards/services/fsrs_service.dart';
import 'package:learn_flashcards/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  final List<StorageService> activeStorages = [];

  StorageService makeStorage() {
    final s = StorageService();
    activeStorages.add(s);
    return s;
  }

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('kawaii_migration_test_');
  });

  tearDown(() async {
    for (final s in activeStorages) {
      await s.flushMirrorBackup();
    }
    activeStorages.clear();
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
      final storage = makeStorage();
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
      final sourceStorage = makeStorage();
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
      expect(decoded['version'], 5);

      // Import dans un tout nouveau StorageService + Providers vierges
      final targetDir = Directory.systemTemp.createTempSync('kawaii_migration_target_');
      final targetStorage = makeStorage();
      addTearDown(() async {
        await targetStorage.flushMirrorBackup();
        await sourceStorage.flushMirrorBackup();
        if (targetDir.existsSync()) {
          targetDir.deleteSync(recursive: true);
        }
      });

      targetStorage.configureDirectoryForTest(targetDir.path);
      final targetSettings = SettingsProvider(customDirectoryPath: targetDir.path);
      final targetStats = StatsProvider(customDirectoryPath: targetDir.path);

      await targetStorage.importFullBackupJson(
        jsonV3,
        onSettingsImport: (s) => targetSettings.importJson(s),
        onStatsImport: (st) => targetStats.importJson(st),
      );
      await targetStorage.flushMirrorBackup();
      await sourceStorage.flushMirrorBackup();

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
      final storage = makeStorage();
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
      final emptyStorage = makeStorage();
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
      final storage = makeStorage();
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
      final storage = makeStorage();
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

    test('Snapshot pré-migration crée default.isar.pre_v5.bak avant montée de version', () async {
      final dummyIsar = File('${tempDir.path}/default.isar')..writeAsStringSync('LEGACY_ISAR_BYTES');
      expect(dummyIsar.existsSync(), isTrue);

      final storage = makeStorage();
      await storage.runPreMigrationSnapshotIfNeededForTest(tempDir.path);

      final snapshot = File('${tempDir.path}/default.isar.pre_v5.bak');
      final schemaFile = File('${tempDir.path}/schema_version.json');

      expect(snapshot.existsSync(), isTrue);
      expect(snapshot.readAsStringSync(), 'LEGACY_ISAR_BYTES');
      expect(schemaFile.existsSync(), isTrue);
      final schema = jsonDecode(schemaFile.readAsStringSync()) as Map<String, dynamic>;
      expect(schema['version'], StorageService.currentSchemaVersion);
    });

    test('Fusion intelligente dailyStats conserve le max par jour et merge failTimestamps', () async {
      final storage = makeStorage();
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

    test('Upgrade bout-en-bout v1.2.0 -> v1.3.0 : zéro perte de données ni de paramètres', () async {
      // 1. Paramètres utilisateur v1.2.0 personnalisés sur disque (sans champs v1.3.0)
      final legacySettingsJson = {
        'desiredRetention': 0.87,
        'qcmGoodAnswerDuration': 1.5,
        'dailyNewCardsLimit': 15,
        'dailyReviewCardsLimit': 65,
        'bestTimeAttackScore': 420,
        'cardDirectionMode': 'reversed',
        'updatedAt': '2026-11-30T18:00:00.000',
      };
      File('${tempDir.path}/app_settings.json').writeAsStringSync(jsonEncode(legacySettingsJson));

      // 2. Sidecar card_stats.json au format v1.2.0 (List<int> brute par clé deck::front)
      final legacyFailTs = DateTime.utc(2026, 11, 29, 10, 0).millisecondsSinceEpoch;
      File('${tempDir.path}/card_stats.json').writeAsStringSync(jsonEncode({
        'linux minutes legacy::ssh': [legacyFailTs],
      }));

      // 3. Schéma v3 existant + backup v3 contenant un deck Colles (minutes) et un deck Long Terme (jours)
      File('${tempDir.path}/schema_version.json').writeAsStringSync(jsonEncode({'version': 3}));
      File('${tempDir.path}/vault_backup.json').writeAsStringSync(jsonEncode({
        'app': 'Kawaii Flashcards',
        'version': 3,
        'exportedAt': '2026-11-30T19:00:00.000',
        'decks': [
          {
            'name': 'Linux Minutes Legacy',
            'mode': 'intensiveMinutes',
            'isActive': true,
            'createdAt': '2026-10-01T10:00:00.000',
            'cards': [
              {
                'front': 'ssh',
                'back': 'Secure Shell',
                'reps': 4,
                'interval': 2880.0, // 48h en minutes
                'ease': 2.5,
                'dueDate': '2026-12-03T12:00:00.000',
                'lastReviewed': '2026-12-01T12:00:00.000',
                'failTimestamps': [legacyFailTs],
              },
            ],
          },
          {
            'name': 'Vocabulaire Jours',
            'mode': 'longTermDays',
            'isActive': false,
            'createdAt': '2026-10-05T10:00:00.000',
            'cards': [
              {
                'front': 'ubiquitous',
                'back': 'omniprésent',
                'reps': 6,
                'interval': 21.0,
                'ease': 2.7,
                'dueDate': '2026-12-20T00:00:00.000',
                'lastReviewed': '2026-11-29T00:00:00.000',
              },
            ],
          },
        ],
      }));

      // Rechargement SettingsProvider (simule démarrage v1.3.0)
      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.init();

      expect(settings.desiredRetention, closeTo(0.87, 0.0001));
      expect(settings.qcmGoodAnswerDuration, closeTo(1.5, 0.001));
      expect(settings.dailyNewCardsLimit, 15);
      expect(settings.dailyReviewCardsLimit, 65);
      expect(settings.bestTimeAttackScore, 420);
      expect(settings.cardDirectionMode, CardDirectionMode.reversed);
      expect(settings.maxIntervalDays, 365);
      expect(settings.swipeMapping, SwipeMapping.defaults);

      // Rechargement StorageService + migration v3 -> v4
      final storage = makeStorage();
      storage.configureDirectoryForTest(tempDir.path);
      await storage.loadCardStatsForTest(tempDir.path);
      await storage.runPreMigrationSnapshotIfNeededForTest(tempDir.path);
      await storage.restoreBestMirrorForTest(tempDir.path);
      await storage.migrateLegacyMinutesDecksForTest();

      final decks = await storage.getAllDecks();
      expect(decks.length, 2);

      final linuxDeck = decks.firstWhere((d) => d.name == 'Linux Minutes Legacy');
      final vocabDeck = decks.firstWhere((d) => d.name == 'Vocabulaire Jours');

      // Tous les paquets sont désormais en mode jours
      expect(linuxDeck.mode, FsrsMode.longTermDays);
      expect(vocabDeck.mode, FsrsMode.longTermDays);
      expect(vocabDeck.isActive, isFalse); // Préservé !

      final linuxCards = await storage.getCardsForDeck(linuxDeck.id);
      expect(linuxCards.length, 1);
      expect(linuxCards.first.interval, 2.0); // 2880 minutes -> 2 jours
      expect(linuxCards.first.stability, closeTo(2.0, 0.1));
      expect(linuxCards.first.failTimestamps, contains(legacyFailTs));

      final vocabCards = await storage.getCardsForDeck(vocabDeck.id);
      expect(vocabCards.length, 1);
      expect(vocabCards.first.interval, 21.0); // Intervalle existant préservé !
      expect(vocabCards.first.dueDate, DateTime(2026, 12, 20)); // Date préservée !
      expect(vocabCards.first.stability, closeTo(21.0, 0.1));
      expect(vocabCards.first.difficulty, inInclusiveRange(1.0, 10.0));
    });

    test('Backup Universel JSON v4 préserve stability, difficulty, lapses, maxIntervalDays et swipeMapping', () async {
      final storage = makeStorage();
      storage.configureDirectoryForTest(tempDir.path);

      final deck = await storage.createDeck('FSRS v4');
      final card = Flashcard()
        ..front = 'Entropie'
        ..back = 'Mesure du désordre'
        ..reps = 4
        ..interval = 12.0
        ..stability = 12.4
        ..difficulty = 4.2
        ..lapses = 1
        ..dueDate = DateTime(2026, 12, 14)
        ..lastReviewed = DateTime(2026, 12, 2);
      card.deck.value = deck;
      await storage.addCardsToDeck([card], deck);

      final customMapping = SwipeMapping.defaults.assign(SwipeDirection.left, 1);
      final exported = await storage.exportFullBackupJson(
        extraSettings: {
          'desiredRetention': 0.90,
          'maxIntervalDays': 180,
          'swipeMapping': customMapping.toJson(),
        },
      );
      final parsed = jsonDecode(exported) as Map<String, dynamic>;
      expect(parsed['version'], 5);

      final storage2 = makeStorage();
      final tempDir2 = Directory.systemTemp.createTempSync('kawaii_v4_restore_');
      try {
        storage2.configureDirectoryForTest(tempDir2.path);
        Map<String, dynamic>? importedSettings;
        await storage2.importFullBackupJson(
          exported,
          onSettingsImport: (s) async => importedSettings = s,
        );

        expect(importedSettings?['maxIntervalDays'], 180);
        expect(SwipeMapping.fromJson(importedSettings?['swipeMapping']), customMapping);

        final restoredDecks = await storage2.getAllDecks();
        expect(restoredDecks.length, 1);
        final restoredCards = await storage2.getCardsForDeck(restoredDecks.first.id);
        expect(restoredCards.first.stability, closeTo(12.4, 0.001));
        expect(restoredCards.first.difficulty, closeTo(4.2, 0.001));
        expect(restoredCards.first.lapses, 1);
      } finally {
        await storage2.flushMirrorBackup();
        await storage.flushMirrorBackup();
        tempDir2.deleteSync(recursive: true);
      }
    });

    test('Upgrade bout-en-bout v1.3.0 -> v1.4.0 : zéro perte de données ni de paramètres', () async {
      final customSwipe = SwipeMapping.defaults.assign(SwipeDirection.left, 1);
      // 1. Paramètres v1.3.0 existants sur disque (sans clés v1.4.0)
      File('${tempDir.path}/app_settings.json').writeAsStringSync(jsonEncode({
        'desiredRetention': 0.88,
        'qcmGoodAnswerDuration': 2.0,
        'dailyNewCardsLimit': 30,
        'dailyReviewCardsLimit': 80,
        'bestTimeAttackScore': 510,
        'cardDirectionMode': 'random',
        'maxIntervalDays': 240,
        'swipeMapping': customSwipe.toJson(),
      }));

      // 2. Sidecar card_stats.json v1.3.0 (avec s/d/l) et backup v4 sans review_logs.json
      File('${tempDir.path}/card_stats.json').writeAsStringSync(jsonEncode({
        'economie::van': {'s': 15.2, 'd': 3.9, 'l': 1},
      }));
      File('${tempDir.path}/schema_version.json').writeAsStringSync(jsonEncode({'version': 4}));
      File('${tempDir.path}/vault_backup.json').writeAsStringSync(jsonEncode({
        'app': 'Kawaii Flashcards',
        'version': 4,
        'exportedAt': '2026-12-01T10:00:00.000',
        'decks': [
          {
            'name': 'Economie',
            'mode': 'longTermDays',
            'isActive': true,
            'createdAt': '2026-11-01T10:00:00.000',
            'cards': [
              {
                'front': 'VAN',
                'back': 'Valeur Actuelle Nette',
                'reps': 4,
                'interval': 15.0,
                'ease': 2.5,
                'stability': 15.2,
                'difficulty': 3.9,
                'lapses': 1,
                'dueDate': '2026-12-16T00:00:00.000',
                'lastReviewed': '2026-12-01T00:00:00.000',
              },
            ],
          },
        ],
      }));

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.init();

      expect(settings.desiredRetention, closeTo(0.88, 0.0001));
      expect(settings.qcmGoodAnswerDuration, closeTo(2.0, 0.001));
      expect(settings.dailyNewCardsLimit, 30);
      expect(settings.dailyReviewCardsLimit, 80);
      expect(settings.bestTimeAttackScore, 510);
      expect(settings.cardDirectionMode, CardDirectionMode.random);
      expect(settings.maxIntervalDays, 240);
      expect(settings.swipeMapping, customSwipe);
      expect(settings.autoOptimizeFsrs, isTrue);
      expect(settings.fsrsWeights, FsrsService.defaultWeights);
      expect(settings.lastOptimizationReport, isNull);

      final storage = makeStorage();
      storage.configureDirectoryForTest(tempDir.path);
      await storage.loadCardStatsForTest(tempDir.path);
      await storage.loadReviewLogsForTest(tempDir.path);
      await storage.runPreMigrationSnapshotIfNeededForTest(tempDir.path);
      await storage.restoreBestMirrorForTest(tempDir.path);

      expect(File('${tempDir.path}/vault_backup.pre_v5.json').existsSync(), isTrue);
      final decks = await storage.getAllDecks();
      expect(decks.length, 1);
      final cards = await storage.getCardsForDeck(decks.first.id);
      expect(cards.first.interval, 15.0);
      expect(cards.first.stability, closeTo(15.2, 0.01));
      expect(cards.first.difficulty, closeTo(3.9, 0.01));
      expect(cards.first.lapses, 1);
      expect(cards.first.dueDate, DateTime(2026, 12, 16));
      expect(storage.reviewLogCount, 0);
    });

    test('Backup Universel JSON v5 préserve reviewLogs et paramètres d\'auto-optimisation', () async {
      final storage = makeStorage();
      storage.configureDirectoryForTest(tempDir.path);

      final deck = await storage.createDeck('OptV5');
      final card = Flashcard()
        ..front = 'TCP'
        ..back = 'Transmission Control Protocol'
        ..reps = 1
        ..dueDate = DateTime(2026, 12, 2);
      await storage.addCardsToDeck([card], deck);

      await storage.appendReviewLog(ReviewLogEntry(
        cardKey: 'optv5::TCP',
        timestampMs: DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch,
        rating: 3,
        elapsedDays: 0.0,
        prevReps: 0,
      ));
      await storage.appendReviewLog(ReviewLogEntry(
        cardKey: 'optv5::TCP',
        timestampMs: DateTime.utc(2026, 12, 4, 10).millisecondsSinceEpoch,
        rating: 4,
        elapsedDays: 3.0,
        prevReps: 1,
      ));

      final customWeights = List<double>.from(FsrsService.defaultWeights);
      customWeights[2] = 4.5;

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.applyOptimizationReport(
        FsrsOptimizationReport(
          ranAt: DateTime(2026, 12, 6, 12, 0),
          totalReviewsAnalyzed: 80,
          multiDayTransitions: 30,
          logLossBefore: 0.55,
          logLossAfter: 0.45,
          rmseBefore: 0.12,
          rmseAfter: 0.07,
          improved: true,
          weights: customWeights,
        ),
        sundayKey: '2026-12-06',
      );

      final exported = await storage.exportFullBackupJson(extraSettings: settings.toJson());
      final parsed = jsonDecode(exported) as Map<String, dynamic>;
      expect(parsed['version'], 5);
      expect((parsed['reviewLogs'] as List).length, 2);

      final targetDir = Directory.systemTemp.createTempSync('kawaii_v5_target_');
      final storage2 = makeStorage();
      try {
        storage2.configureDirectoryForTest(targetDir.path);
        final settings2 = SettingsProvider(customDirectoryPath: targetDir.path);

        await storage2.importFullBackupJson(
          exported,
          onSettingsImport: (m) => settings2.importJson(m),
        );

        expect(storage2.reviewLogCount, 2);
        expect(storage2.multiDayTransitionCount, 1);
        expect(settings2.fsrsWeights[2], closeTo(4.5, 0.001));
        expect(settings2.lastAutoOptimizeSundayKey, '2026-12-06');
        expect(settings2.lastOptimizationReport?.improved, isTrue);
      } finally {
        await storage2.flushMirrorBackup();
        await storage.flushMirrorBackup();
        targetDir.deleteSync(recursive: true);
      }
    });

    test('Upgrade bout-en-bout v1.4.0 -> v1.5.0 : zéro perte de données ni de paramètres', () async {
      final customSwipe = SwipeMapping.defaults.assign(SwipeDirection.left, 1);
      final customWeights = List<double>.from(FsrsService.defaultWeights);
      customWeights[2] = 4.25;

      // 1. Paramètres v1.4.0 complets sur disque (sans champs v1.5.0)
      File('${tempDir.path}/app_settings.json').writeAsStringSync(jsonEncode({
        'desiredRetention': 0.91,
        'qcmGoodAnswerDuration': 1.5,
        'dailyNewCardsLimit': 25,
        'dailyReviewCardsLimit': 70,
        'bestTimeAttackScore': 640,
        'cardDirectionMode': 'normal',
        'maxIntervalDays': 300,
        'swipeMapping': customSwipe.toJson(),
        'fsrsWeights': customWeights,
        'autoOptimizeFsrs': false,
        'lastAutoOptimizeSundayKey': '2026-11-29',
      }));

      // 2. review_logs.json + card_stats.json + vault_backup.json v5 existants
      File('${tempDir.path}/review_logs.json').writeAsStringSync(jsonEncode([
        {
          'c': 'eco::pib',
          't': DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch,
          'r': 3,
          'e': 0.0,
          'p': 0,
          's': 'review',
        },
      ]));
      File('${tempDir.path}/card_stats.json').writeAsStringSync(jsonEncode({
        'eco::pib': {'s': 8.5, 'd': 4.1, 'l': 0},
      }));
      File('${tempDir.path}/schema_version.json').writeAsStringSync(jsonEncode({'version': 5}));
      File('${tempDir.path}/vault_backup.json').writeAsStringSync(jsonEncode({
        'app': 'Kawaii Flashcards',
        'version': 5,
        'exportedAt': '2026-12-01T18:00:00.000',
        'decks': [
          {
            'name': 'Eco',
            'mode': 'longTermDays',
            'isActive': true,
            'createdAt': '2026-11-10T10:00:00.000',
            'cards': [
              {
                'front': 'PIB',
                'back': 'Produit Intérieur Brut',
                'reps': 3,
                'interval': 8.0,
                'ease': 2.5,
                'stability': 8.5,
                'difficulty': 4.1,
                'lapses': 0,
                'dueDate': '2026-12-09T00:00:00.000',
                'lastReviewed': '2026-12-01T00:00:00.000',
              },
            ],
          },
        ],
      }));

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.init();

      // Paramètres v1.4.0 100 % préservés
      expect(settings.desiredRetention, closeTo(0.91, 0.001));
      expect(settings.dailyNewCardsLimit, 25);
      expect(settings.dailyReviewCardsLimit, 70);
      expect(settings.maxIntervalDays, 300);
      expect(settings.swipeMapping, customSwipe);
      expect(settings.fsrsWeights[2], closeTo(4.25, 0.001));
      expect(settings.autoOptimizeFsrs, isFalse);
      expect(settings.lastAutoOptimizeSundayKey, '2026-11-29');

      // Nouveaux paramètres v1.5.0 initialisés aux défauts sûrs
      expect(settings.timeAttackInitialSeconds, 120);
      expect(settings.timeAttackBonusSeconds, 10);
      expect(settings.minCardsForStreak, 1);
      expect(settings.dailyMinNewCards, 0);

      // Après modification v1.5.0 -> round-trip JSON préservé
      await settings.setTimeAttackInitialSeconds(90);
      await settings.setTimeAttackBonusSeconds(5);
      await settings.setMinCardsForStreak(10);
      await settings.setDailyMinNewCards(4);

      final reloaded = SettingsProvider(customDirectoryPath: tempDir.path);
      await reloaded.init();
      expect(reloaded.timeAttackInitialSeconds, 90);
      expect(reloaded.timeAttackBonusSeconds, 5);
      expect(reloaded.minCardsForStreak, 10);
      expect(reloaded.dailyMinNewCards, 4);
      expect(reloaded.bestQcmStreak, 0);

      final storage = makeStorage();
      storage.configureDirectoryForTest(tempDir.path);
      await storage.loadCardStatsForTest(tempDir.path);
      await storage.loadReviewLogsForTest(tempDir.path);
      await storage.restoreBestMirrorForTest(tempDir.path);

      expect(storage.reviewLogCount, 1);
      final decks = await storage.getAllDecks();
      final cards = await storage.getCardsForDeck(decks.first.id);
      expect(cards.first.stability, closeTo(8.5, 0.01));
      expect(cards.first.interval, 8.0);
      await storage.flushMirrorBackup();
    });

    test('v1.6.0 : DailyStatsEntry.intensityLevelForThreshold, bestQcmStreak & compatibilité', () async {
      // Seuils dynamiques pour T = 10 -> 10 (100%), 15 (150%), 20 (200%), 30 (300%)
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 0).intensityLevelForThreshold(10), 0);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 1).intensityLevelForThreshold(10), -1);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 9).intensityLevelForThreshold(10), -1);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 10).intensityLevelForThreshold(10), 1);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 14).intensityLevelForThreshold(10), 1);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 15).intensityLevelForThreshold(10), 2);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 20).intensityLevelForThreshold(10), 3);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 30).intensityLevelForThreshold(10), 4);

      // T = 1 : jamais de -1, paliers strictement croissants (1, 2, 3, 4)
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 1).intensityLevelForThreshold(1), 1);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 2).intensityLevelForThreshold(1), 2);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 3).intensityLevelForThreshold(1), 3);
      expect(DailyStatsEntry(dateKey: '2026-12-10', reviewedCount: 4).intensityLevelForThreshold(1), 4);

      // StatsProvider + SettingsProvider bestQcmStreak persistance et fusion
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final day1 = DateTime(2026, 12, 9);
      final day2 = DateTime(2026, 12, 10);
      expect(await stats.recordQcmStreak(7, nowOverride: day1), isTrue);
      expect(await stats.recordQcmStreak(5, nowOverride: day1), isFalse);
      expect(await stats.recordQcmStreak(12, nowOverride: day2), isTrue);
      expect(stats.allTimeBestQcmStreak, 12);
      expect(stats.getStatsForDate(day1).bestQcmStreak, 7);
      expect(stats.getStatsForDate(day2).bestQcmStreak, 12);

      final statsReloaded = StatsProvider(customDirectoryPath: tempDir.path);
      await statsReloaded.init();
      expect(statsReloaded.allTimeBestQcmStreak, 12);
      expect(statsReloaded.getStatsForDate(day2).bestQcmStreak, 12);

      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      await settings.updateBestQcmStreak(12);
      await settings.updateBestQcmStreak(8); // ne doit jamais régresser
      final settingsReloaded = SettingsProvider(customDirectoryPath: tempDir.path);
      await settingsReloaded.init();
      expect(settingsReloaded.bestQcmStreak, 12);
    });

    test('v1.7.0 : timeSpentSeconds, moyenne 7j, DashboardStatSlots & zéro-perte', () async {
      final stats = StatsProvider(customDirectoryPath: tempDir.path);
      final refDay = DateTime(2026, 12, 10, 12, 0);

      // 3 jours actifs dans la semaine (600s + 300s + 500s = 1400s -> moyenne 7j = 200s)
      await stats.addTimeSpentSeconds(600, nowOverride: refDay.subtract(const Duration(days: 2)));
      await stats.addTimeSpentSeconds(300, nowOverride: refDay.subtract(const Duration(days: 1)));
      await stats.addTimeSpentSeconds(500, nowOverride: refDay);

      expect(stats.last7DaysTotalTimeSeconds(refDay), 1400);
      expect(stats.last7DaysAverageTimeSeconds(refDay), 200);
      expect(stats.getLastNDaysEntries(7, nowOverride: refDay).length, 7);
      expect(StatsProvider.formatDuration(45), '45s');
      expect(StatsProvider.formatDuration(600), '10m');
      expect(StatsProvider.formatDuration(3900), '1h05');

      final reloadedStats = StatsProvider(customDirectoryPath: tempDir.path);
      await reloadedStats.init();
      expect(reloadedStats.getStatsForDate(refDay).timeSpentSeconds, 500);
      expect(reloadedStats.last7DaysAverageTimeSeconds(refDay), 200);

      // SettingsProvider : défauts 3 slots (Jamais vues, À réviser, Série) puis personnalisation
      final settings = SettingsProvider(customDirectoryPath: tempDir.path);
      expect(settings.dashboardStatCount, 3);
      expect(settings.dashboardStatSlots, [
        DashboardStatType.unseenCards,
        DashboardStatType.dueCards,
        DashboardStatType.streak,
      ]);

      await settings.setDashboardStatCount(2);
      await settings.setDashboardStatSlot(0, DashboardStatType.todayTime);
      await settings.setDashboardStatSlot(1, DashboardStatType.retentionRate);

      final reloadedSettings = SettingsProvider(customDirectoryPath: tempDir.path);
      await reloadedSettings.init();
      expect(reloadedSettings.dashboardStatCount, 2);
      expect(reloadedSettings.dashboardStatSlots[0], DashboardStatType.todayTime);
      expect(reloadedSettings.dashboardStatSlots[1], DashboardStatType.retentionRate);
      expect(reloadedSettings.screenOrientationMode, ScreenOrientationMode.auto);
      expect(reloadedSettings.isOrientationLocked, isFalse);

      // Verrouillage orientation persisté
      await reloadedSettings.setScreenOrientationMode(ScreenOrientationMode.landscapeLeft);
      final reloadedOrientation = SettingsProvider(customDirectoryPath: tempDir.path);
      await reloadedOrientation.init();
      expect(reloadedOrientation.screenOrientationMode, ScreenOrientationMode.landscapeLeft);
      expect(reloadedOrientation.isOrientationLocked, isTrue);
      expect(
        reloadedOrientation.screenOrientationMode.deviceOrientations.length,
        1,
      );
    });
  });
}
