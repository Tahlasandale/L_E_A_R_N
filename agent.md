# `agent.md` — Guide d'Ingénierie, TDD, Migrations & Release Autonome (Kawaii Flashcards)

Ce document définit les règles strictes de conception, de développement, de test, de versioning et de publication continue du projet **Kawaii Flashcards** (`learn_flashcards`). Tout agent intervenant sur ce dépôt doit s'y conformer sans exception.

---

## 1. Priorité Fonctionnelle Absolue : Migrations Zéro-Perte (Données & Paramètres)

Dans une application de répétition espacée, **perdre les cartes, paquets, progressions FSRS, historiques de révisions ou paramètres utilisateur lors d'une mise à jour APK est un échec critique inacceptable**. **Aucune donnée ni aucun paramètre précédent ne doit jamais être perdu lors d'une mise à jour.**

### Règles impératives de persistance, rétrocompatibilité & installation
1. **Compatibilité binaire Isar préservée à 100 %** :
   - **Ne jamais modifier** les champs persistés, index (`@Index`), enums persistés (`@enumerated`) ni les fichiers générés `lib/models/deck.g.dart` et `lib/models/flashcard.g.dart` sans une stratégie de migration Isar explicite et testée sur une vraie base existante.
   - Les nouvelles métadonnées et préférences évolutives (ex. `failTimestamps`, statistiques quotidiennes, logs FSRS `review_logs.json`, paramètres Time Attack / swipes / auto-optimisation / seuils quotidiens) doivent utiliser `@ignore` côté modèle Isar et être persistées dans des **sidecars JSON atomiques** (`card_stats.json`, `daily_stats.json`, `review_logs.json`, `app_settings.json`, `streak_data.json`) ainsi que dans le **Backup Universel JSON v5**.
   - Toute nouvelle clé ajoutée dans un sidecar JSON doit être **strictement additive et optionnelle** à la lecture (`fromJson`), avec valeur par défaut sûre, sans jamais écraser ni ignorer les clés existantes (poids FSRS personnalisés, rapports d'optimisation, swipes, quotas, etc.).
2. **Installation / Mise à jour Android (APK) sans désinstallation** :
   - **Ne jamais modifier** `applicationId` (`com.kawaii.learn_flashcards`) ni la signature release (`kawaii-release.keystore`) dans `android/app/build.gradle.kts`, afin que l'installation d'une nouvelle APK s'effectue toujours en mise à jour par-dessus l'ancienne sans désinstallation.
   - Toujours incrémenter strictement `+build` (`versionCode`) dans `pubspec.yaml` à chaque release.
3. **Écritures atomiques & File sérialisée** :
   - Toute écriture JSON sur disque doit passer par un fichier temporaire (`.tmp` + `flush: true`) suivi d'un `rename()` atomique.
   - Les écritures du miroir `vault_backup.json` passent obligatoirement par une file sérialisée coalescente (`_enqueueMirrorBackup` / `flushMirrorBackup`) pour éliminer toute race condition.
   - Avant chaque remplacement de `vault_backup.json`, conserver la version précédente valide dans `vault_backup.prev.json`.
4. **Bouclier Anti-Écrasement (*Anti-Wipe Shield*)** :
   - Une base vide (`0` paquet) ne doit **jamais** écraser un fichier `vault_backup.json` existant non vide, sauf suppression explicite du dernier paquet par l'utilisateur (`allowEmptyOverwrite: true`).
5. **Garde Pré-Migration & Récupération Multi-Sources** :
   - Au démarrage (`StorageService.init`), vérifier `schema_version.json`. Avant toute montée de version, créer un snapshot de sûreté (`default.isar.pre_vX.bak` et `vault_backup.pre_vX.json`).
   - En cas d'échec d'ouverture Isar même après suppression de `default.isar.lock`, mettre `default.isar` en quarantaine (`.quarantine_<ts>.bak` — **jamais de suppression destructive**) puis restaurer depuis le **meilleur backup valide** (`vault_backup.json`, `vault_backup.prev.json`, `Download/KawaiiFlashcards/vault_backup.json`, `extDir/vault_backup.json`) classé par richesse (`cartes × 1000 + reps × 10 + paquets`).
6. **Rétrocompatibilité des backups (`v1 → v5`)** :
   - `importFullBackupJson` et le chargeur des sidecars doivent toujours accepter les backups **v1, v2, v3, v4 et v5** et fusionner de façon non destructive (union des `failTimestamps` et `reviewLogs`, max des compteurs `dailyStats`, préservation des réglages existants, mise à jour FSRS uniquement si plus récent).

---

## 2. Méthodologie de Planification & Cadrage

Avant d'écrire du code pour toute nouvelle fonctionnalité :
1. **Prise de connaissance globale** : explorer parallèlement le cœur métier (`models`, `services`, `providers`), la couche UI (`theme`, `widgets`, `screens`) et la configuration/tests (`pubspec.yaml`, `.github/workflows`, `test/`).
2. **Levée complète des ambiguïtés (`/grill-me`)** : poser les questions nécessaires une à une avec option recommandée (comportement métier, impact FSRS, UX/design, edge cases de migration) jusqu'à alignement complet.
3. **Plan d'implémentation ordonné** : découper par dépendances (Modèles → Services/Stockage → Providers → Widgets → Écrans → Goldens/CI) avec critères de vérification explicites.

---

## 3. Développement en TDD Strict (Red → Green → Refactor)

1. **Tests d'abord** : pour chaque pilier fonctionnel ou correctif, écrire les tests ciblés en premier, puis implémenter jusqu'au vert.
2. **Couverture obligatoire des migrations et invariants** :
   - Tests de rétrocompatibilité JSON (v1–v4 → v5), round-trip complet (paramètres + `reviewLogs` + cartes), fusion non destructive, Anti-Wipe Shield, concurrence d'écriture (≥ 20 mutations parallèles), récupération sur backup corrompu, snapshot pré-migration.
   - Tests calendaires sur `DateTime.utc(y, m, d)` pour garantir l'immunité aux changements d'heure (DST 23h/25h) et reculs d'horloge.
   - Tests widgets anti-régression (ex. zéro spoiler du verso au changement de `cardKey` sur `FlipCard3D`, gestes 4 directions, Timer & FSRS en Time Attack, Boss Duel).
3. **Règle `FakeAsync` dans `testWidgets`** :
   - Ne **jamais** exécuter de vraies écritures `dart:io` asynchrones ni appeler `getApplicationDocumentsDirectory()` dans `testWidgets` (risque de blocage sous `FakeAsync`). Utiliser le mode mémoire de `StorageService()` ainsi que `enablePersistence: false` sur `SettingsProvider` / `StreakProvider` / `StatsProvider` dans `testWidgets`, et tester toute la persistance disque dans des `test()` purs avec `Directory.systemTemp.createTempSync()`.
4. **Porte de validation locale obligatoire avant commit/push** :
   - `/home/bison/dev/flutter/bin/flutter analyze --no-pub` → **0 erreur, 0 warning**.
   - `/home/bison/dev/flutter/bin/flutter test --update-goldens test/screenshots/generate_screenshots_test.dart` si l'UI a évolué (supprimer tout dossier `test/screenshots/failures/` résiduel).
   - `/home/bison/dev/flutter/bin/flutter test --no-pub` → **100 % des tests au vert**.

---

## 4. Conventions Techniques & UI du Projet

- **Palette & Style** : Catppuccin Mocha sombre néo-brutaliste (`#11111B` Crust, `#181825` Mantle, `#313244` Surface0, bordures épaisses + ombres dures sans flou, police `Nunito`).
- **Navigation** : `BottomNavigationBar` doit explicitement utiliser `type: BottomNavigationBarType.fixed` (indispensable à 4+ onglets pour conserver le fond sombre Catppuccin).
- **Contrôleurs & Cycle de vie** :
  - Tout `TextEditingController` ou `AnimationController` doit être `dispose()` proprement (utiliser des widgets dédiés comme `EditCardModal` ou `.whenComplete(controller.dispose)` sur les dialogues).
  - Ne **jamais** appeler `notifyListeners()` de façon synchrone dans `State.dispose()` (ex. `QcmScreen`).
  - Sur `AppLifecycleState.paused`/`detached`, toujours appeler `storage.flushMirrorBackup()` en parallèle de `NotificationService().scheduleOnAppPause(...)`.
- **Sens & Inversion** :
  - L'inversion (`Normal / Inversé / Aléatoire`) est dynamique à l'exécution via `ReviewItem` et ne **doit jamais** dupliquer les lignes en base Isar ni à l'export CSV.
- **Temps & Calendrier** :
  - Tout calcul d'écart en jours (Streak, stats) doit normaliser en `DateTime.utc(y, m, d)`.

---

## 5. Règles Git, Commits Réguliers, Push & Publication Autonome de Release

1. **Commits atomiques et réguliers** :
   - Découper le travail en commits propres, logiques et compilables (`feat(scope): ...`, `fix(scope): ...`, `test: ...`, `docs: ...`).
   - Vérifier `git status` avant chaque commit : **ne jamais commiter** de fichiers `.apk`, de dossiers `build/`, ni d'artefacts `test/screenshots/failures/`.
   - Bump de version dans `pubspec.yaml` (`X.Y.Z+build`) avant le push final sur `main`.
2. **Push & Déclenchement CI** :
   - Pousser sur `origin main` (`git push origin main`).
   - Ne pas pousser de tag `v*` en double manuellement si le push sur `main` déclenche déjà `.github/workflows/release.yml` (qui dérive automatiquement le tag depuis `pubspec.yaml`).
3. **Vérification obligatoire de la compilation et de la publication de la Release** :
   - Après chaque push sur `main`, **attendre et vérifier systématiquement** l'exécution complète de GitHub Actions (`gh run list`, `gh run watch <run_id> --exit-status`).
   - Vérifier que la GitHub Release correspondante est bien **publiée** avec ses artefacts (`Kawaii-Flashcards.apk`, `Kawaii-Flashcards-<tag>.apk`, `.sha256`, `Kawaii-Flashcards-web.zip`) via `gh release view <tag>`.
4. **Débogage 100 % autonome en cas d'échec CI / Release** :
   - Si le build, `flutter test` en CI (ex. golden mismatch) ou la publication de release échoue :
     1. Récupérer immédiatement les logs d'erreur (`gh run view <run_id> --log-failed`).
     2. Identifier la cause racine et appliquer le correctif localement **sans demander l'avis de l'utilisateur**.
     3. Revalider localement (`flutter analyze --no-pub` et `flutter test --no-pub`).
     4. Commiter le correctif, re-pousser sur `origin main`, et suivre la nouvelle exécution CI jusqu'à la publication complète et vérifiée de la release.
