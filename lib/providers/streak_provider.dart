import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Provider gérant la série (Streak) de révisions quotidiennes.
/// Règle métier : la série se rompt uniquement si l'on saute 2 jours de suite (tolérance d'un jour sauté).
/// Tous les calculs calendaires utilisent `DateTime.utc(y, m, d)` pour éviter tout bug DST (23h/25h).
class StreakProvider with ChangeNotifier {
  final String? customDirectoryPath;
  final bool enablePersistence;

  StreakProvider({
    this.customDirectoryPath,
    this.enablePersistence = true,
  });

  int _currentStreak = 0;
  int _bestStreak = 0;
  DateTime? _lastReviewDate;
  bool _reviewedToday = false;
  bool _isAtRisk = false;

  int get currentStreak => _currentStreak;
  int get bestStreak => _bestStreak;
  DateTime? get lastReviewDate => _lastReviewDate;
  bool get reviewedToday => _reviewedToday;
  bool get isAtRisk => _isAtRisk;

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

  static DateTime _utcDay(DateTime dt) => DateTime.utc(dt.year, dt.month, dt.day);

  /// Nombre de jours écoulés depuis la dernière révision (null si aucune révision)
  int? daysSinceLastReview([DateTime? nowOverride]) {
    if (_lastReviewDate == null) return null;
    final now = nowOverride ?? DateTime.now();
    return _utcDay(now).difference(_utcDay(_lastReviewDate!)).inDays;
  }

  /// Initialise la streak depuis le stockage persistant
  Future<void> init({DateTime? nowOverride}) async {
    final path = await _resolveDirPath();
    if (path != null) {
      try {
        final file = File('$path/streak_data.json');
        if (await file.exists()) {
          final content = await file.readAsString();
          final data = jsonDecode(content) as Map<String, dynamic>;
          importJson(data, notify: false, nowOverride: nowOverride);
        }
      } catch (e) {
        debugPrint('StreakProvider init error: $e');
      }
    }
    checkStreakStatus(nowOverride: nowOverride);
  }

  /// Recalcule l'état de la streak par rapport à la date actuelle
  void checkStreakStatus({DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final today = _utcDay(now);

    if (_lastReviewDate == null) {
      _currentStreak = 0;
      _reviewedToday = false;
      _isAtRisk = false;
      notifyListeners();
      return;
    }

    final last = _utcDay(_lastReviewDate!);
    final diff = today.difference(last).inDays;
    bool streakWasReset = false;

    if (diff <= 0) {
      // Déjà révisé aujourd'hui (ou horloge reculée : ne jamais effacer la série !)
      _reviewedToday = true;
      _isAtRisk = false;
    } else if (diff == 1) {
      // Révisé hier : série active en attente de la révision d'aujourd'hui
      _reviewedToday = false;
      _isAtRisk = false;
    } else if (diff == 2) {
      // 1 jour sauté (hier) : la série n'est PAS encore rompue mais est en danger critique aujourd'hui !
      _reviewedToday = false;
      _isAtRisk = true;
    } else {
      // diff >= 3 : 2 jours consécutifs complets ou plus ont été sautés -> Série rompue
      streakWasReset = _currentStreak != 0;
      _currentStreak = 0;
      _reviewedToday = false;
      _isAtRisk = false;
    }

    notifyListeners();
    if (streakWasReset) {
      _saveData();
    }
  }

  /// Enregistre une révision effectuée aujourd'hui et valide la streak dès que `todayReviewedCount >= minCardsForStreak`.
  Future<void> recordReview({
    DateTime? nowOverride,
    int todayReviewedCount = 1,
    int minCardsForStreak = 1,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final today = _utcDay(now);
    final threshold = minCardsForStreak < 1 ? 1 : minCardsForStreak;

    if (_lastReviewDate != null) {
      final last = _utcDay(_lastReviewDate!);
      final diff = today.difference(last).inDays;
      if (diff <= 0) {
        // Journée déjà validée : ne jamais révoquer ni ré-incrémenter
        _reviewedToday = true;
        _isAtRisk = false;
        notifyListeners();
        return;
      }
    }

    if (todayReviewedCount < threshold) {
      // Seuil minimal quotidien non encore atteint : la journée reste en attente
      _reviewedToday = false;
      notifyListeners();
      return;
    }

    if (_lastReviewDate == null) {
      _currentStreak = 1;
    } else {
      final last = _utcDay(_lastReviewDate!);
      final diff = today.difference(last).inDays;

      if (diff == 1 || diff == 2) {
        // Hier ou avant-hier (1 jour sauté pardonné) : la série continue !
        _currentStreak += 1;
      } else {
        // diff >= 3 : au moins 2 jours sautés, nouvelle série
        _currentStreak = 1;
      }
    }

    _lastReviewDate = DateTime(now.year, now.month, now.day);
    _reviewedToday = true;
    _isAtRisk = false;

    if (_currentStreak > _bestStreak) {
      _bestStreak = _currentStreak;
    }

    notifyListeners();
    await _saveData();
  }

  /// Sauvegarde locale atomique
  Future<void> _saveData() async {
    final path = await _resolveDirPath();
    if (path == null) return;
    try {
      final tmpFile = File('$path/streak_data.json.tmp');
      final file = File('$path/streak_data.json');
      await tmpFile.writeAsString(jsonEncode(toJson()), flush: true);
      await tmpFile.rename(file.path);
    } catch (e) {
      debugPrint('StreakProvider save error: $e');
    }
  }

  /// Données sérialisées pour la sauvegarde universelle JSON
  Map<String, dynamic> toJson() {
    return {
      'currentStreak': _currentStreak,
      'bestStreak': _bestStreak,
      'lastReviewDate': _lastReviewDate?.toIso8601String(),
    };
  }

  /// Importe les données d'une sauvegarde
  void importJson(
    Map<String, dynamic> data, {
    bool notify = true,
    DateTime? nowOverride,
  }) {
    if (data.containsKey('currentStreak')) {
      _currentStreak = (data['currentStreak'] as num?)?.toInt() ?? 0;
    }
    if (data.containsKey('bestStreak')) {
      _bestStreak = (data['bestStreak'] as num?)?.toInt() ?? 0;
    }
    if (data.containsKey('lastReviewDate') && data['lastReviewDate'] != null) {
      try {
        _lastReviewDate = DateTime.parse(data['lastReviewDate'] as String);
      } catch (_) {}
    }
    if (notify) {
      checkStreakStatus(nowOverride: nowOverride);
    }
  }

  /// Pour tests unitaires ou remise à zéro manuelle
  void resetForTest({
    int currentStreak = 0,
    int bestStreak = 0,
    DateTime? lastReviewDate,
    DateTime? nowOverride,
  }) {
    _currentStreak = currentStreak;
    _bestStreak = bestStreak;
    _lastReviewDate = lastReviewDate;
    checkStreakStatus(nowOverride: nowOverride);
  }
}
