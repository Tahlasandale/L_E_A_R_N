import 'package:flutter/material.dart';
import '../theme/catppuccin.dart';

/// Directions de swipe possibles lors de la révision d'une carte.
enum SwipeDirection {
  up,
  down,
  left,
  right,
}

/// Configuration des gestes de swipe associée aux 4 notes FSRS (+ `0 = Aucun`) :
/// - 0 : Aucun (geste désactivé pour cette direction)
/// - 1 : À revoir
/// - 2 : Trop dur
/// - 3 : Je sais
/// - 4 : Trop facile
///
/// Valeurs par défaut (v1.3.0+) :
/// - Droite (→) : 3 (Je sais)
/// - Gauche (←) : 2 (Trop dur)
/// - Haut (↑)   : 4 (Trop facile)
/// - Bas (↓)    : 1 (À revoir)
class SwipeMapping {
  static const int noneRating = 0;

  final int up;
  final int down;
  final int left;
  final int right;

  const SwipeMapping({
    required this.up,
    required this.down,
    required this.left,
    required this.right,
  });

  static const SwipeMapping defaults = SwipeMapping(
    up: 4,
    down: 1,
    left: 2,
    right: 3,
  );

  static const SwipeMapping disabled = SwipeMapping(
    up: 0,
    down: 0,
    left: 0,
    right: 0,
  );

  bool get isAllDisabled => up == 0 && down == 0 && left == 0 && right == 0;

  int ratingFor(SwipeDirection dir) {
    switch (dir) {
      case SwipeDirection.up:
        return up;
      case SwipeDirection.down:
        return down;
      case SwipeDirection.left:
        return left;
      case SwipeDirection.right:
        return right;
    }
  }

  SwipeDirection? directionForRating(int rating) {
    if (rating <= 0) return null;
    if (up == rating) return SwipeDirection.up;
    if (down == rating) return SwipeDirection.down;
    if (left == rating) return SwipeDirection.left;
    if (right == rating) return SwipeDirection.right;
    return null;
  }

  String arrowForRating(int rating) {
    final dir = directionForRating(rating);
    return dir == null ? '' : arrowForDirection(dir);
  }

  static String arrowForDirection(SwipeDirection dir) {
    switch (dir) {
      case SwipeDirection.up:
        return '↑';
      case SwipeDirection.down:
        return '↓';
      case SwipeDirection.left:
        return '←';
      case SwipeDirection.right:
        return '→';
    }
  }

  static String directionLabel(SwipeDirection dir) {
    switch (dir) {
      case SwipeDirection.up:
        return 'Haut';
      case SwipeDirection.down:
        return 'Bas';
      case SwipeDirection.left:
        return 'Gauche';
      case SwipeDirection.right:
        return 'Droite';
    }
  }

  /// Assigne [newRating] (`0..4`) à [dir] en préservant l'unicité des notes actives (`1..4`) :
  /// - `0` (Aucun) désactive uniquement [dir] sans toucher aux autres directions.
  /// - `1..4` échange avec l'éventuelle direction qui possédait déjà [newRating].
  SwipeMapping assign(SwipeDirection dir, int newRating) {
    if (newRating < 0 || newRating > 4) return this;
    final oldRating = ratingFor(dir);
    if (oldRating == newRating) return this;

    final map = <SwipeDirection, int>{
      SwipeDirection.up: up,
      SwipeDirection.down: down,
      SwipeDirection.left: left,
      SwipeDirection.right: right,
    };

    if (newRating == noneRating) {
      map[dir] = noneRating;
    } else {
      for (final entry in map.entries) {
        if (entry.value == newRating) {
          map[entry.key] = oldRating;
          break;
        }
      }
      map[dir] = newRating;
    }

    return SwipeMapping(
      up: map[SwipeDirection.up]!,
      down: map[SwipeDirection.down]!,
      left: map[SwipeDirection.left]!,
      right: map[SwipeDirection.right]!,
    );
  }

  static String ratingLabel(int rating) {
    switch (rating) {
      case 0:
        return 'Aucun';
      case 1:
        return 'À revoir';
      case 2:
        return 'Trop dur';
      case 3:
        return 'Je sais';
      case 4:
        return 'Trop facile';
      default:
        return 'Je sais';
    }
  }

  static String ratingOverlayLabel(int rating) {
    switch (rating) {
      case 0:
        return '';
      case 1:
        return 'À REVOIR 😭';
      case 2:
        return 'TROP DUR 🤔';
      case 3:
        return 'JE SAIS 😊';
      case 4:
        return 'TROP FACILE 🤩';
      default:
        return 'JE SAIS 😊';
    }
  }

  static String ratingEmoji(int rating) {
    switch (rating) {
      case 0:
        return '🚫';
      case 1:
        return '😭';
      case 2:
        return '🤔';
      case 3:
        return '😊';
      case 4:
        return '🤩';
      default:
        return '😊';
    }
  }

  static Color ratingColor(int rating) {
    switch (rating) {
      case 0:
        return Catppuccin.overlay;
      case 1:
        return Catppuccin.red;
      case 2:
        return Catppuccin.peach;
      case 3:
        return Catppuccin.green;
      case 4:
        return Catppuccin.blue;
      default:
        return Catppuccin.green;
    }
  }

  Map<String, int> toJson() => {
        'up': up,
        'down': down,
        'left': left,
        'right': right,
      };

  factory SwipeMapping.fromJson(dynamic json) {
    if (json is! Map) return defaults;
    final up = (json['up'] as num?)?.toInt();
    final down = (json['down'] as num?)?.toInt();
    final left = (json['left'] as num?)?.toInt();
    final right = (json['right'] as num?)?.toInt();
    if (up == null || down == null || left == null || right == null) {
      return defaults;
    }
    final values = [up, down, left, right];
    if (values.any((v) => v < 0 || v > 4)) {
      return defaults;
    }
    final active = values.where((v) => v > 0).toList();
    if (active.toSet().length != active.length) {
      return defaults;
    }
    return SwipeMapping(up: up, down: down, left: left, right: right);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SwipeMapping &&
          up == other.up &&
          down == other.down &&
          left == other.left &&
          right == other.right;

  @override
  int get hashCode => Object.hash(up, down, left, right);
}
