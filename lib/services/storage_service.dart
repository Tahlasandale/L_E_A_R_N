import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import '../models/daily_stats.dart';
import '../models/deck.dart';
import '../models/flashcard.dart';
import '../models/review_log.dart';
import 'fsrs_optimizer_service.dart';
import 'fsrs_service.dart';

class _PersistedCardStats {
  List<int> failTimestamps;
  double? stability;
  double? difficulty;
  int? lapses;

  _PersistedCardStats({
    List<int>? failTimestamps,
    this.stability,
    this.difficulty,
    this.lapses,
  }) : failTimestamps = failTimestamps ?? [];
}

class MirrorHealthStatus {
  final bool internalOk;
  final bool downloadOk;
  final bool externalOk;
  final DateTime? lastBackupAt;
  final String? downloadError;
  final int schemaVersion;

  const MirrorHealthStatus({
    this.internalOk = false,
    this.downloadOk = false,
    this.externalOk = false,
    this.lastBackupAt,
    this.downloadError,
    this.schemaVersion = StorageService.currentSchemaVersion,
  });

  MirrorHealthStatus copyWith({
    bool? internalOk,
    bool? downloadOk,
    bool? externalOk,
    DateTime? lastBackupAt,
    String? downloadError,
    bool clearDownloadError = false,
    int? schemaVersion,
  }) {
    return MirrorHealthStatus(
      internalOk: internalOk ?? this.internalOk,
      downloadOk: downloadOk ?? this.downloadOk,
      externalOk: externalOk ?? this.externalOk,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      downloadError: clearDownloadError ? null : (downloadError ?? this.downloadError),
      schemaVersion: schemaVersion ?? this.schemaVersion,
    );
  }
}

class _BackupCandidate {
  final File file;
  final String sourceLabel;
  final String jsonContent;
  final int score;
  final DateTime? exportedAt;

  const _BackupCandidate({
    required this.file,
    required this.sourceLabel,
    required this.jsonContent,
    required this.score,
    required this.exportedAt,
  });
}

class StorageService {
  static const int currentSchemaVersion = 5;
  static const int maxReviewLogsStored = 50000;
  static const String _downloadMirrorDir = '/storage/emulated/0/Download/KawaiiFlashcards';

  Isar? _isar;
  final List<Deck> _webDecks = [];
  int _webIdCounter = 1;
  String? _storageDirectoryPath;
  bool didAutoRestoreFromMirror = false;
  String? autoRestoreSource;
  int autoRestoredDeckCount = 0;
  int autoRestoredCardCount = 0;

  // Sidecar mémoire pour échecs + état FSRS (clé: "<deckNameLower>::<frontTrim>")
  final Map<String, _PersistedCardStats> _cardStatsSidecar = {};

  // Sidecar mémoire pour le journal de révisions (optimiseur FSRS Anki)
  final List<ReviewLogEntry> _reviewLogs = [];

  // Queue d'écriture sérialisée et coalescente pour éviter toute race condition sur .tmp
  Future<void>? _mirrorInFlight;
  bool _hasQueuedMirrorWrite = false;
  bool _queuedAllowEmptyOverwrite = false;

  Future<void>? _cardStatsSaveInFlight;
  bool _hasQueuedCardStatsSave = false;

  Future<void>? _reviewLogsSaveInFlight;
  bool _hasQueuedReviewLogsSave = false;

  MirrorHealthStatus _mirrorHealth = const MirrorHealthStatus();
  MirrorHealthStatus get mirrorHealth => _mirrorHealth;

  Isar? get isar => _isar;
  bool get hasIsar => _isar != null && !kIsWeb;

  StorageService([Isar? isarInstance]) {
    if (isarInstance != null) {
      _isar = isarInstance;
    }
  }

  @visibleForTesting
  void configureDirectoryForTest(String path) {
    _storageDirectoryPath = path;
  }

  @visibleForTesting
  Future<void> runPreMigrationSnapshotIfNeededForTest(String path) =>
      _runPreMigrationSnapshotIfNeeded(path);

  @visibleForTesting
  Future<void> restoreBestMirrorForTest(String path) =>
      _checkAndAutoRestoreMirror(path);

  @visibleForTesting
  Future<void> migrateLegacyMinutesDecksForTest() =>
      _migrateLegacyMinutesDecksToDays();

  @visibleForTesting
  Future<void> loadCardStatsForTest(String path) =>
      _loadCardStatsSidecar(path);

  @visibleForTesting
  Future<void> loadReviewLogsForTest(String path) =>
      _loadReviewLogsSidecar(path);

  /// Initialise l'instance Isar avec garde pré-migration, sécurité de verrou et miroir JSON v5
  Future<void> init({String? customPath}) async {
    if (kIsWeb) {
      return;
    }

    String path;
    if (customPath != null) {
      path = customPath;
    } else {
      try {
        final dir = await getApplicationDocumentsDirectory();
        path = dir.path;
      } catch (e) {
        debugPrint('getApplicationDocumentsDirectory error: $e');
        return;
      }
    }
    _storageDirectoryPath = path;

    await _loadCardStatsSidecar(path);
    await _loadReviewLogsSidecar(path);
    await _runPreMigrationSnapshotIfNeeded(path);

    if (Isar.instanceNames.contains('default')) {
      _isar = Isar.getInstance('default');
      await _checkAndAutoRestoreMirror(path);
      await _migrateLegacyMinutesDecksToDays();
      return;
    }

    try {
      _isar = await Isar.open(
        [DeckSchema, FlashcardSchema],
        directory: path,
        name: 'default',
      );
    } catch (e) {
      debugPrint('Isar.open primary error: $e. Tentative de réouverture propre sans suppression de base...');
      try {
        final lockFile = File('$path/default.isar.lock');
        if (await lockFile.exists()) {
          await lockFile.delete();
        }
        _isar = await Isar.open(
          [DeckSchema, FlashcardSchema],
          directory: path,
          name: 'default',
        );
      } catch (e2) {
        debugPrint('Isar recovery error: $e2. Mise en quarantaine et réouverture...');
        try {
          final dbFile = File('$path/default.isar');
          if (await dbFile.exists()) {
            final ts = DateTime.now().millisecondsSinceEpoch;
            await dbFile.rename('$path/default.isar.quarantine_$ts.bak');
          }
          _isar = await Isar.open(
            [DeckSchema, FlashcardSchema],
            directory: path,
            name: 'default',
          );
        } catch (e3) {
          debugPrint('Isar quarantine reopen error: $e3. Bascule en mode mémoire de secours.');
        }
      }
    }

    // Auto-restauration multi-sources si la base est vide
    await _checkAndAutoRestoreMirror(path);
    await _migrateLegacyMinutesDecksToDays();
    await _writeSchemaVersion(path, currentSchemaVersion);
  }

  /// Sauvegarde de sûreté pré-migration avant montée de version.
  Future<void> _runPreMigrationSnapshotIfNeeded(String path) async {
    try {
      final schemaFile = File('$path/schema_version.json');
      int previousVersion = 0;
      if (await schemaFile.exists()) {
        try {
          final parsed = jsonDecode(await schemaFile.readAsString());
          if (parsed is Map && parsed['version'] is num) {
            previousVersion = (parsed['version'] as num).toInt();
          }
        } catch (_) {}
      }

      if (previousVersion < currentSchemaVersion) {
        final isarFile = File('$path/default.isar');
        final snapshotIsar = File('$path/default.isar.pre_v$currentSchemaVersion.bak');
        if (await isarFile.exists() && !await snapshotIsar.exists()) {
          await isarFile.copy(snapshotIsar.path);
        }

        final mirrorFile = File('$path/vault_backup.json');
        final snapshotMirror = File('$path/vault_backup.pre_v$currentSchemaVersion.json');
        if (await mirrorFile.exists() && !await snapshotMirror.exists()) {
          await mirrorFile.copy(snapshotMirror.path);
        }

        await _writeSchemaVersion(path, currentSchemaVersion);
      }
    } catch (e) {
      debugPrint('Pre-migration snapshot error: $e');
    }
  }

  Future<void> _writeSchemaVersion(String path, int version) async {
    try {
      final tmp = File('$path/schema_version.json.tmp');
      final target = File('$path/schema_version.json');
      await tmp.writeAsString(
        jsonEncode({
          'version': version,
          'updatedAt': DateTime.now().toIso8601String(),
        }),
        flush: true,
      );
      await tmp.rename(target.path);
    } catch (_) {}
  }

  /// Évalue les candidats de sauvegarde et retourne le plus riche et valide.
  Future<_BackupCandidate?> _selectBestBackupCandidate(String path) async {
    final List<MapEntry<File, String>> probes = [
      MapEntry(File('$path/vault_backup.json'), 'interne'),
      MapEntry(File('$path/vault_backup.prev.json'), 'interne (précédent)'),
      MapEntry(File('$_downloadMirrorDir/vault_backup.json'), 'Download/KawaiiFlashcards'),
    ];

    try {
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        probes.add(MapEntry(File('${extDir.path}/vault_backup.json'), 'stockage externe'));
      }
    } catch (_) {}

    _BackupCandidate? best;
    for (final probe in probes) {
      try {
        if (!await probe.key.exists()) continue;
        final content = await probe.key.readAsString();
        if (content.trim().isEmpty) continue;

        final parsed = jsonDecode(content);
        if (parsed is! Map<String, dynamic>) continue;
        final decks = parsed['decks'];
        if (decks is! List || decks.isEmpty) continue;

        int totalCards = 0;
        int totalReps = 0;
        for (final d in decks) {
          if (d is Map && d['cards'] is List) {
            final cList = d['cards'] as List;
            totalCards += cList.length;
            for (final c in cList) {
              if (c is Map && c['reps'] is num) {
                totalReps += (c['reps'] as num).toInt();
              }
            }
          }
        }
        final score = totalCards * 1000 + totalReps * 10 + decks.length;
        final exportedAtStr = parsed['exportedAt'] as String?;
        final exportedAt = exportedAtStr != null ? DateTime.tryParse(exportedAtStr) : null;

        final candidate = _BackupCandidate(
          file: probe.key,
          sourceLabel: probe.value,
          jsonContent: content,
          score: score,
          exportedAt: exportedAt,
        );

        if (best == null) {
          best = candidate;
        } else if (candidate.score > best.score) {
          best = candidate;
        } else if (candidate.score == best.score &&
            candidate.exportedAt != null &&
            (best.exportedAt == null || candidate.exportedAt!.isAfter(best.exportedAt!))) {
          best = candidate;
        }
      } catch (_) {
        // Candidat corrompu ou illisible : ignoré silencieusement
      }
    }
    return best;
  }

  /// Vérifie si la base est vide et auto-restaure depuis le meilleur miroir JSON
  Future<void> _checkAndAutoRestoreMirror(String path) async {
    try {
      final existing = await getAllDecks();
      if (existing.isNotEmpty) {
        return;
      }

      final candidate = await _selectBestBackupCandidate(path);
      if (candidate != null) {
        final stats = await importFullBackupJson(candidate.jsonContent);
        final dAdded = stats['decksAdded'] ?? 0;
        final cAdded = stats['cardsAdded'] ?? 0;
        if (dAdded > 0 || cAdded > 0) {
          didAutoRestoreFromMirror = true;
          autoRestoreSource = candidate.sourceLabel;
          autoRestoredDeckCount = dAdded;
          autoRestoredCardCount = cAdded;
          debugPrint('Auto-restauration réussie depuis ${candidate.sourceLabel}: $stats');
        }
      }
    } catch (e) {
      debugPrint('Erreur lors de la vérification du miroir JSON: $e');
    }
  }

  /// Restaure manuellement la base depuis le miroir externe (ou le meilleur candidat disponible)
  Future<Map<String, int>?> restoreFromExternalMirror({
    void Function(Map<String, dynamic> streakData)? onStreakImport,
    void Function(Map<String, dynamic> settingsData)? onSettingsImport,
    void Function(Map<String, dynamic> statsData)? onStatsImport,
  }) async {
    try {
      File? candidateFile;
      final extFile = File('$_downloadMirrorDir/vault_backup.json');
      if (await extFile.exists()) {
        candidateFile = extFile;
      } else {
        try {
          final extDir = await getExternalStorageDirectory();
          if (extDir != null) {
            final altFile = File('${extDir.path}/vault_backup.json');
            if (await altFile.exists()) {
              candidateFile = altFile;
            }
          }
        } catch (_) {}
      }

      if (candidateFile == null) return null;
      final jsonStr = await candidateFile.readAsString();
      if (jsonStr.trim().isEmpty) return null;
      return await importFullBackupJson(
        jsonStr,
        onStreakImport: onStreakImport,
        onSettingsImport: onSettingsImport,
        onStatsImport: onStatsImport,
      );
    } catch (e) {
      debugPrint('Erreur restoreFromExternalMirror: $e');
      return null;
    }
  }

  /// Met en file une écriture miroir sérialisée (coalescente) pour éviter toute concurrence.
  void _enqueueMirrorBackup({bool allowEmptyOverwrite = false}) {
    if (kIsWeb) return;
    _hasQueuedMirrorWrite = true;
    if (allowEmptyOverwrite) {
      _queuedAllowEmptyOverwrite = true;
    }
    _mirrorInFlight ??= _drainMirrorQueue();
  }

  Future<void> _drainMirrorQueue() async {
    try {
      while (_hasQueuedMirrorWrite) {
        final allowEmpty = _queuedAllowEmptyOverwrite;
        _hasQueuedMirrorWrite = false;
        _queuedAllowEmptyOverwrite = false;
        await writeMirrorBackupNow(allowEmptyOverwrite: allowEmpty);
      }
    } finally {
      _mirrorInFlight = null;
    }
  }

  /// Attend la fin de toute écriture miroir en attente.
  Future<void> flushMirrorBackup() async {
    if (_mirrorInFlight != null) {
      await _mirrorInFlight;
    } else if (_hasQueuedMirrorWrite) {
      _mirrorInFlight = _drainMirrorQueue();
      await _mirrorInFlight;
    }
  }

  /// Écrit une sauvegarde miroir atomique avec rotation `.prev.json` et Bouclier Anti-Écrasement.
  /// Retourne `false` si bloquée par le bouclier anti-écrasement.
  Future<bool> writeMirrorBackupNow({bool allowEmptyOverwrite = false}) async {
    if (kIsWeb) return false;
    final path = _storageDirectoryPath;
    if (path == null) return false;

    try {
      if (!await Directory(path).exists()) return false;
      final currentDecks = await getAllDecks();
      final targetFile = File('$path/vault_backup.json');

      // Bouclier Anti-Écrasement : refuser qu'une base vide écrase un miroir non vide
      if (currentDecks.isEmpty && !allowEmptyOverwrite && await targetFile.exists()) {
        try {
          final existingContent = await targetFile.readAsString();
          final parsed = jsonDecode(existingContent);
          if (parsed is Map && parsed['decks'] is List && (parsed['decks'] as List).isNotEmpty) {
            debugPrint('Anti-Wipe Shield: écrasement du miroir non vide bloqué.');
            return false;
          }
        } catch (_) {}
      }

      final jsonStr = await exportFullBackupJson();

      // Rotation anti-corruption : sauvegarder l'ancien miroir valide en .prev.json
      if (await targetFile.exists()) {
        try {
          final existingContent = await targetFile.readAsString();
          final parsed = jsonDecode(existingContent);
          if (parsed is Map && parsed['decks'] is List) {
            final prevTmp = File('$path/vault_backup.prev.json.tmp');
            final prevFile = File('$path/vault_backup.prev.json');
            await prevTmp.writeAsString(existingContent, flush: true);
            await prevTmp.rename(prevFile.path);
          }
        } catch (_) {}
      }

      // 1. Écriture atomique interne
      final tmpFile = File('$path/vault_backup.json.tmp');
      await tmpFile.writeAsString(jsonStr, flush: true);
      await tmpFile.rename(targetFile.path);

      bool downloadOk = false;
      String? downloadError;
      bool externalOk = false;

      // 2. Écriture miroir Download/KawaiiFlashcards
      try {
        final downloadDir = Directory(_downloadMirrorDir);
        if (!await downloadDir.exists()) {
          await downloadDir.create(recursive: true);
        }
        final extTmp = File('$_downloadMirrorDir/vault_backup.json.tmp');
        final extFile = File('$_downloadMirrorDir/vault_backup.json');
        await extTmp.writeAsString(jsonStr, flush: true);
        await extTmp.rename(extFile.path);
        downloadOk = true;
      } catch (e) {
        downloadError = e.toString();
        debugPrint('Miroir Download: $e');
      }

      // 3. Écriture miroir getExternalStorageDirectory()
      try {
        final extDir = await getExternalStorageDirectory();
        if (extDir != null) {
          final extTmp = File('${extDir.path}/vault_backup.json.tmp');
          final extFile = File('${extDir.path}/vault_backup.json');
          await extTmp.writeAsString(jsonStr, flush: true);
          await extTmp.rename(extFile.path);
          externalOk = true;
        }
      } catch (e) {
        debugPrint('Miroir getExternalStorageDirectory: $e');
      }

      _mirrorHealth = _mirrorHealth.copyWith(
        internalOk: true,
        downloadOk: downloadOk,
        externalOk: externalOk,
        lastBackupAt: DateTime.now(),
        downloadError: downloadError,
        clearDownloadError: downloadError == null,
      );
      return true;
    } catch (e) {
      debugPrint('Erreur écriture miroir JSON: $e');
      _mirrorHealth = _mirrorHealth.copyWith(internalOk: false);
      return false;
    }
  }

  // --- Sidecar atomique pour `failTimestamps` + état FSRS (S, D, lapses) des cartes ---

  static String _cardStatsKey(String deckName, String front) =>
      '${deckName.trim().toLowerCase()}::${front.trim()}';

  static String buildCardKey(String deckName, String front) =>
      _cardStatsKey(deckName, front);

  List<ReviewLogEntry> get reviewLogs => List.unmodifiable(_reviewLogs);
  int get reviewLogCount => _reviewLogs.length;
  int get multiDayTransitionCount =>
      FsrsOptimizerService.countMultiDayTransitions(_reviewLogs);
  DateTime? get firstReviewLogDate {
    if (_reviewLogs.isEmpty) return null;
    int minTs = _reviewLogs.first.timestampMs;
    for (final e in _reviewLogs) {
      if (e.timestampMs < minTs) minTs = e.timestampMs;
    }
    return DateTime.fromMillisecondsSinceEpoch(minTs);
  }

  Future<void> _loadReviewLogsSidecar(String path) async {
    try {
      final file = File('$path/review_logs.json');
      if (!await file.exists()) return;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return;
      final parsed = jsonDecode(content);
      if (parsed is List) {
        _reviewLogs.clear();
        for (final item in parsed) {
          final entry = ReviewLogEntry.fromJson(item);
          if (entry != null) {
            _reviewLogs.add(entry);
          }
        }
        _reviewLogs.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
        if (_reviewLogs.length > maxReviewLogsStored) {
          _reviewLogs.removeRange(0, _reviewLogs.length - maxReviewLogsStored);
        }
      }
    } catch (e) {
      debugPrint('Erreur lecture review_logs.json: $e');
    }
  }

  Future<void> _saveReviewLogsSidecar() async {
    final path = _storageDirectoryPath;
    if (kIsWeb || path == null) return;
    _hasQueuedReviewLogsSave = true;
    if (_reviewLogsSaveInFlight != null) {
      return _reviewLogsSaveInFlight!;
    }
    _reviewLogsSaveInFlight = _drainReviewLogsQueue();
    return _reviewLogsSaveInFlight!;
  }

  Future<void> _drainReviewLogsQueue() async {
    try {
      while (_hasQueuedReviewLogsSave) {
        _hasQueuedReviewLogsSave = false;
        final path = _storageDirectoryPath;
        if (kIsWeb || path == null) break;
        try {
          if (!await Directory(path).exists()) continue;
          final snapshot = List<Map<String, dynamic>>.generate(
            _reviewLogs.length,
            (i) => _reviewLogs[i].toJson(),
          );
          final tmp = File('$path/review_logs.json.tmp');
          final target = File('$path/review_logs.json');
          await tmp.writeAsString(jsonEncode(snapshot), flush: true);
          await tmp.rename(target.path);
        } catch (e) {
          debugPrint('Erreur écriture review_logs.json: $e');
        }
      }
    } finally {
      _reviewLogsSaveInFlight = null;
    }
  }

  /// Ajoute une révision au journal persistant pour l'optimiseur FSRS-4.5.
  Future<void> appendReviewLog(ReviewLogEntry entry) async {
    _reviewLogs.add(entry);
    if (_reviewLogs.length > maxReviewLogsStored) {
      _reviewLogs.removeRange(0, _reviewLogs.length - maxReviewLogsStored);
    }
    await _saveReviewLogsSidecar();
  }

  Future<void> _loadCardStatsSidecar(String path) async {
    try {
      final file = File('$path/card_stats.json');
      if (!await file.exists()) return;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return;
      final parsed = jsonDecode(content);
      if (parsed is Map) {
        _cardStatsSidecar.clear();
        for (final entry in parsed.entries) {
          final key = entry.key.toString();
          if (entry.value is List) {
            // Format v1.2.0 rétrocompatible : List<int> de failTimestamps
            _cardStatsSidecar[key] = _PersistedCardStats(
              failTimestamps: (entry.value as List)
                  .whereType<num>()
                  .map((e) => e.toInt())
                  .toList(),
            );
          } else if (entry.value is Map) {
            final m = Map<String, dynamic>.from(entry.value as Map);
            _cardStatsSidecar[key] = _PersistedCardStats(
              failTimestamps: (m['fails'] as List?)
                      ?.whereType<num>()
                      .map((e) => e.toInt())
                      .toList() ??
                  [],
              stability: (m['s'] as num?)?.toDouble(),
              difficulty: (m['d'] as num?)?.toDouble(),
              lapses: (m['l'] as num?)?.toInt(),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Erreur lecture card_stats.json: $e');
    }
  }

  Future<void> _saveCardStatsSidecar() async {
    final path = _storageDirectoryPath;
    if (kIsWeb || path == null) return;
    _hasQueuedCardStatsSave = true;
    if (_cardStatsSaveInFlight != null) {
      return _cardStatsSaveInFlight!;
    }
    _cardStatsSaveInFlight = _drainCardStatsQueue();
    return _cardStatsSaveInFlight!;
  }

  Future<void> _drainCardStatsQueue() async {
    try {
      while (_hasQueuedCardStatsSave) {
        _hasQueuedCardStatsSave = false;
        final path = _storageDirectoryPath;
        if (kIsWeb || path == null) break;
        try {
          if (!await Directory(path).exists()) continue;
          final Map<String, dynamic> encoded = {};
          for (final entry in _cardStatsSidecar.entries) {
            final v = entry.value;
            if (v.failTimestamps.isEmpty && (v.stability == null || v.stability! <= 0) && (v.lapses ?? 0) <= 0) {
              continue;
            }
            encoded[entry.key] = {
              if (v.failTimestamps.isNotEmpty) 'fails': v.failTimestamps,
              if (v.stability != null && v.stability! > 0) 's': v.stability,
              if (v.difficulty != null) 'd': v.difficulty,
              if (v.lapses != null && v.lapses! > 0) 'l': v.lapses,
            };
          }
          final tmp = File('$path/card_stats.json.tmp');
          final target = File('$path/card_stats.json');
          await tmp.writeAsString(jsonEncode(encoded), flush: true);
          await tmp.rename(target.path);
        } catch (e) {
          debugPrint('Erreur écriture card_stats.json: $e');
        }
      }
    } finally {
      _cardStatsSaveInFlight = null;
    }
  }

  void _hydrateCardStats(Flashcard card, {String? deckName, bool isLegacyMinutes = false}) {
    final dName = deckName ?? card.deck.value?.name ?? '';
    if (dName.isNotEmpty) {
      final key = _cardStatsKey(dName, card.front);
      final stored = _cardStatsSidecar[key];
      if (stored != null) {
        if (stored.failTimestamps.isNotEmpty) {
          final merged = <int>{...card.failTimestamps, ...stored.failTimestamps}.toList()..sort();
          card.failTimestamps = merged;
        }
        if (stored.stability != null && stored.stability! > 0.0 && card.stability <= 0.0) {
          card.stability = stored.stability!;
        }
        if (stored.difficulty != null && (stored.stability ?? 0.0) > 0.0) {
          card.difficulty = stored.difficulty!;
        }
        if (stored.lapses != null && stored.lapses! > card.lapses) {
          card.lapses = stored.lapses!;
        }
      }
    }
    if (!isLegacyMinutes && card.reps > 0 && !card.hasFsrsState) {
      FsrsService.initializeFsrsFromLegacyLongTerm(card);
    }
  }

  void _syncCardStatsToMemory(Flashcard card, {String? deckName}) {
    final dName = deckName ?? card.deck.value?.name ?? '';
    if (dName.isEmpty) return;
    final key = _cardStatsKey(dName, card.front);
    final hasAnyFails = card.failTimestamps.isNotEmpty;
    final hasAnyFsrs = card.hasFsrsState;
    if (!hasAnyFails && !hasAnyFsrs) {
      _cardStatsSidecar.remove(key);
    } else {
      _cardStatsSidecar[key] = _PersistedCardStats(
        failTimestamps: List<int>.from(card.failTimestamps)..sort(),
        stability: hasAnyFsrs ? card.stability : null,
        difficulty: hasAnyFsrs ? card.difficulty : null,
        lapses: card.lapses,
      );
    }
  }

  /// Migre automatiquement tous les anciens paquets `intensiveMinutes` vers `longTermDays` (jours FSRS).
  Future<void> _migrateLegacyMinutesDecksToDays() async {
    final decks = await getAllDecks();
    bool anyMigrated = false;

    for (final deck in decks) {
      if (deck.mode != FsrsMode.intensiveMinutes) continue;
      final cards = await getCardsForDeck(deck.id);
      for (final card in cards) {
        FsrsService.migrateLegacyMinutesCard(card);
        _syncCardStatsToMemory(card, deckName: deck.name);
      }
      deck.mode = FsrsMode.longTermDays;
      if (hasIsar) {
        await _isar!.writeTxn(() async {
          await _isar!.flashcards.putAll(cards);
          final actual = await _isar!.decks.get(deck.id) ?? deck;
          actual.mode = FsrsMode.longTermDays;
          await _isar!.decks.put(actual);
        });
      }
      anyMigrated = true;
    }

    if (anyMigrated) {
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
    }
  }

  /// Récupère tous les paquets
  Future<List<Deck>> getAllDecks() async {
    if (!hasIsar) {
      for (final d in _webDecks) {
        final isMin = d.mode == FsrsMode.intensiveMinutes;
        for (final c in d.webCards) {
          c.deck.value ??= d;
          _hydrateCardStats(c, deckName: d.name, isLegacyMinutes: isMin);
        }
      }
      return List.unmodifiable(_webDecks);
    }
    try {
      final decks = await _isar!.decks.where().findAll();
      for (var deck in decks) {
        await deck.cards.load();
        final isMin = deck.mode == FsrsMode.intensiveMinutes;
        for (final c in deck.cards) {
          c.deck.value ??= deck;
          _hydrateCardStats(c, deckName: deck.name, isLegacyMinutes: isMin);
        }
      }
      return decks;
    } catch (e) {
      debugPrint('getAllDecks error: $e');
      return List.unmodifiable(_webDecks);
    }
  }

  /// Crée un nouveau paquet (FSRS en jours uniquement)
  Future<Deck> createDeck(String name, {FsrsMode mode = FsrsMode.longTermDays}) async {
    if (!hasIsar) {
      final existing = _webDecks.where((d) => d.name == name.trim()).firstOrNull;
      if (existing != null) {
        return existing;
      }
      final newDeck = Deck()
        ..id = _webIdCounter++
        ..name = name.trim()
        ..mode = mode
        ..createdAt = DateTime.now();
      _webDecks.add(newDeck);
      _enqueueMirrorBackup();
      return newDeck;
    }

    final existing = await _isar!.decks.filter().nameEqualTo(name.trim()).findFirst();
    if (existing != null) {
      return existing;
    }

    final newDeck = Deck()
      ..name = name.trim()
      ..mode = mode
      ..createdAt = DateTime.now();

    await _isar!.writeTxn(() async {
      await _isar!.decks.put(newDeck);
    });

    _enqueueMirrorBackup();
    return newDeck;
  }

  /// Renomme un paquet avec contrôle d'unicité
  Future<bool> renameDeck(Deck deck, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return false;
    if (clean == deck.name) return true;
    final oldName = deck.name;

    if (!hasIsar) {
      final conflict = _webDecks.any((d) => d.id != deck.id && d.name.toLowerCase() == clean.toLowerCase());
      if (conflict) return false;
      final target = _webDecks.where((d) => d.id == deck.id).firstOrNull ?? deck;
      target.name = clean;
      deck.name = clean;
      for (final c in target.webCards) {
        _cardStatsSidecar.remove(_cardStatsKey(oldName, c.front));
        _syncCardStatsToMemory(c, deckName: clean);
      }
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
      return true;
    }

    final conflict = await _isar!.decks.filter().nameEqualTo(clean, caseSensitive: false).findFirst();
    if (conflict != null && conflict.id != deck.id) return false;

    await _isar!.writeTxn(() async {
      final actual = await _isar!.decks.get(deck.id) ?? deck;
      actual.name = clean;
      deck.name = clean;
      await _isar!.decks.put(actual);
    });

    final cards = await getCardsForDeck(deck.id);
    for (final c in cards) {
      _cardStatsSidecar.remove(_cardStatsKey(oldName, c.front));
      _syncCardStatsToMemory(c, deckName: clean);
    }
    await _saveCardStatsSidecar();
    _enqueueMirrorBackup();
    return true;
  }

  /// Met à jour un paquet (préserve createdAt)
  Future<void> updateDeck(Deck deck) async {
    if (!hasIsar) {
      final idx = _webDecks.indexWhere((d) => d.id == deck.id);
      if (idx != -1) {
        _webDecks[idx] = deck;
      }
      _enqueueMirrorBackup();
      return;
    }

    await _isar!.writeTxn(() async {
      final actual = await _isar!.decks.get(deck.id) ?? deck;
      actual.name = deck.name;
      actual.mode = deck.mode;
      actual.isActive = deck.isActive;
      actual.createdAt = deck.createdAt;
      await _isar!.decks.put(actual);
    });
    _enqueueMirrorBackup();
  }

  /// Supprime un paquet et toutes ses cartes associées
  Future<void> deleteDeck(Id deckId) async {
    if (!hasIsar) {
      final target = _webDecks.where((d) => d.id == deckId).firstOrNull;
      if (target != null) {
        for (final c in target.webCards) {
          _cardStatsSidecar.remove(_cardStatsKey(target.name, c.front));
        }
      }
      _webDecks.removeWhere((d) => d.id == deckId);
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup(allowEmptyOverwrite: _webDecks.isEmpty);
      return;
    }

    final deck = await _isar!.decks.get(deckId);
    if (deck == null) return;

    await deck.cards.load();
    for (final c in deck.cards) {
      _cardStatsSidecar.remove(_cardStatsKey(deck.name, c.front));
    }
    final cardIds = deck.cards.map((c) => c.id).toList();

    await _isar!.writeTxn(() async {
      await _isar!.flashcards.deleteAll(cardIds);
      await _isar!.decks.delete(deckId);
    });
    await _saveCardStatsSidecar();
    final remaining = await getAllDecks();
    _enqueueMirrorBackup(allowEmptyOverwrite: remaining.isEmpty);
  }

  /// Récupère toutes les cartes d'un paquet
  Future<List<Flashcard>> getCardsForDeck(Id deckId) async {
    if (!hasIsar) {
      final deck = _webDecks.where((d) => d.id == deckId).firstOrNull;
      if (deck == null) return [];
      final isMin = deck.mode == FsrsMode.intensiveMinutes;
      for (final c in deck.webCards) {
        _hydrateCardStats(c, deckName: deck.name, isLegacyMinutes: isMin);
      }
      return deck.webCards.toList();
    }

    final deck = await _isar!.decks.get(deckId);
    if (deck == null) return [];
    await deck.cards.load();
    final isMin = deck.mode == FsrsMode.intensiveMinutes;
    for (final c in deck.cards) {
      c.deck.value ??= deck;
      _hydrateCardStats(c, deckName: deck.name, isLegacyMinutes: isMin);
    }
    return deck.cards.toList();
  }

  /// Ajoute une liste de cartes dans un paquet
  Future<void> addCardsToDeck(List<Flashcard> cards, Deck deck) async {
    if (!hasIsar) {
      final targetDeck = _webDecks.where((d) => d.id == deck.id).firstOrNull ?? deck;
      for (var card in cards) {
        if (card.id == Isar.autoIncrement || card.id == 0) {
          card.id = _webIdCounter++;
        }
        card.deck.value = targetDeck;
        _syncCardStatsToMemory(card, deckName: targetDeck.name);
        if (!targetDeck.webCards.contains(card)) {
          targetDeck.webCards.add(card);
        }
        if (deck != targetDeck && !deck.webCards.contains(card)) {
          deck.webCards.add(card);
        }
      }
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
      return;
    }

    final targetDeck = await _isar!.decks.get(deck.id) ?? deck;
    await _isar!.writeTxn(() async {
      await _isar!.flashcards.putAll(cards);
      for (var card in cards) {
        card.deck.value = targetDeck;
        await card.deck.save();
        _syncCardStatsToMemory(card, deckName: targetDeck.name);
      }
    });

    await targetDeck.cards.load();
    if (deck != targetDeck) {
      await deck.cards.load();
    }
    await _saveCardStatsSidecar();
    _enqueueMirrorBackup();
  }

  /// Sauvegarde ou met à jour une seule carte
  Future<void> saveCard(Flashcard card) async {
    if (!hasIsar) {
      if (card.deck.value != null) {
        card.deck.value!.webCards.removeWhere((c) => c.id == card.id);
        card.deck.value!.webCards.add(card);
        _syncCardStatsToMemory(card, deckName: card.deck.value!.name);
      }
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
      return;
    }

    await _isar!.writeTxn(() async {
      await _isar!.flashcards.put(card);
      if (card.deck.value != null) {
        await card.deck.save();
      }
    });
    await card.deck.load();
    _syncCardStatsToMemory(card, deckName: card.deck.value?.name);
    await _saveCardStatsSidecar();
    _enqueueMirrorBackup();
  }

  /// Sauvegarde ou met à jour plusieurs cartes
  Future<void> saveCards(List<Flashcard> cards) async {
    if (!hasIsar) {
      for (final card in cards) {
        if (card.deck.value != null) {
          card.deck.value!.webCards.removeWhere((c) => c.id == card.id);
          card.deck.value!.webCards.add(card);
          _syncCardStatsToMemory(card, deckName: card.deck.value!.name);
        }
      }
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
      return;
    }

    await _isar!.writeTxn(() async {
      await _isar!.flashcards.putAll(cards);
      for (var card in cards) {
        await card.deck.save();
      }
    });
    for (final card in cards) {
      await card.deck.load();
      _syncCardStatsToMemory(card, deckName: card.deck.value?.name);
    }
    await _saveCardStatsSidecar();
    _enqueueMirrorBackup();
  }

  /// Supprime une carte
  Future<void> deleteCard(Id cardId) async {
    if (!hasIsar) {
      for (var d in _webDecks) {
        final removed = d.webCards.where((c) => c.id == cardId).toList();
        for (final c in removed) {
          _cardStatsSidecar.remove(_cardStatsKey(d.name, c.front));
        }
        d.webCards.removeWhere((c) => c.id == cardId);
      }
      await _saveCardStatsSidecar();
      _enqueueMirrorBackup();
      return;
    }

    final existing = await _isar!.flashcards.get(cardId);
    if (existing != null) {
      await existing.deck.load();
      if (existing.deck.value != null) {
        _cardStatsSidecar.remove(_cardStatsKey(existing.deck.value!.name, existing.front));
      }
    }
    await _isar!.writeTxn(() async {
      await _isar!.flashcards.delete(cardId);
    });
    await _saveCardStatsSidecar();
    _enqueueMirrorBackup();
  }

  /// Récupère toutes les cartes de la base (pour distracteurs QCM fallback)
  Future<List<Flashcard>> getAllCards() async {
    if (!hasIsar) {
      final list = <Flashcard>[];
      for (final d in _webDecks) {
        for (final c in d.webCards) {
          _hydrateCardStats(c, deckName: d.name);
          list.add(c);
        }
      }
      return list;
    }

    final all = await _isar!.flashcards.where().findAll();
    for (final c in all) {
      await c.deck.load();
      _hydrateCardStats(c, deckName: c.deck.value?.name);
    }
    return all;
  }

  /// Récupère toutes les cartes dues pour une liste d'identifiants de paquets
  Future<List<Flashcard>> getDueCardsForDecks(List<Id> deckIds, {DateTime? now}) async {
    final reference = now ?? DateTime.now();

    if (!hasIsar) {
      final allDue = <Flashcard>[];
      for (var deckId in deckIds) {
        final deck = _webDecks.where((d) => d.id == deckId).firstOrNull;
        if (deck == null) continue;
        for (final c in deck.webCards) {
          _hydrateCardStats(c, deckName: deck.name);
          if (c.dueDate.isBefore(reference) || c.dueDate.isAtSameMomentAs(reference)) {
            allDue.add(c);
          }
        }
      }
      return allDue;
    }

    final allDue = <Flashcard>[];

    for (var deckId in deckIds) {
      final deck = await _isar!.decks.get(deckId);
      if (deck == null) continue;
      await deck.cards.load();

      for (final c in deck.cards) {
        _hydrateCardStats(c, deckName: deck.name);
        if (c.dueDate.isBefore(reference) || c.dueDate.isAtSameMomentAs(reference)) {
          allDue.add(c);
        }
      }
    }

    return allDue;
  }

  /// Récupère jusqu'à `limit` cartes les plus ratées des 7 derniers jours
  /// UNIQUEMENT parmi les paquets `deckIds` sélectionnés (pour le Boss Duel final).
  Future<List<Flashcard>> getTopFailedCardsLastWeek({
    required List<Id> deckIds,
    int limit = 3,
    DateTime? now,
  }) async {
    if (deckIds.isEmpty || limit <= 0) return [];
    final ref = now ?? DateTime.now();
    final List<Flashcard> candidates = [];

    for (final deckId in deckIds) {
      final cards = await getCardsForDeck(deckId);
      for (final card in cards) {
        if (card.recentFailCount(now: ref, windowDays: 7) > 0) {
          candidates.add(card);
        }
      }
    }

    candidates.sort((a, b) {
      final cmpCount = b.recentFailCount(now: ref, windowDays: 7)
          .compareTo(a.recentFailCount(now: ref, windowDays: 7));
      if (cmpCount != 0) return cmpCount;

      final aLast = a.lastFailTimestamp ?? 0;
      final bLast = b.lastFailTimestamp ?? 0;
      final cmpLast = bLast.compareTo(aLast);
      if (cmpLast != 0) return cmpLast;

      return a.ease.compareTo(b.ease);
    });

    return candidates.take(limit).toList();
  }

  /// Exporte l'intégralité de la base de données (Backup Universel JSON v3)
  Future<String> exportFullBackupJson({
    Map<String, dynamic>? extraSettings,
    Map<String, dynamic>? streakData,
    Map<String, dynamic>? dailyStatsData,
  }) async {
    Map<String, dynamic>? finalStreak = streakData;
    Map<String, dynamic>? finalSettings = extraSettings;
    Map<String, dynamic>? finalStats = dailyStatsData;

    if (_storageDirectoryPath != null) {
      if (finalStreak == null) {
        try {
          final sFile = File('$_storageDirectoryPath/streak_data.json');
          if (await sFile.exists()) {
            finalStreak = jsonDecode(await sFile.readAsString()) as Map<String, dynamic>?;
          }
        } catch (_) {}
      }
      if (finalSettings == null) {
        try {
          final setFile = File('$_storageDirectoryPath/app_settings.json');
          if (await setFile.exists()) {
            finalSettings = jsonDecode(await setFile.readAsString()) as Map<String, dynamic>?;
          }
        } catch (_) {}
      }
      if (finalStats == null) {
        try {
          final stFile = File('$_storageDirectoryPath/daily_stats.json');
          if (await stFile.exists()) {
            finalStats = jsonDecode(await stFile.readAsString()) as Map<String, dynamic>?;
          }
        } catch (_) {}
      }
    }

    final allDecks = await getAllDecks();
    final List<Map<String, dynamic>> decksData = [];

    for (final deck in allDecks) {
      final cards = await getCardsForDeck(deck.id);
      decksData.add({
        'name': deck.name,
        'mode': deck.mode == FsrsMode.intensiveMinutes ? 'intensiveMinutes' : 'longTermDays',
        'isActive': deck.isActive,
        'createdAt': deck.createdAt.toIso8601String(),
        'cards': cards.map((c) => {
          'front': c.front,
          'back': c.back,
          'reps': c.reps,
          'interval': c.interval,
          'ease': c.ease,
          if (c.hasFsrsState) 'stability': c.stability,
          if (c.hasFsrsState) 'difficulty': c.difficulty,
          if (c.lapses > 0) 'lapses': c.lapses,
          'dueDate': c.dueDate.toIso8601String(),
          'lastReviewed': c.lastReviewed?.toIso8601String(),
          if (c.failTimestamps.isNotEmpty) 'failTimestamps': c.failTimestamps,
        }).toList(),
      });
    }

    final Map<String, dynamic> root = {
      'app': 'Kawaii Flashcards',
      'version': 5,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': ?finalSettings,
      'streak': ?finalStreak,
      'dailyStats': ?finalStats,
      'decks': decksData,
      if (_reviewLogs.isNotEmpty)
        'reviewLogs': _reviewLogs.map((e) => e.toJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(root);
  }

  /// Importe une sauvegarde JSON (v1, v2, v3, v4 ou v5) avec Fusion Intelligente Systématique
  Future<Map<String, int>> importFullBackupJson(
    String jsonStr, {
    void Function(Map<String, dynamic> streakData)? onStreakImport,
    void Function(Map<String, dynamic> settingsData)? onSettingsImport,
    void Function(Map<String, dynamic> statsData)? onStatsImport,
  }) async {
    int decksAdded = 0;
    int cardsAdded = 0;
    int cardsUpdated = 0;

    final dynamic parsed = jsonDecode(jsonStr);
    if (parsed is! Map<String, dynamic>) {
      throw const FormatException('Le fichier de sauvegarde n\'est pas un objet JSON valide.');
    }

    if (parsed['streak'] is Map) {
      final sMap = Map<String, dynamic>.from(parsed['streak'] as Map);
      onStreakImport?.call(sMap);
      if (_storageDirectoryPath != null) {
        try {
          final tmp = File('$_storageDirectoryPath/streak_data.json.tmp');
          final sFile = File('$_storageDirectoryPath/streak_data.json');
          await tmp.writeAsString(jsonEncode(sMap), flush: true);
          await tmp.rename(sFile.path);
        } catch (_) {}
      }
    }

    if (parsed['settings'] is Map) {
      final setMap = Map<String, dynamic>.from(parsed['settings'] as Map);
      onSettingsImport?.call(setMap);
      if (_storageDirectoryPath != null) {
        try {
          final tmp = File('$_storageDirectoryPath/app_settings.json.tmp');
          final setFile = File('$_storageDirectoryPath/app_settings.json');
          await tmp.writeAsString(jsonEncode(setMap), flush: true);
          await tmp.rename(setFile.path);
        } catch (_) {}
      }
    }

    if (parsed['dailyStats'] is Map) {
      final stMap = Map<String, dynamic>.from(parsed['dailyStats'] as Map);
      onStatsImport?.call(stMap);
      if (_storageDirectoryPath != null) {
        await _mergeAndSaveDailyStatsOnDisk(_storageDirectoryPath!, stMap);
      }
    }

    if (parsed['reviewLogs'] is List) {
      final existingKeys = _reviewLogs.map((e) => e.dedupKey).toSet();
      bool addedAnyLog = false;
      for (final raw in parsed['reviewLogs'] as List) {
        final entry = ReviewLogEntry.fromJson(raw);
        if (entry != null && existingKeys.add(entry.dedupKey)) {
          _reviewLogs.add(entry);
          addedAnyLog = true;
        }
      }
      if (addedAnyLog) {
        _reviewLogs.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
        if (_reviewLogs.length > maxReviewLogsStored) {
          _reviewLogs.removeRange(0, _reviewLogs.length - maxReviewLogsStored);
        }
        await _saveReviewLogsSidecar();
      }
    }

    final rawDecks = parsed['decks'];
    if (rawDecks is! List) {
      return {'decksAdded': 0, 'cardsAdded': 0, 'cardsUpdated': 0};
    }

    // Charger une seule fois les paquets existants (O(D))
    final existingDecks = await getAllDecks();
    final Map<String, Deck> deckByLowerName = {
      for (final d in existingDecks) d.name.toLowerCase(): d,
    };

    for (final rawDeck in rawDecks) {
      if (rawDeck is! Map) continue;
      final deckMap = Map<String, dynamic>.from(rawDeck);
      final deckName = (deckMap['name'] as String?)?.trim();
      if (deckName == null || deckName.isEmpty) continue;

      final modeStr = deckMap['mode'] as String?;
      final wasLegacyMinutes = modeStr == 'intensiveMinutes';
      final isActive = deckMap['isActive'] as bool? ?? true;
      final createdAtStr = deckMap['createdAt'] as String?;
      final createdAt = createdAtStr != null ? DateTime.tryParse(createdAtStr) : null;

      Deck? targetDeck = deckByLowerName[deckName.toLowerCase()];
      if (targetDeck == null) {
        targetDeck = await createDeck(deckName, mode: FsrsMode.longTermDays);
        targetDeck.isActive = isActive;
        if (createdAt != null) targetDeck.createdAt = createdAt;
        await updateDeck(targetDeck);
        deckByLowerName[deckName.toLowerCase()] = targetDeck;
        decksAdded++;
      } else if (targetDeck.mode == FsrsMode.intensiveMinutes) {
        targetDeck.mode = FsrsMode.longTermDays;
        await updateDeck(targetDeck);
      }

      final rawCards = deckMap['cards'];
      if (rawCards is List && rawCards.isNotEmpty) {
        final existingCards = await getCardsForDeck(targetDeck.id);
        final Map<String, Flashcard> existingByFront = {
          for (final c in existingCards) c.front.trim(): c,
        };
        final List<Flashcard> cardsToAdd = [];
        final List<Flashcard> cardsToSave = [];
        bool statsChanged = false;

        for (final rawCard in rawCards) {
          if (rawCard is! Map) continue;
          final cardMap = Map<String, dynamic>.from(rawCard);
          final front = (cardMap['front'] as String?)?.trim();
          final back = (cardMap['back'] as String?)?.trim();
          if (front == null || front.isEmpty || back == null || back.isEmpty) continue;

          final reps = (cardMap['reps'] as num?)?.toInt() ?? 0;
          final interval = (cardMap['interval'] as num?)?.toDouble() ?? 0.0;
          final ease = (cardMap['ease'] as num?)?.toDouble() ?? 2.5;
          final importedStability = (cardMap['stability'] as num?)?.toDouble();
          final importedDifficulty = (cardMap['difficulty'] as num?)?.toDouble();
          final importedLapses = (cardMap['lapses'] as num?)?.toInt();
          final dueDateStr = cardMap['dueDate'] as String?;
          final dueDate = dueDateStr != null ? (DateTime.tryParse(dueDateStr) ?? DateTime.now()) : DateTime.now();
          final lastReviewedStr = cardMap['lastReviewed'] as String?;
          final lastReviewed = lastReviewedStr != null ? DateTime.tryParse(lastReviewedStr) : null;
          final importedFails = (cardMap['failTimestamps'] as List?)
                  ?.whereType<num>()
                  .map((e) => e.toInt())
                  .toList() ??
              const <int>[];

          final existingCard = existingByFront[front];
          if (existingCard == null) {
            final newCard = Flashcard()
              ..front = front
              ..back = back
              ..reps = reps
              ..interval = interval
              ..ease = ease
              ..dueDate = dueDate
              ..lastReviewed = lastReviewed
              ..failTimestamps = (List<int>.from(importedFails)..sort());
            if (wasLegacyMinutes && importedStability == null) {
              FsrsService.migrateLegacyMinutesCard(newCard);
            } else {
              if (importedStability != null && importedStability > 0) {
                newCard.stability = importedStability;
              }
              if (importedDifficulty != null) {
                newCard.difficulty = importedDifficulty.clamp(1.0, 10.0);
              }
              if (importedLapses != null && importedLapses >= 0) {
                newCard.lapses = importedLapses;
              }
              if (newCard.reps > 0 && !newCard.hasFsrsState) {
                FsrsService.initializeFsrsFromLegacyLongTerm(newCard);
              }
            }
            cardsToAdd.add(newCard);
            existingByFront[front] = newCard;
            if (importedFails.isNotEmpty || newCard.hasFsrsState) statsChanged = true;
            cardsAdded++;
          } else {
            bool shouldUpdate = false;
            if (reps > existingCard.reps) {
              shouldUpdate = true;
            } else if (lastReviewed != null &&
                (existingCard.lastReviewed == null ||
                    lastReviewed.isAfter(existingCard.lastReviewed!))) {
              shouldUpdate = true;
            }

            // Fusionner failTimestamps par union d'ensembles même si reps n'a pas changé
            if (importedFails.isNotEmpty) {
              final cutoff = DateTime.now()
                  .toUtc()
                  .subtract(const Duration(days: 30))
                  .millisecondsSinceEpoch;
              final union = <int>{
                ...existingCard.failTimestamps,
                ...importedFails,
              }.where((ts) => ts >= cutoff).toList()
                ..sort();
              if (union.length != existingCard.failTimestamps.length) {
                existingCard.failTimestamps = union;
                _syncCardStatsToMemory(existingCard, deckName: targetDeck.name);
                statsChanged = true;
              }
            }

            if (shouldUpdate) {
              existingCard.back = back;
              existingCard.reps = reps;
              existingCard.interval = interval;
              existingCard.ease = ease;
              existingCard.dueDate = dueDate;
              existingCard.lastReviewed = lastReviewed;
              if (wasLegacyMinutes && importedStability == null) {
                FsrsService.migrateLegacyMinutesCard(existingCard);
              } else {
                if (importedStability != null && importedStability > 0) {
                  existingCard.stability = importedStability;
                }
                if (importedDifficulty != null) {
                  existingCard.difficulty = importedDifficulty.clamp(1.0, 10.0);
                }
                if (importedLapses != null && importedLapses >= 0) {
                  existingCard.lapses = importedLapses;
                }
                if (existingCard.reps > 0 && !existingCard.hasFsrsState) {
                  FsrsService.initializeFsrsFromLegacyLongTerm(existingCard);
                }
              }
              cardsToSave.add(existingCard);
              cardsUpdated++;
            }
          }
        }

        if (cardsToAdd.isNotEmpty) {
          await addCardsToDeck(cardsToAdd, targetDeck);
        }
        if (cardsToSave.isNotEmpty) {
          await saveCards(cardsToSave);
        } else if (statsChanged) {
          await _saveCardStatsSidecar();
        }
      }
    }

    _enqueueMirrorBackup();
    return {
      'decksAdded': decksAdded,
      'cardsAdded': cardsAdded,
      'cardsUpdated': cardsUpdated,
    };
  }

  Future<void> _mergeAndSaveDailyStatsOnDisk(
    String path,
    Map<String, dynamic> incomingData,
  ) async {
    try {
      final target = File('$path/daily_stats.json');
      final Map<String, DailyStatsEntry> merged = {};
      int bestTA = (incomingData['allTimeBestTimeAttackScore'] as num?)?.toInt() ?? 0;

      if (await target.exists()) {
        try {
          final existingJson = jsonDecode(await target.readAsString());
          if (existingJson is Map<String, dynamic>) {
            final existingBest =
                (existingJson['allTimeBestTimeAttackScore'] as num?)?.toInt() ?? 0;
            if (existingBest > bestTA) bestTA = existingBest;
            final rawExisting = existingJson.containsKey('entries')
                ? existingJson['entries']
                : existingJson;
            if (rawExisting is Map) {
              for (final kv in rawExisting.entries) {
                if (kv.value is Map) {
                  final k = kv.key.toString();
                  merged[k] = DailyStatsEntry.fromJson(
                    Map<String, dynamic>.from(kv.value as Map),
                    fallbackKey: k,
                  );
                }
              }
            }
          }
        } catch (_) {}
      }

      final rawIncoming = incomingData.containsKey('entries')
          ? incomingData['entries']
          : incomingData;
      if (rawIncoming is Map) {
        for (final kv in rawIncoming.entries) {
          if (kv.value is Map) {
            final k = kv.key.toString();
            final entry = DailyStatsEntry.fromJson(
              Map<String, dynamic>.from(kv.value as Map),
              fallbackKey: k,
            );
            merged[k] = merged.containsKey(k) ? merged[k]!.mergeWith(entry) : entry;
            if (entry.bestTimeAttackScore > bestTA) {
              bestTA = entry.bestTimeAttackScore;
            }
          }
        }
      }

      final out = {
        'allTimeBestTimeAttackScore': bestTA,
        'entries': {for (final e in merged.entries) e.key: e.value.toJson()},
      };
      final tmp = File('$path/daily_stats.json.tmp');
      await tmp.writeAsString(jsonEncode(out), flush: true);
      await tmp.rename(target.path);
    } catch (_) {}
  }
}
