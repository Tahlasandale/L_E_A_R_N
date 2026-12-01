import 'package:flutter_test/flutter_test.dart';
import 'package:learn_flashcards/models/swipe_mapping.dart';

void main() {
  group('SwipeMapping', () {
    test('Valeurs par défaut v1.3.0 : Droite=3, Gauche=2, Haut=4, Bas=1', () {
      const m = SwipeMapping.defaults;
      expect(m.ratingFor(SwipeDirection.right), 3);
      expect(m.ratingFor(SwipeDirection.left), 2);
      expect(m.ratingFor(SwipeDirection.up), 4);
      expect(m.ratingFor(SwipeDirection.down), 1);

      expect(m.arrowForRating(3), '→');
      expect(m.arrowForRating(2), '←');
      expect(m.arrowForRating(4), '↑');
      expect(m.arrowForRating(1), '↓');
    });

    test('assign() garantit une bijection et échange les directions en collision', () {
      const m = SwipeMapping.defaults;
      // Assigner "À revoir" (1) à Gauche (qui avait 2), donc Bas (qui avait 1) récupère 2
      final swapped = m.assign(SwipeDirection.left, 1);

      expect(swapped.left, 1);
      expect(swapped.down, 2);
      expect(swapped.right, 3);
      expect(swapped.up, 4);

      final values = {swapped.up, swapped.down, swapped.left, swapped.right};
      expect(values, {1, 2, 3, 4});
    });

    test('Sérialisation toJson / fromJson préserve une configuration personnalisée', () {
      final custom = SwipeMapping.defaults
          .assign(SwipeDirection.left, 1)
          .assign(SwipeDirection.up, 3);

      final json = custom.toJson();
      final decoded = SwipeMapping.fromJson(json);

      expect(decoded, custom);
      expect(decoded.left, 1);
      expect(decoded.up, 3);
    });

    test('fromJson retombe sur defaults si JSON invalide ou non bijectif', () {
      expect(SwipeMapping.fromJson(null), SwipeMapping.defaults);
      expect(SwipeMapping.fromJson('invalid'), SwipeMapping.defaults);
      expect(
        SwipeMapping.fromJson({'up': 1, 'down': 1, 'left': 3, 'right': 4}),
        SwipeMapping.defaults,
      );
      expect(
        SwipeMapping.fromJson({'up': 1, 'down': 2, 'left': 3}),
        SwipeMapping.defaults,
      );
    });
  });
}
