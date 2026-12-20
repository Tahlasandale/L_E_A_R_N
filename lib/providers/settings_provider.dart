import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../models/review_item.dart';
import '../models/review_log.dart';
import '../models/swipe_mapping.dart';
import '../services/fsrs_optimizer_service.dart';
import '../services/fsrs_service.dart';

enum DashboardStatType {
  unseenCards,
  dueCards,
  streak,
  totalCards,
  knownCards,
  retentionRate,
  todayReviewed,
  todayTime,
  bestQcmStreak,
}

extension DashboardStatTypeX on DashboardStatType {
  String get storageName => name;

  String get emoji => switch (this) {
        DashboardStatType.unseenCards => '🆕',
        DashboardStatType.dueCards => '🎯',
        DashboardStatType.streak => '🔥',
        DashboardStatType.totalCards => '📚',
        DashboardStatType.knownCards => '✅',
        DashboardStatType.retentionRate => '✨',
        DashboardStatType.todayReviewed => '📝',
        DashboardStatType.todayTime => '⏱️',
        DashboardStatType.bestQcmStreak => '🏅',
      };

  String get label => switch (this) {
        DashboardStatType.unseenCards => 'Jamais vues',
        DashboardStatType.dueCards => 'À réviser',
        DashboardStatType.streak => 'Série (jours)',
        DashboardStatType.totalCards => 'Total cartes',
        DashboardStatType.knownCards => 'Cartes sues',
        DashboardStatType.retentionRate => '% Retenu',
        DashboardStatType.todayReviewed => 'Révisions auj.',
        DashboardStatType.todayTime => 'Temps auj.',
        DashboardStatType.bestQcmStreak => 'Record QCM',
      };

  String get shortLabel => switch (this) {
        DashboardStatType.unseenCards => 'Jamais vues',
        DashboardStatType.dueCards => 'À réviser',
        DashboardStatType.streak => 'Série',
        DashboardStatType.totalCards => 'Total cartes',
        DashboardStatType.knownCards => 'Sues',
        DashboardStatType.retentionRate => 'Retenu',
        DashboardStatType.todayReviewed => 'Auj.',
        DashboardStatType.todayTime => 'Temps auj.',
        DashboardStatType.bestQcmStreak => 'Série QCM',
      };

  static DashboardStatType fromStorageName(String? raw) {
    for (final t in DashboardStatType.values) {
      if (t.name == raw) return t;
    }
    return DashboardStatType.unseenCards;
  }
}

enum ScreenOrientationMode {
  auto,
  portraitUp,
  portraitAny,
  landscapeLeft,
  landscapeRight,
  landscapeBoth,
}

extension ScreenOrientationModeX on ScreenOrientationMode {
  String get storageName => name;

  String get label => switch (this) {
        ScreenOrientationMode.auto => 'Libre (Auto)',
        ScreenOrientationMode.portraitUp => 'Portrait ↑',
        ScreenOrientationMode.portraitAny => 'Portrait ↕',
        ScreenOrientationMode.landscapeLeft => 'Paysage ←',
        ScreenOrientationMode.landscapeRight => 'Paysage →',
        ScreenOrientationMode.landscapeBoth => 'Paysage ↔',
      };

  List<DeviceOrientation> get deviceOrientations => switch (this) {
        ScreenOrientationMode.auto => const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
        ScreenOrientationMode.portraitUp => const [
            DeviceOrientation.portraitUp,
          ],
        ScreenOrientationMode.portraitAny => const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ],
        ScreenOrientationMode.landscapeLeft => const [
            DeviceOrientation.landscapeLeft,
          ],
        ScreenOrientationMode.landscapeRight => const [
            DeviceOrientation.landscapeRight,
          ],
        ScreenOrientationMode.landscapeBoth => const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
      };

  static ScreenOrientationMode fromStorageName(String? raw) {
    for (final m in ScreenOrientationMode.values) {
      if (m.name == raw) return m;
    }
    return ScreenOrientationMode.auto;
  }
}

enum TimeAttackWrongAnswerMode {
  nextCard,
  retryUntilCorrect,
}

extension TimeAttackWrongAnswerModeX on TimeAttackWrongAnswerMode {
  String get storageName => name;

  String get label => switch (this) {
        TimeAttackWrongAnswerMode.nextCard => 'Carte suivante',
        TimeAttackWrongAnswerMode.retryUntilCorrect => 'Réessayer',
      };

  static TimeAttackWrongAnswerMode fromStorageName(String? raw) {
    for (final m in TimeAttackWrongAnswerMode.values) {
      if (m.name == raw) return m;
    }
    return TimeAttackWrongAnswerMode.nextCard;
  }
}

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
  int _bestQcmStreak = 0;
  CardDirectionMode _cardDirectionMode = CardDirectionMode.normal;
  int _maxIntervalDays = 365; // Plafond d'intervalle FSRS en jours (30..3650)
  SwipeMapping _swipeMapping = SwipeMapping.defaults;
  List<double> _fsrsWeights = List<double>.from(FsrsService.defaultWeights);
  bool _autoOptimizeFsrs = true;
  String? _lastAutoOptimizeSundayKey;
  FsrsOptimizationReport? _lastOptimizationReport;
  int _timeAttackInitialSeconds = 120; // Durée initiale Time Attack (30..300s)
  int _timeAttackBonusSeconds = 10; // Bonus par bonne réponse Time Attack (0..30s)
  TimeAttackWrongAnswerMode _timeAttackWrongAnswerMode =
      TimeAttackWrongAnswerMode.nextCard;
  int _minCardsForStreak = 1; // Cartes minimales vues/jour pour valider la streak (1..50)
  int _dailyMinNewCards = 0; // Minimum de nouvelles cartes prioritaires/jour (0..100)
  int _dashboardStatCount = 3; // Nombre de stats affichées sur l'Accueil (1..3)
  List<DashboardStatType> _dashboardStatSlots = [
    DashboardStatType.unseenCards,
    DashboardStatType.dueCards,
    DashboardStatType.streak,
  ];
  ScreenOrientationMode _screenOrientationMode = ScreenOrientationMode.auto;

  double get desiredRetention => _desiredRetention;
  int get desiredRetentionPercent => (_desiredRetention * 100).round();
  double get qcmGoodAnswerDuration => _qcmGoodAnswerDuration;
  int get dailyNewCardsLimit => _dailyNewCardsLimit;
  int get dailyReviewCardsLimit => _dailyReviewCardsLimit;
  int get bestTimeAttackScore => _bestTimeAttackScore;
  int get bestQcmStreak => _bestQcmStreak;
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
  int get timeAttackInitialSeconds => _timeAttackInitialSeconds;
  int get timeAttackBonusSeconds => _timeAttackBonusSeconds;
  TimeAttackWrongAnswerMode get timeAttackWrongAnswerMode =>
      _timeAttackWrongAnswerMode;
  int get minCardsForStreak => _minCardsForStreak;
  int get dailyMinNewCards => _dailyMinNewCards;
  int get dashboardStatCount => _dashboardStatCount;
  List<DashboardStatType> get dashboardStatSlots =>
      List<DashboardStatType>.unmodifiable(_dashboardStatSlots);
  ScreenOrientationMode get screenOrientationMode => _screenOrientationMode;
  bool get isOrientationLocked =>
      _screenOrientationMode != ScreenOrientationMode.auto;

  String formatTimeAttackInitialLabel() {
    final s = _timeAttackInitialSeconds;
    if (s % 60 == 0) {
      return '${s ~/ 60} min';
    }
    if (s > 60) {
      final m = s ~/ 60;
      final rem = (s % 60).toString().padLeft(2, '0');
      return '${m}m$rem';
    }
    return '${s}s';
  }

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
      'bestQcmStreak': _bestQcmStreak,
      'cardDirectionMode': _cardDirectionMode.storageName,
      'maxIntervalDays': _maxIntervalDays,
      'swipeMapping': _swipeMapping.toJson(),
      'fsrsWeights': _fsrsWeights,
      'autoOptimizeFsrs': _autoOptimizeFsrs,
      'timeAttackInitialSeconds': _timeAttackInitialSeconds,
      'timeAttackBonusSeconds': _timeAttackBonusSeconds,
      'timeAttackWrongAnswerMode': _timeAttackWrongAnswerMode.storageName,
      'minCardsForStreak': _minCardsForStreak,
      'dailyMinNewCards': _dailyMinNewCards,
      'dashboardStatCount': _dashboardStatCount,
      'dashboardStatSlots':
          _dashboardStatSlots.map((s) => s.storageName).toList(),
      'screenOrientationMode': _screenOrientationMode.storageName,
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
    if (data.containsKey('bestQcmStreak') && data['bestQcmStreak'] is num) {
      final val = (data['bestQcmStreak'] as num).toInt();
      if (val > _bestQcmStreak) {
        _bestQcmStreak = val;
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
    if (data.containsKey('timeAttackInitialSeconds') &&
        data['timeAttackInitialSeconds'] is num) {
      _timeAttackInitialSeconds =
          (data['timeAttackInitialSeconds'] as num).toInt().clamp(30, 300);
    }
    if (data.containsKey('timeAttackBonusSeconds') &&
        data['timeAttackBonusSeconds'] is num) {
      _timeAttackBonusSeconds =
          (data['timeAttackBonusSeconds'] as num).toInt().clamp(0, 30);
    }
    if (data.containsKey('timeAttackWrongAnswerMode') &&
        data['timeAttackWrongAnswerMode'] is String) {
      _timeAttackWrongAnswerMode = TimeAttackWrongAnswerModeX.fromStorageName(
          data['timeAttackWrongAnswerMode'] as String);
    }
    if (data.containsKey('minCardsForStreak') &&
        data['minCardsForStreak'] is num) {
      _minCardsForStreak =
          (data['minCardsForStreak'] as num).toInt().clamp(1, 50);
    }
    if (data.containsKey('dailyMinNewCards') &&
        data['dailyMinNewCards'] is num) {
      _dailyMinNewCards =
          (data['dailyMinNewCards'] as num).toInt().clamp(0, 100);
    }
    if (data.containsKey('dashboardStatCount') &&
        data['dashboardStatCount'] is num) {
      _dashboardStatCount =
          (data['dashboardStatCount'] as num).toInt().clamp(1, 3);
    }
    if (data.containsKey('dashboardStatSlots') &&
        data['dashboardStatSlots'] is List) {
      final raw = data['dashboardStatSlots'] as List;
      if (raw.length >= 3) {
        _dashboardStatSlots = [
          DashboardStatTypeX.fromStorageName(raw[0]?.toString()),
          DashboardStatTypeX.fromStorageName(raw[1]?.toString()),
          DashboardStatTypeX.fromStorageName(raw[2]?.toString()),
        ];
      }
    }
    if (data.containsKey('screenOrientationMode') &&
        data['screenOrientationMode'] is String) {
      _screenOrientationMode = ScreenOrientationModeX.fromStorageName(
        data['screenOrientationMode'] as String,
      );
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
    if (_dailyNewCardsLimit > 0 && _dailyMinNewCards > _dailyNewCardsLimit) {
      _dailyMinNewCards = _dailyNewCardsLimit;
    }
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la limite quotidienne de révisions totales (0 = illimité, sinon 5..500)
  Future<void> setDailyReviewCardsLimit(int limit) async {
    _dailyReviewCardsLimit = limit <= 0 ? 0 : limit.clamp(5, 500);
    if (_dailyReviewCardsLimit > 0 && _dailyMinNewCards > _dailyReviewCardsLimit) {
      _dailyMinNewCards = _dailyReviewCardsLimit;
    }
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le minimum quotidien de nouvelles cartes (0..100, cohérent avec les plafonds)
  Future<void> setDailyMinNewCards(int count) async {
    final clamped = count.clamp(0, 100);
    _dailyMinNewCards = clamped;
    if (_dailyNewCardsLimit > 0 && clamped > _dailyNewCardsLimit) {
      _dailyNewCardsLimit = clamped.clamp(5, 200);
    }
    if (_dailyReviewCardsLimit > 0 && clamped > _dailyReviewCardsLimit) {
      _dailyReviewCardsLimit = clamped.clamp(5, 500);
    }
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le seuil minimal de cartes vues/jour pour valider la streak (1..50)
  Future<void> setMinCardsForStreak(int count) async {
    _minCardsForStreak = count.clamp(1, 50);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la durée initiale du mode Time Attack (30..300 secondes)
  Future<void> setTimeAttackInitialSeconds(int seconds) async {
    _timeAttackInitialSeconds = seconds.clamp(30, 300);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le bonus par bonne réponse du mode Time Attack (0..30 secondes)
  Future<void> setTimeAttackBonusSeconds(int seconds) async {
    _timeAttackBonusSeconds = seconds.clamp(0, 30);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le comportement sur mauvaise réponse en Time Attack
  Future<void> setTimeAttackWrongAnswerMode(
      TimeAttackWrongAnswerMode mode) async {
    if (_timeAttackWrongAnswerMode == mode) return;
    _timeAttackWrongAnswerMode = mode;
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

  /// Met à jour le record de série en mode QCM s'il est battu
  Future<void> updateBestQcmStreak(int streak) async {
    if (streak <= _bestQcmStreak) return;
    _bestQcmStreak = streak;
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour le nombre de stats affichées sur la page d'accueil (1..3)
  Future<void> setDashboardStatCount(int count) async {
    _dashboardStatCount = count.clamp(1, 3);
    notifyListeners();
    await _saveSettings();
  }

  /// Met à jour la statistique affichée dans un des 3 slots de la page d'accueil
  Future<void> setDashboardStatSlot(int index, DashboardStatType type) async {
    if (index < 0 || index >= 3) return;
    _dashboardStatSlots = List<DashboardStatType>.from(_dashboardStatSlots)
      ..[index] = type;
    notifyListeners();
    await _saveSettings();
  }

  /// Applique l'orientation préférée au système (Android/iOS)
  Future<void> applyScreenOrientation() async {
    if (kIsWeb || !enablePersistence) return;
    await SystemChrome.setPreferredOrientations(
      _screenOrientationMode.deviceOrientations,
    );
  }

  /// Met à jour et applique le verrouillage d'orientation de l'écran
  Future<void> setScreenOrientationMode(ScreenOrientationMode mode) async {
    if (_screenOrientationMode == mode) return;
    _screenOrientationMode = mode;
    notifyListeners();
    await applyScreenOrientation();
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

  /// Désactive tous les gestes de swipe (mappés sur Aucun = 0)
  Future<void> disableAllSwipes() async {
    await setSwipeMapping(SwipeMapping.disabled);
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
