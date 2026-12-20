# TODO — Kawaii Flashcards

Chantiers planifiés pour les prochaines versions (non inclus dans `v1.9.0`).

---

## 1. Migration vers FSRS-6 (`fsrs ^2.0.1` en pur Dart)
- **Priorité critique : 0 perte de données** lors de la mise à jour (préserver l'intégralité des cartes, historiques de révisions, stabilités, difficultés, intervalles, dates d'échéance et réglages existants).
- Remplacer le moteur interne FSRS-4.5 par le package `fsrs: ^2.0.1`.
- Écrire et tester une migration déterministe des états et poids existants avant tout déploiement.

## 2. Pipeline de synchronisation bilatérale Obsidian ↔ Application
- Développer un plugin Obsidian dédié s'appuyant sur des sous-dossiers synchronisés via Syncthing.
- Générer et maintenir une signature unique par carte dans les notes Markdown.
- Mettre en place une synchronisation bilatérale (base Hive ↔ fichiers Markdown) au lancement de l'application avec gestion sûre des conflits sans perte.

## 3. Navigation par dossiers dans Mes Paquets
- Permettre de ranger les paquets dans des dossiers/sous-dossiers avec navigation hiérarchique dans l'écran **Mes Paquets**.
