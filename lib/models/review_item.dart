import 'deck.dart';
import 'flashcard.dart';

/// Sens d'affichage des cartes durant les sessions (barre supérieure).
enum CardDirectionMode {
  normal,   // Recto -> Verso
  reversed, // Verso -> Recto
  random,   // Aléatoire par carte
}

extension CardDirectionModeX on CardDirectionMode {
  CardDirectionMode get next {
    switch (this) {
      case CardDirectionMode.normal:
        return CardDirectionMode.reversed;
      case CardDirectionMode.reversed:
        return CardDirectionMode.random;
      case CardDirectionMode.random:
        return CardDirectionMode.normal;
    }
  }

  String get label {
    switch (this) {
      case CardDirectionMode.normal:
        return 'Normal';
      case CardDirectionMode.reversed:
        return 'Inversé';
      case CardDirectionMode.random:
        return 'Sens aléatoire';
    }
  }

  String get shortLabel {
    switch (this) {
      case CardDirectionMode.normal:
        return 'R→V';
      case CardDirectionMode.reversed:
        return 'V→R';
      case CardDirectionMode.random:
        return 'R⇄V';
    }
  }

  String get emoji {
    switch (this) {
      case CardDirectionMode.normal:
        return '➡️';
      case CardDirectionMode.reversed:
        return '🔄';
      case CardDirectionMode.random:
        return '🎲';
    }
  }

  String get storageName => name;

  static CardDirectionMode fromStorageName(String? value) {
    switch (value) {
      case 'reversed':
        return CardDirectionMode.reversed;
      case 'random':
        return CardDirectionMode.random;
      default:
        return CardDirectionMode.normal;
    }
  }
}

/// Wrapper d'exécution pour une carte dans une file de révision / QCM / Time Attack.
/// Permet d'inverser Recto <-> Verso à la volée sans modifier les données persistées ni le CSV,
/// tout en conservant le `FsrsMode` propre au paquet d'origine de la carte.
class ReviewItem {
  final Flashcard card;
  final bool isReversed;
  final FsrsMode deckMode;
  final String instanceKey;

  const ReviewItem({
    required this.card,
    required this.isReversed,
    this.deckMode = FsrsMode.longTermDays,
    required this.instanceKey,
  });

  String get displayFront => isReversed ? card.back : card.front;
  String get displayBack => isReversed ? card.front : card.back;
  String get frontLabel => isReversed ? 'VERSO 🔄' : 'QUESTION';
  String get backLabel => isReversed ? 'RECTO 🔄' : 'RÉPONSE';

  ReviewItem copyWith({
    Flashcard? card,
    bool? isReversed,
    FsrsMode? deckMode,
    String? instanceKey,
  }) {
    return ReviewItem(
      card: card ?? this.card,
      isReversed: isReversed ?? this.isReversed,
      deckMode: deckMode ?? this.deckMode,
      instanceKey: instanceKey ?? this.instanceKey,
    );
  }
}
