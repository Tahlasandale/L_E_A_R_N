import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/swipe_mapping.dart';
import '../providers/deck_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../services/file_saver/file_saver.dart';
import '../services/fsrs_optimizer_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../theme/catppuccin.dart';
import '../widgets/kawaii_button.dart';
import '../widgets/settings_section_card.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isOptimizing = false;
  final Set<String> _expandedSections = {};

  void _toggleSection(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_expandedSections.contains(key)) {
        _expandedSections.remove(key);
      } else {
        _expandedSections.add(key);
      }
    });
  }

  Widget _buildPresetChip(BuildContext context, SettingsProvider settings, double value, String label) {
    final isSelected = (settings.desiredRetention - value).abs() < 0.01;
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        settings.setDesiredRetention(value);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Catppuccin.mauve : Catppuccin.surface0,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSelected ? Catppuccin.mauve : Catppuccin.surface1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Catppuccin.crust : Catppuccin.text,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildQcmDurationChip(BuildContext context, SettingsProvider settings, double value, String label) {
    final isSelected = (settings.qcmGoodAnswerDuration - value).abs() < 0.05;
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        settings.setQcmGoodAnswerDuration(value);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Catppuccin.peach : Catppuccin.surface0,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSelected ? Catppuccin.peach : Catppuccin.surface1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Catppuccin.crust : Catppuccin.text,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildQuotaPresetChip({
    required int currentValue,
    required int targetValue,
    required String label,
    required Color accent,
    required ValueChanged<int> onTap,
  }) {
    final isSelected = currentValue == targetValue;
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap(targetValue);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? accent : Catppuccin.surface0,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSelected ? accent : Catppuccin.surface1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Catppuccin.crust : Catppuccin.text,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Future<void> _handleExportJson(BuildContext context) async {
    final storage = Provider.of<StorageService>(context, listen: false);
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final streak = Provider.of<StreakProvider>(context, listen: false);
    final stats = Provider.of<StatsProvider>(context, listen: false);

    final jsonContent = await storage.exportFullBackupJson(
      extraSettings: settings.toJson(),
      streakData: streak.toJson(),
      dailyStatsData: stats.toJson(),
    );
    final dateStr = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '');
    final fileName = 'Kawaii_Flashcards_Backup_$dateStr.json';

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Catppuccin.mantle,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Exporter la base complète 📦',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Catppuccin.sky),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choisis comment tu souhaites exporter ta sauvegarde intégrale v3 (paquets, cartes, FSRS, historique d\'échecs, stats quotidiennes et réglages).',
              style: TextStyle(color: Catppuccin.subtext, fontSize: 13),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: KawaiiButton.secondary(
                    height: 48,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final savedPath = await FileSaverService.pickAndSaveFile(
                        fileName,
                        jsonContent,
                        mimeType: 'application/json',
                      );
                      if (context.mounted && savedPath != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Catppuccin.mantle,
                            content: Text(
                              '💾 Sauvegardé : $savedPath',
                              style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold),
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('💾 Enregistrer'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: KawaiiButton(
                    height: 48,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await FileSaverService.shareAsFile(
                        fileName: fileName,
                        content: jsonContent,
                        mimeType: 'application/json',
                        subject: fileName,
                      );
                    },
                    child: const Text('📤 Partager'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleImportJson(BuildContext context) async {
    try {
      List<PlatformFile> files = [];
      try {
        files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
      } catch (_) {
        files = await FilePicker.pickFiles(type: FileType.any);
      }

      if (files.isEmpty) return;

      final bytes = await files.first.xFile.readAsBytes();
      String content;
      try {
        content = utf8.decode(bytes);
      } catch (_) {
        content = latin1.decode(bytes);
      }

      if (!context.mounted) return;
      final deckProvider = Provider.of<DeckProvider>(context, listen: false);
      final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
      final streakProvider = Provider.of<StreakProvider>(context, listen: false);
      final statsProvider = Provider.of<StatsProvider>(context, listen: false);

      final stats = await deckProvider.importFullBackup(
        content,
        onStreakImport: (streakData) => streakProvider.importJson(streakData),
        onSettingsImport: (settingsData) => settingsProvider.importJson(settingsData),
        onStatsImport: (statsData) => statsProvider.importJson(statsData),
      );

      if (context.mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Catppuccin.mantle,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: const Text('Restauration Réussie ! ⚡', style: TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold)),
            content: Text(
              'La fusion intelligente a été effectuée avec succès :\n\n'
              '• Paquets créés : ${stats['decksAdded'] ?? 0}\n'
              '• Cartes ajoutées : ${stats['cardsAdded'] ?? 0}\n'
              '• Cartes mises à jour : ${stats['cardsUpdated'] ?? 0}',
              style: const TextStyle(color: Catppuccin.text, height: 1.4),
            ),
            actions: [
              KawaiiButton(
                height: 40,
                width: 100,
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Génial !'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Catppuccin.mantle,
            content: Text('⚠️ Erreur lors de l\'importation : $e', style: const TextStyle(color: Catppuccin.red)),
          ),
        );
      }
    }
  }

  Future<void> _handleRestoreExternalMirror(BuildContext context) async {
    final storage = Provider.of<StorageService>(context, listen: false);
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);
    final streakProvider = Provider.of<StreakProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);

    final stats = await storage.restoreFromExternalMirror(
      onStreakImport: (s) => streakProvider.importJson(s),
      onSettingsImport: (s) => settingsProvider.importJson(s),
      onStatsImport: (s) => statsProvider.importJson(s),
    );
    if (!context.mounted) return;

    if (stats != null && ((stats['decksAdded'] ?? 0) > 0 || (stats['cardsAdded'] ?? 0) > 0 || (stats['cardsUpdated'] ?? 0) > 0)) {
      await deckProvider.loadDecks();
      await streakProvider.init();
      await settingsProvider.init();
      await statsProvider.init();
      if (!context.mounted) return;

      messenger.showSnackBar(
        SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: const Duration(seconds: 3),
          content: Text(
            '🎉 Miroir externe restauré (${stats['decksAdded']} paquets, ${stats['cardsAdded']} cartes) !',
            style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold),
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: Duration(seconds: 3),
          content: Text(
            'ℹ️ Aucun fichier miroir trouvé dans Download/KawaiiFlashcards/.',
            style: TextStyle(color: Catppuccin.subtext),
          ),
        ),
      );
    }
  }

  Widget _buildMirrorStatusRow(String label, bool ok, {String? error}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            size: 14,
            color: ok ? Catppuccin.green : Catppuccin.peach,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              error != null && !ok ? '$label (accès restreint)' : label,
              style: TextStyle(
                color: ok ? Catppuccin.text : Catppuccin.subtext,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final storage = Provider.of<StorageService>(context, listen: false);
    final mirror = storage.mirrorHealth;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Réglages ⚙️',
          style: TextStyle(fontWeight: FontWeight.w900, color: Catppuccin.sky),
        ),
      ),
      body: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          final retentionPct = settings.desiredRetentionPercent;
          final autoOptLabel = settings.autoOptimizeFsrs ? 'Auto dim.' : 'Manuel';
          final qcmSec = settings.qcmGoodAnswerDuration.toStringAsFixed(1);
          final taLabel =
              '${settings.formatTimeAttackInitialLabel()} • +${settings.timeAttackBonusSeconds}s';
          final orientLabel = settings.screenOrientationMode.label;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. ALGORITHME FSRS
                SettingsSectionCard(
                  emoji: '🧠',
                  title: 'Algorithme FSRS',
                  subtitle: 'Rétention $retentionPct% · Plafond ${settings.maxIntervalDays}j · $autoOptLabel',
                  badgeText: '$retentionPct%',
                  backgroundColor: const Color(0xFF262033),
                  borderColor: const Color(0xFF6E579C),
                  accentColor: Catppuccin.mauve,
                  isExpanded: _expandedSections.contains('fsrs'),
                  isLast: false,
                  onToggle: () => _toggleSection('fsrs'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- TAUX DE RÉTENTION FSRS ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final percent = settingsProvider.desiredRetentionPercent;

                          String advice;
                          if (percent >= 95) {
                            advice = '⚡ Rétention maximale : intervalles très courts pour minimiser les oublis. Charge quotidienne plus soutenue.';
                          } else if (percent >= 90) {
                            advice = '🎯 Équilibre optimal (recommandé FSRS) : excellent compromis entre mémorisation solide et volume de révisions.';
                          } else if (percent >= 85) {
                            advice = '📖 Rythme standard : intervalles confortables avec tolérance modérée à l\'oubli.';
                          } else {
                            advice = '🏖️ Rythme détendu : intervalles espacés pour alléger la charge de travail si tu as peu de temps disponible.';
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('🧠', style: TextStyle(fontSize: 22)),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Taux de Rétention FSRS',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Catppuccin.mauve.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Catppuccin.mauve, width: 2),
                                    ),
                                    child: Text(
                                      '$percent%',
                                      style: const TextStyle(
                                        color: Catppuccin.mauve,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Règle la probabilité cible de te souvenir d\'une carte à son échéance. Le moteur FSRS adapte dynamiquement l\'espacement des révisions.',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: Catppuccin.mauve,
                        inactiveTrackColor: Catppuccin.surface0,
                        thumbColor: Catppuccin.mauve,
                        overlayColor: Catppuccin.mauve.withValues(alpha: 0.2),
                        valueIndicatorColor: Catppuccin.mantle,
                        valueIndicatorTextStyle: const TextStyle(color: Catppuccin.mauve, fontWeight: FontWeight.bold),
                      ),
                      child: Slider(
                        value: settingsProvider.desiredRetention,
                        min: 0.70,
                        max: 0.98,
                        divisions: 28,
                        label: '$percent%',
                        onChanged: (val) {
                          HapticFeedback.selectionClick();
                          settingsProvider.setDesiredRetention(val);
                        },
                      ),
                    ),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('70% (Doux)', style: TextStyle(color: Catppuccin.overlay, fontSize: 11)),
                        Text('90% (Optimal)', style: TextStyle(color: Catppuccin.mauve, fontSize: 11, fontWeight: FontWeight.bold)),
                        Text('98% (Intense)', style: TextStyle(color: Catppuccin.overlay, fontSize: 11)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildPresetChip(context, settingsProvider, 0.80, '80% 🏖️'),
                        _buildPresetChip(context, settingsProvider, 0.85, '85% 📖'),
                        _buildPresetChip(context, settingsProvider, 0.90, '90% 🎯'),
                        _buildPresetChip(context, settingsProvider, 0.95, '95% ⚡'),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Catppuccin.crust,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Catppuccin.surface0),
                      ),
                      child: Text(
                        advice,
                        style: const TextStyle(color: Catppuccin.subtext, fontSize: 12, height: 1.35),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Divider(color: Catppuccin.surface0),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Intervalle maximal FSRS (en jours)',
                            style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.sky.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Catppuccin.sky, width: 1.5),
                          ),
                          child: Text(
                            '${settingsProvider.maxIntervalDays} j',
                            style: const TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Moteur FSRS-4.5 en jours uniquement : plafond maximum entre deux révisions.',
                      style: TextStyle(color: Catppuccin.overlay, fontSize: 12),
                    ),
                    Slider(
                      value: settingsProvider.maxIntervalDays.toDouble().clamp(30, 1095),
                      min: 30,
                      max: 1095,
                      divisions: 71,
                      activeColor: Catppuccin.sky,
                      inactiveColor: Catppuccin.surface0,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        final rounded = (val / 15).round() * 15;
                        settingsProvider.setMaxIntervalDays(rounded.clamp(30, 3650));
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildQuotaPresetChip(currentValue: settingsProvider.maxIntervalDays, targetValue: 90, label: '90j', accent: Catppuccin.sky, onTap: settingsProvider.setMaxIntervalDays),
                        _buildQuotaPresetChip(currentValue: settingsProvider.maxIntervalDays, targetValue: 180, label: '180j', accent: Catppuccin.sky, onTap: settingsProvider.setMaxIntervalDays),
                        _buildQuotaPresetChip(currentValue: settingsProvider.maxIntervalDays, targetValue: 365, label: '365j 🎯', accent: Catppuccin.sky, onTap: settingsProvider.setMaxIntervalDays),
                        _buildQuotaPresetChip(currentValue: settingsProvider.maxIntervalDays, targetValue: 730, label: '730j', accent: Catppuccin.sky, onTap: settingsProvider.setMaxIntervalDays),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            const Divider(color: Catppuccin.surface0),
            const SizedBox(height: 14),

            // --- AUTO-OPTIMISATION FSRS (STYLE ANKI) ---
            Builder(
              builder: (context) {
                final settingsProvider = settings;
                final totalLogs = storage.reviewLogCount;
                final multiDayLogs = storage.multiDayTransitionCount;
                final canOptimize = totalLogs >= FsrsOptimizerService.minTotalReviews &&
                    multiDayLogs >= FsrsOptimizerService.minMultiDayTransitions;
                final isCustom = settingsProvider.hasCustomFsrsWeights;
                final report = settingsProvider.lastOptimizationReport;
                final progressRatio = ((totalLogs / FsrsOptimizerService.minTotalReviews)
                        .clamp(0.0, 1.0) *
                    0.5) +
                    ((multiDayLogs / FsrsOptimizerService.minMultiDayTransitions)
                        .clamp(0.0, 1.0) *
                        0.5);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('🧬', style: TextStyle(fontSize: 22)),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Auto-Optimisation FSRS (Anki)',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Catppuccin.text),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (isCustom ? Catppuccin.green : Catppuccin.overlay).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isCustom ? Catppuccin.green : Catppuccin.overlay,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            isCustom ? 'Personnalisé ✨' : 'Par défaut',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: isCustom ? Catppuccin.green : Catppuccin.overlay,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Adapte les 17 poids FSRS-4.5 à ta courbe d\'oubli réelle pour tes prochaines révisions, sans modifier tes cartes en cours.',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Catppuccin.crust,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Catppuccin.surface0),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '$totalLogs / ${FsrsOptimizerService.minTotalReviews} révisions • $multiDayLogs / ${FsrsOptimizerService.minMultiDayTransitions} multi-jours',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: canOptimize ? Catppuccin.green : Catppuccin.sky,
                                  ),
                                ),
                              ),
                              Text(
                                canOptimize ? 'Prêt ✅' : 'Collecte...',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: canOptimize ? Catppuccin.green : Catppuccin.overlay,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: progressRatio,
                              minHeight: 7,
                              backgroundColor: Catppuccin.surface0,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                canOptimize ? Catppuccin.green : Catppuccin.sky,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Auto-optimisation chaque dimanche',
                                style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'S\'exécute en arrière-plan le dimanche, ou à la prochaine réouverture si manqué.',
                                style: TextStyle(color: Catppuccin.overlay, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch(
                          value: settingsProvider.autoOptimizeFsrs,
                          activeThumbColor: Catppuccin.green,
                          onChanged: (val) {
                            HapticFeedback.selectionClick();
                            settingsProvider.setAutoOptimizeFsrs(val);
                          },
                        ),
                      ],
                    ),
                    if (report != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Catppuccin.surface0.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (report.improved ? Catppuccin.green : Catppuccin.sky).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dernière analyse (${report.ranAt.day.toString().padLeft(2, '0')}/${report.ranAt.month.toString().padLeft(2, '0')}/${report.ranAt.year}) — ${report.totalReviewsAnalyzed} révisions',
                              style: const TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Log-Loss : ${report.logLossBefore.toStringAsFixed(3)} → ${report.logLossAfter.toStringAsFixed(3)}   •   RMSE : ${(report.rmseBefore * 100).toStringAsFixed(1)}% → ${(report.rmseAfter * 100).toStringAsFixed(1)}%',
                              style: TextStyle(
                                color: report.improved ? Catppuccin.green : Catppuccin.subtext,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: KawaiiButton(
                        height: 48,
                        onPressed: _isOptimizing
                            ? () {}
                            : () => _handleManualOptimize(context, storage, settingsProvider),
                        child: _isOptimizing
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Catppuccin.crust),
                              )
                            : const Text('Optimiser maintenant ⚡'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _showWeightsDialog(context, settingsProvider.fsrsWeights),
                            icon: const Icon(Icons.tune_rounded, size: 17, color: Catppuccin.sky),
                            label: const Text('Voir les 17 poids', style: TextStyle(color: Catppuccin.sky, fontSize: 12.5)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Catppuccin.sky, width: 1.5),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: (isCustom || report != null)
                                ? () => _confirmResetWeights(context, settingsProvider)
                                : null,
                            icon: Icon(
                              Icons.restart_alt,
                              size: 17,
                              color: (isCustom || report != null) ? Catppuccin.red : Catppuccin.surface1,
                            ),
                            label: Text(
                              'Réinitialiser',
                              style: TextStyle(
                                color: (isCustom || report != null) ? Catppuccin.red : Catppuccin.surface1,
                                fontSize: 12.5,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: (isCustom || report != null) ? Catppuccin.red : Catppuccin.surface0,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
                    ],
                  ),
                ),

                // 2. QUOTAS & SÉRIE QUOTIDIENNE
                SettingsSectionCard(
                  emoji: '🎯',
                  title: 'Quotas & Série quotidienne',
                  subtitle:
                      'Streak ≥ ${settings.minCardsForStreak} cartes · ${settings.dailyReviewCardsLimit == 0 ? "Illimité" : "${settings.dailyReviewCardsLimit} rév./j"}',
                  backgroundColor: const Color(0xFF1A2925),
                  borderColor: const Color(0xFF4B8269),
                  accentColor: Catppuccin.green,
                  isExpanded: _expandedSections.contains('quotas'),
                  isLast: false,
                  onToggle: () => _toggleSection('quotas'),
                  child: Builder(
                    builder: (context) {
                      final settingsProvider = settings;
                      final newLimit = settingsProvider.dailyNewCardsLimit;
                      final revLimit = settingsProvider.dailyReviewCardsLimit;
                      final minNew = settingsProvider.dailyMinNewCards;
                      final streakThreshold = settingsProvider.minCardsForStreak;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Text('🎯', style: TextStyle(fontSize: 22)),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Limites Quotidiennes',
                                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                ),
                              ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Contrôle le nombre maximum de nouvelles cartes jamais vues et le volume total de révisions proposés chaque jour (0 = illimité).',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 16),

                    // Nouvelles cartes / jour
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Nouvelles cartes / jour',
                          style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.sky.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Catppuccin.sky, width: 1.5),
                          ),
                          child: Text(
                            newLimit <= 0 ? '∞ Illimité' : '$newLimit / j',
                            style: const TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: newLimit.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      activeColor: Catppuccin.sky,
                      inactiveColor: Catppuccin.surface0,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        final rounded = (val / 5).round() * 5;
                        settingsProvider.setDailyNewCardsLimit(rounded);
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildQuotaPresetChip(currentValue: newLimit, targetValue: 10, label: '10', accent: Catppuccin.sky, onTap: settingsProvider.setDailyNewCardsLimit),
                        _buildQuotaPresetChip(currentValue: newLimit, targetValue: 20, label: '20 🎯', accent: Catppuccin.sky, onTap: settingsProvider.setDailyNewCardsLimit),
                        _buildQuotaPresetChip(currentValue: newLimit, targetValue: 35, label: '35', accent: Catppuccin.sky, onTap: settingsProvider.setDailyNewCardsLimit),
                        _buildQuotaPresetChip(currentValue: newLimit, targetValue: 50, label: '50', accent: Catppuccin.sky, onTap: settingsProvider.setDailyNewCardsLimit),
                        _buildQuotaPresetChip(currentValue: newLimit, targetValue: 0, label: '∞', accent: Catppuccin.sky, onTap: settingsProvider.setDailyNewCardsLimit),
                      ],
                    ),

                    const SizedBox(height: 18),
                    const Divider(color: Catppuccin.surface0),
                    const SizedBox(height: 14),

                    // Révisions totales / jour
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Révisions totales / jour',
                          style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Catppuccin.blue, width: 1.5),
                          ),
                          child: Text(
                            revLimit <= 0 ? '∞ Illimité' : '$revLimit / j',
                            style: const TextStyle(color: Catppuccin.blue, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: revLimit.toDouble().clamp(0, 200),
                      min: 0,
                      max: 200,
                      divisions: 40,
                      activeColor: Catppuccin.blue,
                      inactiveColor: Catppuccin.surface0,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        final rounded = (val / 5).round() * 5;
                        settingsProvider.setDailyReviewCardsLimit(rounded);
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildQuotaPresetChip(currentValue: revLimit, targetValue: 25, label: '25', accent: Catppuccin.blue, onTap: settingsProvider.setDailyReviewCardsLimit),
                        _buildQuotaPresetChip(currentValue: revLimit, targetValue: 50, label: '50 🎯', accent: Catppuccin.blue, onTap: settingsProvider.setDailyReviewCardsLimit),
                        _buildQuotaPresetChip(currentValue: revLimit, targetValue: 100, label: '100', accent: Catppuccin.blue, onTap: settingsProvider.setDailyReviewCardsLimit),
                        _buildQuotaPresetChip(currentValue: revLimit, targetValue: 150, label: '150', accent: Catppuccin.blue, onTap: settingsProvider.setDailyReviewCardsLimit),
                        _buildQuotaPresetChip(currentValue: revLimit, targetValue: 0, label: '∞', accent: Catppuccin.blue, onTap: settingsProvider.setDailyReviewCardsLimit),
                      ],
                    ),

                    const SizedBox(height: 18),
                    const Divider(color: Catppuccin.surface0),
                    const SizedBox(height: 14),

                    // Minimum nouvelles cartes / jour
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Min. nouvelles cartes / jour',
                            style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.mauve.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Catppuccin.mauve, width: 1.5),
                          ),
                          child: Text(
                            minNew <= 0 ? '0 (off)' : '$minNew min / j',
                            style: const TextStyle(color: Catppuccin.mauve, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Place ces nouvelles cartes dès le début de ta 1ère session du jour (si disponibles).',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 11.5),
                    ),
                    Slider(
                      value: minNew.toDouble().clamp(0, 50),
                      min: 0,
                      max: 50,
                      divisions: 50,
                      activeColor: Catppuccin.mauve,
                      inactiveColor: Catppuccin.surface0,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        settingsProvider.setDailyMinNewCards(val.round());
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildQuotaPresetChip(currentValue: minNew, targetValue: 0, label: '0', accent: Catppuccin.mauve, onTap: settingsProvider.setDailyMinNewCards),
                        _buildQuotaPresetChip(currentValue: minNew, targetValue: 5, label: '5', accent: Catppuccin.mauve, onTap: settingsProvider.setDailyMinNewCards),
                        _buildQuotaPresetChip(currentValue: minNew, targetValue: 10, label: '10 ✨', accent: Catppuccin.mauve, onTap: settingsProvider.setDailyMinNewCards),
                        _buildQuotaPresetChip(currentValue: minNew, targetValue: 20, label: '20', accent: Catppuccin.mauve, onTap: settingsProvider.setDailyMinNewCards),
                      ],
                    ),

                    const SizedBox(height: 18),
                    const Divider(color: Catppuccin.surface0),
                    const SizedBox(height: 14),

                    // Validation de la streak
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Validation de la streak',
                            style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.peach.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Catppuccin.peach, width: 1.5),
                          ),
                          child: Text(
                            '$streakThreshold ${streakThreshold == 1 ? 'carte' : 'cartes'} / j',
                            style: const TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Nombre minimal de cartes révisées dans la journée pour allumer ta flamme 🔥.',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 11.5),
                    ),
                    Slider(
                      value: streakThreshold.toDouble().clamp(1, 50),
                      min: 1,
                      max: 50,
                      divisions: 49,
                      activeColor: Catppuccin.peach,
                      inactiveColor: Catppuccin.surface0,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        settingsProvider.setMinCardsForStreak(val.round());
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildQuotaPresetChip(currentValue: streakThreshold, targetValue: 1, label: '1 🎯', accent: Catppuccin.peach, onTap: settingsProvider.setMinCardsForStreak),
                        _buildQuotaPresetChip(currentValue: streakThreshold, targetValue: 5, label: '5', accent: Catppuccin.peach, onTap: settingsProvider.setMinCardsForStreak),
                        _buildQuotaPresetChip(currentValue: streakThreshold, targetValue: 10, label: '10', accent: Catppuccin.peach, onTap: settingsProvider.setMinCardsForStreak),
                        _buildQuotaPresetChip(currentValue: streakThreshold, targetValue: 20, label: '20', accent: Catppuccin.peach, onTap: settingsProvider.setMinCardsForStreak),
                        _buildQuotaPresetChip(currentValue: streakThreshold, targetValue: 30, label: '30', accent: Catppuccin.peach, onTap: settingsProvider.setMinCardsForStreak),
                      ],
                    ),
                  ],
                );
              },
            ),
                ),

                // 3. MODES D'ENTRAÎNEMENT & SWIPES
                SettingsSectionCard(
                  emoji: '⚡',
                  title: 'Modes d\'entraînement & Swipes',
                  subtitle: 'QCM ${qcmSec}s · Time Attack $taLabel · Gestes',
                  backgroundColor: const Color(0xFF2B221D),
                  borderColor: const Color(0xFF8C6249),
                  accentColor: Catppuccin.peach,
                  isExpanded: _expandedSections.contains('modes'),
                  isLast: false,
                  onToggle: () => _toggleSection('modes'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- MODE QCM (DURÉE BONNE RÉPONSE) ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final duration = settingsProvider.qcmGoodAnswerDuration;
                          final durationLabel = '${duration.toStringAsFixed(1)}s';

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('⏱️', style: TextStyle(fontSize: 22)),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'QCM : Affichage Bonne Réponse',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Catppuccin.peach.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Catppuccin.peach, width: 2),
                                    ),
                                    child: Text(
                                      durationLabel,
                                      style: const TextStyle(
                                        color: Catppuccin.peach,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Durée d\'affichage en grand format de la bonne réponse en bas de l\'écran avant d\'enchaîner sur la carte suivante.',
                                style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                              ),
                              const SizedBox(height: 14),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: Catppuccin.peach,
                                  inactiveTrackColor: Catppuccin.surface0,
                                  thumbColor: Catppuccin.peach,
                                  overlayColor: Catppuccin.peach.withValues(alpha: 0.2),
                                ),
                                child: Slider(
                                  value: duration,
                                  min: 0.5,
                                  max: 3.0,
                                  divisions: 25,
                                  label: durationLabel,
                                  onChanged: (val) {
                                    HapticFeedback.selectionClick();
                                    settingsProvider.setQcmGoodAnswerDuration(val);
                                  },
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _buildQcmDurationChip(context, settingsProvider, 0.5, '0.5s ⚡'),
                                  _buildQcmDurationChip(context, settingsProvider, 1.0, '1.0s (défaut) 🎯'),
                                  _buildQcmDurationChip(context, settingsProvider, 1.5, '1.5s 📖'),
                                  _buildQcmDurationChip(context, settingsProvider, 2.0, '2.0s 🧘'),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      const Divider(color: Catppuccin.surface0),
                      const SizedBox(height: 14),

                      // --- MODE TIME ATTACK (DURÉES & MAUVAISE RÉPONSE) ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final initialSec = settingsProvider.timeAttackInitialSeconds;
                          final bonusSec = settingsProvider.timeAttackBonusSeconds;
                          final initialLabel = settingsProvider.formatTimeAttackInitialLabel();
                          final wrongMode = settingsProvider.timeAttackWrongAnswerMode;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('⚡', style: TextStyle(fontSize: 22)),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Mode Time Attack',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Catppuccin.peach.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Catppuccin.peach, width: 1.5),
                                    ),
                                    child: Text(
                                      '$initialLabel • +${bonusSec}s',
                                      style: const TextStyle(
                                        color: Catppuccin.peach,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Configure le chronomètre initial, le bonus gagné et le comportement en cas de mauvaise réponse.',
                                style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'En cas de mauvaise réponse',
                                style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final m in TimeAttackWrongAnswerMode.values)
                                    ChoiceChip(
                                      label: Text(
                                        m == TimeAttackWrongAnswerMode.nextCard
                                            ? 'Passer à la suivante'
                                            : 'Réessayer jusqu\'à trouver',
                                      ),
                                      selected: wrongMode == m,
                                      selectedColor: Catppuccin.peach,
                                      backgroundColor: Catppuccin.surface0,
                                      labelStyle: TextStyle(
                                        color: wrongMode == m
                                            ? Catppuccin.crust
                                            : Catppuccin.text,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                      onSelected: (_) {
                                        HapticFeedback.selectionClick();
                                        settingsProvider.setTimeAttackWrongAnswerMode(m);
                                      },
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                wrongMode == TimeAttackWrongAnswerMode.retryUntilCorrect
                                    ? 'En mode Réessayer, un échec enregistre « À revoir » dès le 1er essai et te laisse trouver la bonne réponse.'
                                    : 'Passe directement à la carte suivante après affichage de la bonne réponse.',
                                style: const TextStyle(color: Catppuccin.subtext, fontSize: 12, height: 1.35),
                              ),
                              const SizedBox(height: 16),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Durée initiale',
                                    style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    initialLabel,
                                    style: const TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.w900, fontSize: 13.5),
                                  ),
                                ],
                              ),
                              Slider(
                                value: initialSec.toDouble().clamp(30, 300),
                                min: 30,
                                max: 300,
                                divisions: 18,
                                activeColor: Catppuccin.peach,
                                inactiveColor: Catppuccin.surface0,
                                onChanged: (val) {
                                  HapticFeedback.selectionClick();
                                  final rounded = (val / 15).round() * 15;
                                  settingsProvider.setTimeAttackInitialSeconds(rounded);
                                },
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _buildQuotaPresetChip(currentValue: initialSec, targetValue: 60, label: '1 min', accent: Catppuccin.peach, onTap: settingsProvider.setTimeAttackInitialSeconds),
                                  _buildQuotaPresetChip(currentValue: initialSec, targetValue: 120, label: '2 min 🎯', accent: Catppuccin.peach, onTap: settingsProvider.setTimeAttackInitialSeconds),
                                  _buildQuotaPresetChip(currentValue: initialSec, targetValue: 180, label: '3 min', accent: Catppuccin.peach, onTap: settingsProvider.setTimeAttackInitialSeconds),
                                  _buildQuotaPresetChip(currentValue: initialSec, targetValue: 300, label: '5 min', accent: Catppuccin.peach, onTap: settingsProvider.setTimeAttackInitialSeconds),
                                ],
                              ),

                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Bonus bonne réponse',
                                    style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    '+${bonusSec}s',
                                    style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.w900, fontSize: 13.5),
                                  ),
                                ],
                              ),
                              Slider(
                                value: bonusSec.toDouble().clamp(0, 30),
                                min: 0,
                                max: 30,
                                divisions: 30,
                                activeColor: Catppuccin.green,
                                inactiveColor: Catppuccin.surface0,
                                onChanged: (val) {
                                  HapticFeedback.selectionClick();
                                  settingsProvider.setTimeAttackBonusSeconds(val.round());
                                },
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _buildQuotaPresetChip(currentValue: bonusSec, targetValue: 0, label: '+0s', accent: Catppuccin.green, onTap: settingsProvider.setTimeAttackBonusSeconds),
                                  _buildQuotaPresetChip(currentValue: bonusSec, targetValue: 5, label: '+5s', accent: Catppuccin.green, onTap: settingsProvider.setTimeAttackBonusSeconds),
                                  _buildQuotaPresetChip(currentValue: bonusSec, targetValue: 10, label: '+10s 🎯', accent: Catppuccin.green, onTap: settingsProvider.setTimeAttackBonusSeconds),
                                  _buildQuotaPresetChip(currentValue: bonusSec, targetValue: 15, label: '+15s', accent: Catppuccin.green, onTap: settingsProvider.setTimeAttackBonusSeconds),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      const Divider(color: Catppuccin.surface0),
                      const SizedBox(height: 14),

                      // --- GESTES DE SWIPE CONFIGURABLES ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final mapping = settingsProvider.swipeMapping;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Text('👆', style: TextStyle(fontSize: 22)),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Gestes de Swipe',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  TextButton.icon(
                                    onPressed: mapping == SwipeMapping.defaults
                                        ? null
                                        : () {
                                            HapticFeedback.lightImpact();
                                            settingsProvider.resetSwipeMapping();
                                          },
                                    icon: const Icon(Icons.restart_alt, size: 16),
                                    label: const Text('Par défaut', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  TextButton.icon(
                                    onPressed: mapping.isAllDisabled
                                        ? null
                                        : () {
                                            HapticFeedback.lightImpact();
                                            settingsProvider.disableAllSwipes();
                                          },
                                    icon: const Icon(Icons.block_rounded, size: 16),
                                    label: const Text('Tout désactiver', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Associe chaque direction de swipe à une réponse FSRS, ou choisis « Aucun » pour la désactiver. Choisir une note déjà attribuée échange les deux directions.',
                                style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                              ),
                              const SizedBox(height: 14),
                              for (final dir in const [
                                SwipeDirection.right,
                                SwipeDirection.left,
                                SwipeDirection.up,
                                SwipeDirection.down,
                              ])
                                _buildSwipeMappingRow(context, settingsProvider, dir),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // 4. INTERFACE & AFFICHAGE
                SettingsSectionCard(
                  emoji: '🎨',
                  title: 'Interface & Affichage',
                  subtitle: '${settings.dashboardStatCount} stats accueil · $orientLabel',
                  backgroundColor: const Color(0xFF18262E),
                  borderColor: const Color(0xFF4B8696),
                  accentColor: Catppuccin.sky,
                  isExpanded: _expandedSections.contains('display'),
                  isLast: false,
                  onToggle: () => _toggleSection('display'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- STATISTIQUES DE L'ACCUEIL (1..3 SLOTS CONFIGURABLES) ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final count = settingsProvider.dashboardStatCount;
                          final slots = settingsProvider.dashboardStatSlots;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Text('🏠', style: TextStyle(fontSize: 22)),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Statistiques de l\'Accueil',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Choisis d\'afficher 1, 2 ou 3 statistiques sur ta carte Progression et personnalise chaque emplacement.',
                      style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (int n = 1; n <= 3; n++)
                          _buildQuotaPresetChip(
                            currentValue: count,
                            targetValue: n,
                            label: '$n ${n == 1 ? 'stat' : 'stats'}',
                            accent: Catppuccin.sky,
                            onTap: settingsProvider.setDashboardStatCount,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    for (int i = 0; i < count; i++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Catppuccin.crust,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Catppuccin.surface0),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Slot ${i + 1}',
                              style: const TextStyle(
                                color: Catppuccin.subtext,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<DashboardStatType>(
                                  isExpanded: true,
                                  value: slots[i],
                                  dropdownColor: Catppuccin.mantle,
                                  style: const TextStyle(
                                    color: Catppuccin.sky,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                  ),
                                  items: [
                                    for (final type in DashboardStatType.values)
                                      DropdownMenuItem<DashboardStatType>(
                                        value: type,
                                        child: Text(
                                          '${type.emoji} ${type.label}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (next) {
                                    if (next != null) {
                                      HapticFeedback.selectionClick();
                                      settingsProvider.setDashboardStatSlot(i, next);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
                      const SizedBox(height: 18),
                      const Divider(color: Catppuccin.surface0),
                      const SizedBox(height: 14),

                      // --- ORIENTATION DE L'ÉCRAN (VERROUILLAGE ROTATION) ---
                      Builder(
                        builder: (context) {
                          final settingsProvider = settings;
                          final mode = settingsProvider.screenOrientationMode;
                          final isLocked = settingsProvider.isOrientationLocked;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('📱', style: TextStyle(fontSize: 22)),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Orientation de l\'écran',
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                                    ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (isLocked ? Catppuccin.mauve : Catppuccin.green).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isLocked ? Catppuccin.mauve : Catppuccin.green,
                            ),
                          ),
                          child: Text(
                            isLocked ? 'Verrouillée' : 'Libre',
                            style: TextStyle(
                              color: isLocked ? Catppuccin.mauve : Catppuccin.green,
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        settingsProvider.setScreenOrientationMode(
                          isLocked ? ScreenOrientationMode.auto : ScreenOrientationMode.portraitUp,
                        );
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Verrouiller la rotation',
                                  style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isLocked
                                      ? 'Sens fixé : ${mode.label}'
                                      : 'L\'écran tourne automatiquement selon l\'appareil.',
                                  style: const TextStyle(color: Catppuccin.subtext, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Switch(
                            activeThumbColor: Catppuccin.mauve,
                            value: isLocked,
                            onChanged: (lock) {
                              HapticFeedback.selectionClick();
                              settingsProvider.setScreenOrientationMode(
                                lock ? ScreenOrientationMode.portraitUp : ScreenOrientationMode.auto,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    if (isLocked) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in const [
                            ScreenOrientationMode.portraitUp,
                            ScreenOrientationMode.portraitAny,
                            ScreenOrientationMode.landscapeLeft,
                            ScreenOrientationMode.landscapeRight,
                            ScreenOrientationMode.landscapeBoth,
                          ])
                            ChoiceChip(
                              label: Text(
                                option.label,
                                style: TextStyle(
                                  color: mode == option ? Catppuccin.crust : Catppuccin.text,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              selected: mode == option,
                              selectedColor: Catppuccin.mauve,
                              backgroundColor: Catppuccin.crust,
                              side: BorderSide(
                                color: mode == option ? Catppuccin.mauve : Catppuccin.surface0,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                settingsProvider.setScreenOrientationMode(option);
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
                    ],
                  ),
                ),

                // 5. SAUVEGARDE & MIROIR JSON
                SettingsSectionCard(
                  emoji: '📦',
                  title: 'Sauvegarde & Miroir JSON',
                  subtitle: 'Export / Import JSON v5 & dossier miroir',
                  backgroundColor: const Color(0xFF1B2234),
                  borderColor: const Color(0xFF4E6AA8),
                  accentColor: Catppuccin.blue,
                  isExpanded: _expandedSections.contains('backup'),
                  isLast: false,
                  onToggle: () => _toggleSection('backup'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Text('📦', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Sauvegarde & Migrations (JSON v5)',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                            ),
                          ),
                        ],
                      ),
                const SizedBox(height: 12),
                const Text(
                  'Exporte ou importe l\'intégralité de tes paquets, cartes, FSRS, historique d\'échecs et stats dans un fichier JSON universel.',
                  style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: KawaiiButton(
                        height: 48,
                        onPressed: () => _handleExportJson(context),
                        child: const Text('Exporter JSON 📤'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: KawaiiButton.secondary(
                        height: 48,
                        onPressed: () => _handleImportJson(context),
                        child: const Text('Importer JSON 📥'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Catppuccin.surface0.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Catppuccin.green.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('🛡️', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 6),
                          Text(
                            'Protection Migrations (Schéma v${mirror.schemaVersion})',
                            style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.w900, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _buildMirrorStatusRow('Miroir interne + rotation .prev.json', mirror.internalOk),
                      _buildMirrorStatusRow(
                        'Miroir Download/KawaiiFlashcards/',
                        mirror.downloadOk,
                        error: mirror.downloadError,
                      ),
                      _buildMirrorStatusRow('Miroir stockage externe Android', mirror.externalOk),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                KawaiiButton.secondary(
                  height: 44,
                  onPressed: () => _handleRestoreExternalMirror(context),
                  child: const Text('Restaurer miroir Download 🔄', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),

                // 6. NOTIFICATIONS & À PROPOS
                SettingsSectionCard(
                  emoji: '🔔',
                  title: 'Notifications & À propos',
                  subtitle: 'Rappels quotidiens · Kawaii Flashcards v1.9.0',
                  backgroundColor: const Color(0xFF2A1D28),
                  borderColor: const Color(0xFF874D66),
                  accentColor: Catppuccin.pink,
                  isExpanded: _expandedSections.contains('about'),
                  isLast: true,
                  onToggle: () => _toggleSection('about'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Text('🔔', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Rappels Streak & FSRS',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'L\'application veille sur ta série 🔥 (rappel quotidien et alerte d\'urgence si 1 jour est sauté) et planifie des alertes quand des cartes arrivent à échéance selon ton rythme FSRS, sans vider la batterie.',
                        style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      KawaiiButton.secondary(
                        height: 48,
                        onPressed: () async {
                          await NotificationService().requestPermissions();
                          await NotificationService().showTestNotification();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                backgroundColor: Catppuccin.mantle,
                                content: Text('⚡ Notification de test envoyée !', style: TextStyle(color: Catppuccin.green)),
                              ),
                            );
                          }
                        },
                        child: const Text('Envoyer une notification test 🔔'),
                      ),
                      const SizedBox(height: 18),
                      const Divider(color: Catppuccin.surface0),
                      const SizedBox(height: 14),
                      const Row(
                        children: [
                          Text('⚡', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 10),
                          Text(
                            'À propos',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Catppuccin.text),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Kawaii Flashcards v1.9.0\n'
                        '• Réglages & Mes Paquets en cartes intercalaires empilées\n'
                        '• Time Attack configurable (Passer ou Réessayer jusqu\'à trouver)\n'
                        '• Objectifs progressifs & correction du % dans les Statistiques\n'
                        '• Auto-optimisation FSRS-4.5 (style Anki) + Migrations Zéro-Perte v5',
                        style: TextStyle(color: Catppuccin.subtext, fontSize: 13, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSwipeMappingRow(
    BuildContext context,
    SettingsProvider settings,
    SwipeDirection dir,
  ) {
    final currentRating = settings.swipeMapping.ratingFor(dir);
    final accent = SwipeMapping.ratingColor(currentRating);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Catppuccin.crust,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Catppuccin.surface0,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              SwipeMapping.arrowForDirection(dir),
              style: const TextStyle(
                color: Catppuccin.sky,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              SwipeMapping.directionLabel(dir),
              style: const TextStyle(
                color: Catppuccin.text,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: currentRating,
              dropdownColor: Catppuccin.mantle,
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
              items: [
                for (int r = 0; r <= 4; r++)
                  DropdownMenuItem<int>(
                    value: r,
                    child: Text(
                      '${SwipeMapping.ratingEmoji(r)} ${SwipeMapping.ratingLabel(r)}',
                      style: TextStyle(
                        color: SwipeMapping.ratingColor(r),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
              onChanged: (newRating) {
                if (newRating != null) {
                  HapticFeedback.selectionClick();
                  settings.assignSwipeDirection(dir, newRating);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleManualOptimize(
    BuildContext context,
    StorageService storage,
    SettingsProvider settingsProvider,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isOptimizing = true);
    try {
      final now = DateTime.now();
      final outcome = await FsrsOptimizerService.optimizeInBackground(
        storage.reviewLogs,
        currentWeights: settingsProvider.fsrsWeights,
        now: now,
      );

      if (!mounted) return;

      if (outcome.status == FsrsOptimizationStatus.insufficientData) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: Catppuccin.mantle,
            duration: const Duration(seconds: 4),
            content: Text(
              '📊 Pas encore assez de données (${outcome.totalReviews}/${FsrsOptimizerService.minTotalReviews} révisions, ${outcome.multiDayTransitions}/${FsrsOptimizerService.minMultiDayTransitions} multi-jours). Continue à réviser !',
              style: const TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.bold),
            ),
          ),
        );
        return;
      }

      final report = outcome.report!;
      await settingsProvider.applyOptimizationReport(
        report,
        sundayKey: SettingsProvider.sundayKeyForDate(now),
      );
      if (!mounted) return;

      messenger.showSnackBar(
        SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: const Duration(seconds: 4),
          content: Text(
            report.improved
                ? '✨ Poids FSRS optimisés ! Log-Loss ${report.logLossBefore.toStringAsFixed(3)} → ${report.logLossAfter.toStringAsFixed(3)}'
                : '✅ Tes poids actuels sont déjà optimaux (Log-Loss ${report.logLossAfter.toStringAsFixed(3)}).',
            style: TextStyle(
              color: report.improved ? Catppuccin.green : Catppuccin.sky,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOptimizing = false);
      }
    }
  }

  void _showWeightsDialog(BuildContext context, List<double> weights) {
    final formatted = [
      for (int i = 0; i < weights.length; i++)
        'w${i.toString().padLeft(2, '0')} = ${weights[i].toStringAsFixed(5)}',
    ].join('\n');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Paramètres FSRS-4.5 (17 poids)',
          style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        content: SingleChildScrollView(
          child: Container(
            width: double.maxFinite,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Catppuccin.crust,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Catppuccin.surface0),
            ),
            child: SelectableText(
              formatted,
              style: const TextStyle(
                color: Catppuccin.text,
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: weights.map((e) => e.toStringAsFixed(5)).join(', ')));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  backgroundColor: Catppuccin.mantle,
                  content: Text('📋 17 poids copiés dans le presse-papiers.', style: TextStyle(color: Catppuccin.sky)),
                ),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16, color: Catppuccin.sky),
            label: const Text('Copier', style: TextStyle(color: Catppuccin.sky)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer', style: TextStyle(color: Catppuccin.overlay)),
          ),
        ],
      ),
    );
  }

  void _confirmResetWeights(BuildContext context, SettingsProvider settingsProvider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Réinitialiser les poids FSRS ?',
          style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Les 17 poids FSRS-4.5 reviendront aux valeurs standards par défaut. Tes cartes et ton historique de révisions sont conservés.',
          style: TextStyle(color: Catppuccin.subtext, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await settingsProvider.resetFsrsWeights();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Catppuccin.mantle,
                    content: Text(
                      '🔄 Poids FSRS réinitialisés par défaut.',
                      style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              }
            },
            child: const Text('Réinitialiser', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
