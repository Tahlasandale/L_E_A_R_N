import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/daily_stats.dart';

/// Provider gérant les statistiques quotidiennes, quotas journaliers,
/// heatmap d'activité style GitHub, Boss vaincus et record Time Attack.
class StatsProvider with ChangeNotifier {
  final String? customDirectoryPath;
  final bool enablePersistence;

  StatsProvider({
    this.customDirectoryPath,
    this.enablePersistence = true,
  });

  final Map<String, DailyStatsEntry> _entries = {};
  int _allTimeBestTimeAttackScore = 0;
  int _allTimeBestQcmStreak = 0;

  Map<String, DailyStatsEntry> get entries => Map.unmodifiable(_entries);
  int get allTimeBestTimeAttackScore => _allTimeBestTimeAttackScore;
  int get allTimeBestQcmStreak => _allTimeBestQcmStreak;

  Future<String?> _resolveDirPath() async {
    if (!enablePersistence) return null;
    if (customDirectoryPath != null) return customDirectoryPath;
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return dir.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    final path = await _resolveDirPath();
    if (path == null) return;
    try {
      final file = File('$path/daily_stats.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is Map<String, dynamic>) {
            await importJson(data, save: false, notify: false);
          }
        }
      }
    } catch (e) {
      debugPrint('StatsProvider init error: $e');
    }
    notifyListeners();
  }

  DailyStatsEntry getStatsForDate(DateTime date) {
    final key = DailyStatsEntry.formatDateKey(date);
    return _entries[key] ?? DailyStatsEntry(dateKey: key);
  }

  DailyStatsEntry get todayStats => getStatsForDate(DateTime.now());
  int get todayReviewedCount => todayStats.reviewedCount;
  int get todayNewCardsCount => todayStats.newCardsCount;
  bool get todayBossCompleted => todayStats.bossCompleted;

  int get totalBossDefeated =>
      _entries.values.where((e) => e.bossCompleted).length;

  int get totalReviewsAllTime =>
      _entries.values.fold(0, (sum, e) => sum + e.reviewedCount);

  double last7DaysAccuracyFor([DateTime? nowOverride]) {
    final now = nowOverride ?? DateTime.now();
    int total = 0;
    int success = 0;
    for (int i = 0; i < 7; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final entry = getStatsForDate(day);
      total += entry.againCount + entry.hardCount + entry.goodCount + entry.easyCount;
      success += entry.hardCount + entry.goodCount + entry.easyCount;
    }
    return total == 0 ? 0.0 : success / total;
  }

  double get last7DaysAccuracy => last7DaysAccuracyFor();

  /// Génère une grille continue alignée sur `weeks` semaines (Lundi -> Dimanche),
  /// incluant toujours la semaine courante.
  List<DailyStatsEntry> getHeatmapEntries({int weeks = 14, DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Trouver le dimanche de la semaine courante (weekday: 1=Lun .. 7=Dim)
    final daysUntilSunday = 7 - today.weekday;
    final endSunday = today.add(Duration(days: daysUntilSunday));
    final totalDays = weeks * 7;
    final startMonday = endSunday.subtract(Duration(days: totalDays - 1));

    final List<DailyStatsEntry> result = [];
    for (int i = 0; i < totalDays; i++) {
      final d = startMonday.add(Duration(days: i));
      result.add(getStatsForDate(d));
    }
    return result;
  }

  DailyStatsEntry _ensureEntry(DateTime date) {
    final key = DailyStatsEntry.formatDateKey(date);
    return _entries.putIfAbsent(key, () => DailyStatsEntry(dateKey: key));
  }

  Future<void> recordReview({
    required int rating,
    required bool wasNewCard,
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final entry = _ensureEntry(now);
    entry.reviewedCount++;
    if (wasNewCard) {
      entry.newCardsCount++;
    }
    switch (rating) {
      case 1:
        entry.againCount++;
        break;
      case 2:
        entry.hardCount++;
        break;
      case 3:
        entry.goodCount++;
        break;
      case 4:
        entry.easyCount++;
        break;
    }
    notifyListeners();
    await _save();
  }

  Future<void> recordBossVictory({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    final entry = _ensureEntry(now);
    entry.bossCompleted = true;
    notifyListeners();
    await _save();
  }

  /// Enregistre un score Time Attack ; retourne `true` s'il bat le record absolu.
  Future<bool> recordTimeAttackScore(int score, {DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    final entry = _ensureEntry(now);
    if (score > entry.bestTimeAttackScore) {
      entry.bestTimeAttackScore = score;
    }
    final isNewRecord = score > _allTimeBestTimeAttackScore && score > 0;
    if (score > _allTimeBestTimeAttackScore) {
      _allTimeBestTimeAttackScore = score;
    }
    notifyListeners();
    await _save();
    return isNewRecord;
  }

  /// Enregistre une série de bonnes réponses en mode QCM ; retourne `true` si record personnel battu.
  Future<bool> recordQcmStreak(int streak, {DateTime? nowOverride}) async {
    if (streak <= 0) return false;
    final now = nowOverride ?? DateTime.now();
    final entry = _ensureEntry(now);
    bool changed = false;
    if (streak > entry.bestQcmStreak) {
      entry.bestQcmStreak = streak;
      changed = true;
    }
    final isNewRecord = streak > _allTimeBestQcmStreak;
    if (isNewRecord) {
      _allTimeBestQcmStreak = streak;
      changed = true;
    }
    if (changed) {
      notifyListeners();
      await _save();
    }
    return isNewRecord;
  }

  /// Ajoute du temps actif (en secondes) sur la journée en cours (ou `nowOverride`).
  Future<void> addTimeSpentSeconds(int seconds, {DateTime? nowOverride}) async {
    if (seconds <= 0) return;
    final now = nowOverride ?? DateTime.now();
    final entry = _ensureEntry(now);
    entry.timeSpentSeconds += seconds;
    notifyListeners();
    await _save();
  }

  /// Entrées calendaires des `days` derniers jours (du plus ancien au plus récent, inclus aujourd'hui).
  List<DailyStatsEntry> getLastNDaysEntries(int days, {DateTime? nowOverride}) {
    if (days <= 0) return const [];
    final now = nowOverride ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final List<DailyStatsEntry> result = [];
    for (int i = days - 1; i >= 0; i--) {
      final d = DateTime(today.year, today.month, today.day - i);
      result.add(getStatsForDate(d));
    }
    return result;
  }

  /// Total des secondes passées dans l'application sur les 7 derniers jours.
  int last7DaysTotalTimeSeconds([DateTime? nowOverride]) {
    return getLastNDaysEntries(7, nowOverride: nowOverride)
        .fold(0, (sum, e) => sum + e.timeSpentSeconds);
  }

  /// Temps moyen quotidien (en secondes) sur les 7 derniers jours.
  int last7DaysAverageTimeSeconds([DateTime? nowOverride]) {
    return (last7DaysTotalTimeSeconds(nowOverride) / 7).round();
  }

  /// Formate une durée en secondes de manière compacte (`45s`, `12m`, `1h05`).
  static String formatDuration(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    if (s < 60) return '${s}s';
    final totalMin = s ~/ 60;
    if (totalMin < 60) return '${totalMin}m';
    final hours = totalMin ~/ 60;
    final remMin = totalMin % 60;
    return '${hours}h${remMin.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() {
    final entriesMap = <String, dynamic>{};
    for (final e in _entries.entries) {
      entriesMap[e.key] = e.value.toJson();
    }
    return {
      'allTimeBestTimeAttackScore': _allTimeBestTimeAttackScore,
      'allTimeBestQcmStreak': _allTimeBestQcmStreak,
      'entries': entriesMap,
    };
  }

  /// Fusionne des statistiques importées sans jamais perdre de données existantes.
  Future<void> importJson(
    Map<String, dynamic> data, {
    bool save = true,
    bool notify = true,
  }) async {
    final importedBestTA = (data['allTimeBestTimeAttackScore'] as num?)?.toInt() ?? 0;
    _allTimeBestTimeAttackScore = max(_allTimeBestTimeAttackScore, importedBestTA);
    final importedBestQcm = (data['allTimeBestQcmStreak'] as num?)?.toInt() ?? 0;
    _allTimeBestQcmStreak = max(_allTimeBestQcmStreak, importedBestQcm);

    // Support format {'entries': {...}} OU map plate {'2026-11-30': {...}}
    final dynamic rawEntries = data.containsKey('entries') ? data['entries'] : data;
    if (rawEntries is Map) {
      for (final kv in rawEntries.entries) {
        final key = kv.key.toString();
        if (key == 'allTimeBestTimeAttackScore' ||
            key == 'allTimeBestQcmStreak' ||
            kv.value is! Map) {
          continue;
        }
        final mapVal = Map<String, dynamic>.from(kv.value as Map);
        final incoming = DailyStatsEntry.fromJson(mapVal, fallbackKey: key);
        if (_entries.containsKey(key)) {
          _entries[key] = _entries[key]!.mergeWith(incoming);
        } else {
          _entries[key] = incoming;
        }
        _allTimeBestTimeAttackScore = max(
          _allTimeBestTimeAttackScore,
          incoming.bestTimeAttackScore,
        );
        _allTimeBestQcmStreak = max(
          _allTimeBestQcmStreak,
          incoming.bestQcmStreak,
        );
      }
    }

    if (notify) {
      notifyListeners();
    }
    if (save) {
      await _save();
    }
  }

  Future<void> _save() async {
    final path = await _resolveDirPath();
    if (path == null) return;
    try {
      final tmpFile = File('$path/daily_stats.json.tmp');
      final targetFile = File('$path/daily_stats.json');
      await tmpFile.writeAsString(jsonEncode(toJson()), flush: true);
      await tmpFile.rename(targetFile.path);
    } catch (e) {
      debugPrint('StatsProvider save error: $e');
    }
  }
}
