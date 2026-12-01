import 'dart:math';
import 'package:isar/isar.dart';
import 'deck.dart';

part 'flashcard.g.dart';

@collection
class Flashcard {
  Id id = Isar.autoIncrement;

  late String front;
  late String back;

  final deck = IsarLink<Deck>();

  int reps = 0;
  double interval = 0.0;
  double ease = 2.5;
  late DateTime dueDate = DateTime.now();
  DateTime? lastReviewed;

  /// Historique des échecs ("À revoir", rating == 1) en timestamps UTC (ms),
  /// persisté dans le sidecar atomique `card_stats.json` et le Backup JSON v3
  /// afin de préserver la compatibilité binaire 100% des bases Isar existantes.
  @ignore
  List<int> failTimestamps = [];

  /// État FSRS-4.5 (en jours), persisté dans `card_stats.json` et Backup JSON v4
  /// afin de ne jamais altérer le schéma binaire Isar (`flashcard.g.dart`).
  @ignore
  double stability = 0.0;

  @ignore
  double difficulty = 5.0;

  @ignore
  int lapses = 0;

  @ignore
  bool get hasFsrsState => stability > 0.0 || lapses > 0;

  /// Enregistre un échec et purge les entrées de plus de 30 jours.
  void recordFail({DateTime? now}) {
    final ref = (now ?? DateTime.now()).toUtc();
    final cutoff = ref.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    failTimestamps = [
      ...failTimestamps.where((ts) => ts >= cutoff),
      ref.millisecondsSinceEpoch,
    ]..sort();
  }

  /// Nombre d'échecs dans la fenêtre glissante (par défaut 7 jours).
  int recentFailCount({DateTime? now, int windowDays = 7}) {
    if (failTimestamps.isEmpty) return 0;
    final ref = (now ?? DateTime.now()).toUtc();
    final cutoff = ref.subtract(Duration(days: windowDays)).millisecondsSinceEpoch;
    final upper = ref.millisecondsSinceEpoch;
    int count = 0;
    for (final ts in failTimestamps) {
      if (ts >= cutoff && ts <= upper) {
        count++;
      }
    }
    return count;
  }

  /// Timestamp UTC du dernier échec connu, ou null.
  @ignore
  int? get lastFailTimestamp =>
      failTimestamps.isEmpty ? null : failTimestamps.reduce(max);
}
