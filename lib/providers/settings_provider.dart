import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/review_item.dart';
import '../models/swipe_mapping.dart';

class SettingsProvider with ChangeNotifier {
  final String? customDirectoryPath;

  SettingsProvider({this.customDirectoryPath});

  double _desiredRetention = 0.90; // Valeur par défaut standard FSRS (90%)
  double _qcmGoodAnswerDuration = 1.0; // Durée d'affichage de la bonne réponse en secondes
  int _dailyNewCardsLimit = 20; // Limite par défaut : 20 nouvelles cartes / jour (0 = illimité)
  int _dailyReviewCardsLimit = 50; // Limite par défaut : 50 révisions / jour (0 = illimité)
  int _bestTimeAttackScore = 0;
  CardDirectionMode _cardDirectionMode = CardDirectionMode.normal;
  int _maxIntervalDays = 365; // Plafond d'intervalle FSRS en jours (30..3650)
  SwipeMapping _swipeMapping = SwipeMapping.defaults;

  double get desiredRetention => _desiredRetention;
  int get desiredRetentionPercent => (_desiredRetention * 100).round();
  double get qcmGoodAnswerDuration => _qcmGoodAnswerDuration;
  int get dailyNewCardsLimit => _dailyNewCardsLimit;
  int get dailyReviewCardsLimit => _dailyReviewCardsLimit;
  int get bestTimeAttackScore => _bestTimeAttackScore;
  CardDirectionMode get cardDirectionMode => _cardDirectionMode;
  int get maxIntervalDays => _maxIntervalDays;
  SwipeMapping get swipeMapping => _swipeMapping;

  Future<String?> _resolveDirPath() async {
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
