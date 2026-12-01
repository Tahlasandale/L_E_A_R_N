import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/review_item.dart';
import '../models/review_log.dart';
import '../models/swipe_mapping.dart';
import '../services/fsrs_optimizer_service.dart';
import '../services/fsrs_service.dart';

class SettingsProvider with ChangeNotifier {
  final String? customDirectoryPath;
  final bool enablePersistence;

  SettingsProvider({
    this.customDirectoryPath,
    this.enablePersistence = true,
  });

  double _desiredRetention = 0.90; // Valeur par défaut standard FSRS (90%)
  double _qcmGoodAnswerDuration = 1.0; // Durée d'affichage de la bonne réponse en secondes
  int _dailyNewCardsLimit = 20; // Limite par défaut : 20 nouvelles cartes / jour (0 = illimité)
  int _dailyReviewCardsLimit = 50; // Limite par défaut : 50 révisions / jour (0 = illimité)
  int _bestTimeAttackScore = 0;
  CardDirectionMode _cardDirectionMode = CardDirectionMode.normal;
  int _maxIntervalDays = 365; // Plafond d'intervalle FSRS en jours (30..3650)
  SwipeMapping _swipeMapping = SwipeMapping.defaults;
  List<double> _fsrsWeights = List<double>.from(FsrsService.defaultWeights);
  bool _autoOptimizeFsrs = true;
  String? _lastAutoOptimizeSundayKey;
  FsrsOptimizationReport? _lastOptimizationReport;

  double get desiredRetention => _desiredRetention;
  int get desiredRetentionPercent => (_desiredRetention * 100).round();
  double get qcmGoodAnswerDuration => _qcmGoodAnswerDuration;
  int get dailyNewCardsLimit => _dailyNewCardsLimit;
  int get dailyReviewCardsLimit => _dailyReviewCardsLimit;
  int get bestTimeAttackScore => _bestTimeAttackScore;
  CardDirectionMode get cardDirectionMode => _cardDirectionMode;
  int get maxIntervalDays => _maxIntervalDays;
  SwipeMapping get swipeMapping => _swipeMapping;
  List<double> get fsrsWeights => List<double>.unmodifiable(_fsrsWeights);
  bool get hasCustomFsrsWeights {
    for (int i = 0; i < 17; i++) {
      if ((_fsrsWeights[i] - FsrsService.defaultWeights[i]).abs() > 1e-4) {
        return true;
      }
    }
    return false;
  }
  bool get autoOptimizeFsrs => _autoOptimizeFsrs;
  String? get lastAutoOptimizeSundayKey => _lastAutoOptimizeSundayKey;
  FsrsOptimizationReport? get lastOptimizationReport => _lastOptimizationReport;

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

  /// Charge les réglages sauvegardés
  Future<void> init() async {
    final path = await _resolveDirPath();
    if (path == null) return;
    try {
      final file = File('$path/app_settings.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final data = jsonDecode(content) as Map<String, dynamic>;
        await importJson(data, save: false);
      }
    } catch (_) {}
  }

  Map<String, dynamic> toJson() {
    return {
      'desiredRetention': _desiredRetention,
      'qcmGoodAnswerDuration': _qcmGoodAnswerDuration,
      'dailyNewCardsLimit': _dailyNewCardsLimit,
      'dailyReviewCardsLimit': _dailyReviewCardsLimit,
      'bestTimeAttackScore': _bestTimeAttackScore,
      'cardDirectionMode': _cardDirectionMode.storageName,
      'maxIntervalDays': _maxIntervalDays,
      'swipeMapping': _swipeMapping.toJson(),
      'fsrsWeights': _fsrsWeights,
      'autoOptimizeFsrs': _autoOptimizeFsrs,
      if (_lastAutoOptimizeSundayKey != null)
        'lastAutoOptimizeSundayKey': _lastAutoOptimizeSundayKey,
      if (_lastOptimizationReport != null)
        'lastOptimizationReport': _lastOptimizationReport!.toJson(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }

  Future<void> importJson(Map<String, dynamic> data, {bool save = true}) async {
    if (data.containsKey('desiredRetention') && data['desiredRetention'] is num) {
      final val = (data['desiredRetention'] as num).toDouble();
      if (val >= 0.70 && val <= 0.98) {
        _desiredRetention = double.parse(val.toStringAsFixed(2));
      }
    }
    if (data.containsKey('qcmGoodAnswerDuration') && data['qcmGoodAnswerDuration'] is num) {
      final val = (data['qcmGoodAnswerDuration'] as num).toDouble();
      if (val >= 0.5 && val <= 5.0) {
        _qcmGoodAnswerDuration = double.parse(val.toStringAsFixed(1));
      }
    }
    if (data.containsKey('dailyNewCardsLimit') && data['dailyNewCardsLimit'] is num) {
      final val = (data['dailyNewCardsLimit'] as num).toInt();
      _dailyNewCardsLimit = val <= 0 ? 0 : val.clamp(5, 200);
    }
    if (data.containsKey('dailyReviewCardsLimit') && data['dailyReviewCardsLimit'] is num) {
      final val = (data['dailyReviewCardsLimit'] as num).toInt();
      _dailyReviewCardsLimit = val <= 0 ? 0 : val.clamp(5, 500);
    }
    if (data.containsKey('bestTimeAttackScore') && data['bestTimeAttackScore'] is num) {
      final val = (data['bestTimeAttackScore'] as num).toInt();
      if (val > _bestTimeAttackScore) {
        _bestTimeAttackScore = val;
      }
    }
    if (data.containsKey('cardDirectionMode') && data['cardDirectionMode'] is String) {
      _cardDirectionMode = CardDirectionModeX.fromStorageName(data['cardDirectionMode'] as String);
    }
    if (data.containsKey('maxIntervalDays') && data['maxIntervalDays'] is num) {
      _maxIntervalDays = (data['maxIntervalDays'] as num).toInt().clamp(30, 3650);
    }
    if (data.containsKey('swipeMapping') && data['swipeMapping'] is Map) {
      _swipeMapping = SwipeMapping.fromJson(data['swipeMapping']);
    }
    if (data.containsKey('fsrsWeights') && data['fsrsWeights'] is List) {
      final raw = (data['fsrsWeights'] as List)
          .whereType<num>()
          .map((e) => e.toDouble())
          .toList();
      _fsrsWeights = List<double>.from(FsrsService.normalizeWeights(raw));
    }
    if (data.containsKey('autoOptimizeFsrs') && data['autoOptimizeFsrs'] is bool) {
      _autoOptimizeFsrs = data['autoOptimizeFsrs'] as bool;
    }
    if (data.containsKey('lastAutoOptimizeSundayKey') &&
        data['lastAutoOptimizeSundayKey'] is String) {
      _lastAutoOptimizeSundayKey = data['lastAutoOptimizeSundayKey'] as String;
    }
    if (data.containsKey('lastOptimizationReport') &&
        data['lastOptimizationReport'] is Map) {
      _lastOptimizationReport =
          FsrsOptimizationReport.fromJson(data['lastOptimizationReport']);
    }

    notifyListeners();
    if (save) {
      await _saveSettings();
    }
  }

  /// Met à jour le taux de rétention cible (entre 70% et 98%)
  Future<void> setDesiredRetention(double value) async {
    final clamped = value.clamp(0.70, 0.98);
    _desiredRetention = double.parse(clamped.toStringAsFixed(2));
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la durée d'affichage de la bonne réponse en QCM (entre 0.5s et 5.0s)
  Future<void> setQcmGoodAnswerDuration(double duration) async {
    final clamped = duration.clamp(0.5, 5.0);
    _qcmGoodAnswerDuration = double.parse(clamped.toStringAsFixed(1));
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la limite quotidienne de nouvelles cartes (0 = illimité, sinon 5..200)
  Future<void> setDailyNewCardsLimit(int limit) async {
    _dailyNewCardsLimit = limit <= 0 ? 0 : limit.clamp(5, 200);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la limite quotidienne de révisions totales (0 = illimité, sinon 5..500)
  Future<void> setDailyReviewCardsLimit(int limit) async {
    _dailyReviewCardsLimit = limit <= 0 ? 0 : limit.clamp(5, 500);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le record Time Attack s'il est battu
  Future<void> updateBestTimeAttackScore(int score) async {
    if (score <= _bestTimeAttackScore) return;
    _bestTimeAttackScore = score;
    notifyListeners();
    await _saveSettings();
  }

  /// Définit le sens d'affichage des cartes (Normal / Inversé / Aléatoire)
  Future<void> setCardDirectionMode(CardDirectionMode mode) async {
    if (_cardDirectionMode == mode) return;
    _cardDirectionMode = mode;
    notifyListeners();
    await _saveSettings();
  }

  /// Fait cycler le sens d'affichage des cartes
  Future<CardDirectionMode> cycleCardDirectionMode() async {
    final next = _cardDirectionMode.next;
    await setCardDirectionMode(next);
    return next;
  }

  /// Met à jour l'intervalle maximal FSRS en jours (30 .. 3650)
  Future<void> setMaxIntervalDays(int days) async {
    _maxIntervalDays = days.clamp(30, 3650);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la configuration complète des gestes de swipe
  Future<void> setSwipeMapping(SwipeMapping mapping) async {
    if (_swipeMapping == mapping) return;
    _swipeMapping = mapping;
    notifyListeners();
    await _saveSettings();
  }

  /// Assigne une note à une direction de swipe (avec échange automatique en cas de collision)
  Future<void> assignSwipeDirection(SwipeDirection dir, int rating) async {
    await setSwipeMapping(_swipeMapping.assign(dir, rating));
  }

  /// Réinitialise les gestes de swipe aux valeurs par défaut (v1.3.0)
  Future<void> resetSwipeMapping() async {
    await setSwipeMapping(SwipeMapping.defaults);
  }

  /// Active ou désactive l'auto-optimisation FSRS automatique du dimanche
  Future<void> setAutoOptimizeFsrs(bool enabled) async {
    if (_autoOptimizeFsrs == enabled) return;
    _autoOptimizeFsrs = enabled;
    notifyListeners();
    await _saveSettings();
  }

  /// Enregistre le rapport d'optimisation et applique les nouveaux poids si Log-Loss améliorée
  Future<void> applyOptimizationReport(
    FsrsOptimizationReport report, {
    String? sundayKey,
  }) async {
    if (report.improved && report.weights.length == 17) {
      _fsrsWeights = List<double>.from(FsrsService.normalizeWeights(report.weights));
    }
    _lastOptimizationReport = report;
    if (sundayKey != null) {
      _lastAutoOptimizeSundayKey = sundayKey;
    }
    notifyListeners();
    await _saveSettings();
  }

  /// Réinitialise les 17 poids FSRS-4.5 aux valeurs standards par défaut
  Future<void> resetFsrsWeights() async {
    _fsrsWeights = List<double>.from(FsrsService.defaultWeights);
    _lastOptimizationReport = null;
    notifyListeners();
    await _saveSettings();
  }

  /// Retourne la clé `YYYY-MM-DD` du dimanche le plus récent pour une date locale donnée.
  static String sundayKeyForDate(DateTime date) {
    final today = DateTime(date.year, date.month, date.day);
    final daysSinceSunday = today.weekday % 7; // Dimanche=7 -> 0, Lundi=1 -> 1...
    final sunday = DateTime(today.year, today.month, today.day - daysSinceSunday);
    final y = sunday.year.toString().padLeft(4, '0');
    final m = sunday.month.toString().padLeft(2, '0');
    final d = sunday.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Détermine si l'auto-optimisation du dimanche doit s'exécuter maintenant
  /// (soit le dimanche, soit en rattrapage à la prochaine réouverture si un dimanche a été manqué).
  bool shouldRunSundayAutoOptimization({
    DateTime? now,
    required int totalReviews,
    required int multiDayTransitions,
    DateTime? firstReviewLogDate,
  }) {
    if (!_autoOptimizeFsrs) return false;
    if (totalReviews < FsrsOptimizerService.minTotalReviews ||
        multiDayTransitions < FsrsOptimizerService.minMultiDayTransitions) {
      return false;
    }

    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final targetSundayKey = sundayKeyForDate(today);

    if (_lastAutoOptimizeSundayKey != null) {
      return targetSundayKey.compareTo(_lastAutoOptimizeSundayKey!) > 0;
    }

    // Premier run : déclenche si aujourd'hui est dimanche, OU si le 1er log est antérieur au dimanche le plus récent (rattrapage)
    if (today.weekday == DateTime.sunday) return true;
    if (firstReviewLogDate == null) return false;

    final daysSinceSunday = today.weekday % 7;
    final mostRecentSunday = DateTime(today.year, today.month, today.day - daysSinceSunday);
    final firstDay = DateTime(
      firstReviewLogDate.year,
      firstReviewLogDate.month,
      firstReviewLogDate.day,
    );
    return firstDay.isBefore(mostRecentSunday);
  }

  Future<void> _saveSettings() async {
    final path = await _resolveDirPath();
    if (path == null) return;
    try {
      final tmpFile = File('$path/app_settings.json.tmp');
      final file = File('$path/app_settings.json');
      await tmpFile.writeAsString(jsonEncode(toJson()), flush: true);
      await tmpFile.rename(file.path);
    } catch (_) {}
  }
}
