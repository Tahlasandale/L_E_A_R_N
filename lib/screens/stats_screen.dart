import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/daily_stats.dart';
import '../providers/deck_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../services/file_saver/file_saver.dart';
import '../theme/catppuccin.dart';
import '../widgets/card_breakdown_pie_card.dart';
import '../widgets/stats_objectives_card.dart';
import '../widgets/stats_story_card.dart';
import '../widgets/weekly_time_chart_card.dart';

class StatsScreen extends StatefulWidget {
  final DateTime? nowOverride;
  final Future<void> Function(Uint8List pngBytes, String fileName)? onShareStoryOverride;

  const StatsScreen({
    super.key,
    this.nowOverride,
    this.onShareStoryOverride,
  });

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  DailyStatsEntry? _selectedDay;
  bool _isSharing = false;

  Color _heatmapColor(int level) {
    switch (level) {
      case -1:
        return Catppuccin.surface1.withValues(alpha: 0.75);
      case 1:
        return Catppuccin.green.withValues(alpha: 0.25);
      case 2:
        return Catppuccin.green.withValues(alpha: 0.48);
      case 3:
        return Catppuccin.green.withValues(alpha: 0.72);
      case 4:
        return Catppuccin.green;
      default:
        return Catppuccin.surface0.withValues(alpha: 0.65);
    }
  }

  @override
  Widget build(BuildContext context) {
    final statsProvider = Provider.of<StatsProvider>(context);
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final streakProvider = Provider.of<StreakProvider>(context);
    DeckProvider? deckProvider;
    try {
      deckProvider = Provider.of<DeckProvider>(context);
    } catch (_) {}

    final refNow = widget.nowOverride ?? DateTime.now();
    final today = statsProvider.getStatsForDate(refNow);
    final breakdown = deckProvider?.getActiveCardBreakdown(refNow) ??
        const CardBreakdownStats(
          totalCards: 0,
          unseenCards: 0,
          knownCards: 0,
          toReviewCards: 0,
        );
    final newLimit = settingsProvider.dailyNewCardsLimit;
    final revLimit = settingsProvider.dailyReviewCardsLimit;

    final int accuracyPercent = (today.reviewedCount > 0
            ? today.accuracy * 100
            : statsProvider.last7DaysAccuracyFor(refNow) * 100)
        .round();

    final bestTA = max(
      statsProvider.allTimeBestTimeAttackScore,
      settingsProvider.bestTimeAttackScore,
    );
    final bestQcm = max(
      statsProvider.allTimeBestQcmStreak,
      settingsProvider.bestQcmStreak,
    );
    final streakThreshold = settingsProvider.minCardsForStreak;

    const int weeks = 14;
    final gridEntries = statsProvider.getHeatmapEntries(weeks: weeks, nowOverride: refNow);
    final selected = _selectedDay ?? today;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Statistiques 📊',
          style: TextStyle(fontWeight: FontWeight.w900, color: Catppuccin.sky),
        ),
        actions: [
          IconButton(
            icon: _isSharing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Catppuccin.sky),
                  )
                : const Icon(Icons.share_rounded, color: Catppuccin.sky),
            tooltip: 'Partager en Story 📸',
            onPressed: _isSharing
                ? null
                : () => _shareStatsStory(
                      refNow: refNow,
                      today: today,
                      accuracyPercent: accuracyPercent,
                      bestTimeAttackScore: bestTA,
                      bestQcmStreak: bestQcm,
                      heatmapEntries: gridEntries,
                      statsProvider: statsProvider,
                      streakProvider: streakProvider,
                      settingsProvider: settingsProvider,
                    ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18.0),
        children: [
          // --- BENTO 2x2 KPI GRID ---
          Row(
            children: [
              Expanded(
                child: _buildBentoCard(
                  emoji: '🎯',
                  title: 'Quotas du jour',
                  accent: Catppuccin.blue,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildQuotaRow(
                        label: 'Révisions',
                        value: today.reviewedCount,
                        limit: revLimit,
                        color: Catppuccin.blue,
                      ),
                      const SizedBox(height: 8),
                      _buildQuotaRow(
                        label: 'Nouvelles',
                        value: today.newCardsCount,
                        limit: newLimit,
                        color: Catppuccin.sky,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildBentoCard(
                  emoji: '✨',
                  title: 'Précision',
                  accent: Catppuccin.green,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$accuracyPercent%',
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.green,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        today.reviewedCount > 0
                            ? '${today.reviewedCount} carte(s) aujourd\'hui'
                            : 'Moyenne sur 7 jours',
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildBentoCard(
                  emoji: streakProvider.currentStreak > 0 ? '🔥' : '❄️',
                  title: 'Série',
                  accent: Catppuccin.peach,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${streakProvider.currentStreak} j',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.peach,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        !streakProvider.reviewedToday && settingsProvider.minCardsForStreak > 1
                            ? 'Record : ${streakProvider.bestStreak} j 🏆 • ${today.reviewedCount}/${settingsProvider.minCardsForStreak} auj.'
                            : 'Record : ${streakProvider.bestStreak} j 🏆',
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildBentoCard(
                  emoji: '⏱️',
                  title: 'Time Attack',
                  accent: Catppuccin.mauve,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$bestTA pts',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.mauve,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Auj. : ${today.bestTimeAttackScore} pts',
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildBentoCard(
                  emoji: '🎯',
                  title: 'Série QCM',
                  accent: Catppuccin.sky,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '×$bestQcm',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.sky,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Auj. : ×${today.bestQcmStreak}',
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildBentoCard(
                  emoji: '🏆',
                  title: 'Boss vaincus',
                  accent: Catppuccin.lavender,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${statsProvider.totalBossDefeated}',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Catppuccin.lavender,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        today.bossCompleted ? 'Auj. : Vaincu 🏆' : 'Auj. : En attente',
                        style: const TextStyle(
                          color: Catppuccin.subtext,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // --- CAMEMBERT RÉPARTITION GLOBALE DES CARTES ---
          CardBreakdownPieCard(stats: breakdown),

          const SizedBox(height: 20),

          // --- DIAGRAMME TEMPS PASSÉ (7 DERNIERS JOURS) ---
          WeeklyTimeChartCard(
            entries: statsProvider.getLastNDaysEntries(7, nowOverride: refNow),
            averageSeconds: statsProvider.last7DaysAverageTimeSeconds(refNow),
            totalSeconds: statsProvider.last7DaysTotalTimeSeconds(refNow),
            todaySeconds: today.timeSpentSeconds,
          ),

          const SizedBox(height: 20),

          // --- OBJECTIFS PROGRESSIFS ---
          StatsObjectivesCard(
            bestStreak: streakProvider.bestStreak,
            totalReviews: statsProvider.totalReviewsAllTime,
            knownCards: breakdown.knownCards,
            bestQcmStreak: bestQcm,
            bestTimeAttackScore: bestTA,
          ),

          const SizedBox(height: 20),

          // --- HEATMAP ACTIVITÉ STYLE GITHUB ---
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Catppuccin.mantle,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Catppuccin.surface0, width: 2.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('🟩', style: TextStyle(fontSize: 18)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Activité (98 derniers jours)',
                        style: TextStyle(
                          color: Catppuccin.text,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Text(
                      '${statsProvider.totalReviewsAllTime} total',
                      style: const TextStyle(
                        color: Catppuccin.green,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 8, top: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SizedBox(height: 16, child: Text('L', style: TextStyle(color: Catppuccin.overlay, fontSize: 10))),
                          SizedBox(height: 4),
                          SizedBox(height: 16),
                          SizedBox(height: 4),
                          SizedBox(height: 16, child: Text('M', style: TextStyle(color: Catppuccin.overlay, fontSize: 10))),
                          SizedBox(height: 4),
                          SizedBox(height: 16),
                          SizedBox(height: 4),
                          SizedBox(height: 16, child: Text('V', style: TextStyle(color: Catppuccin.overlay, fontSize: 10))),
                          SizedBox(height: 4),
                          SizedBox(height: 16),
                          SizedBox(height: 4),
                          SizedBox(height: 16, child: Text('D', style: TextStyle(color: Catppuccin.overlay, fontSize: 10))),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Row(
                          children: List.generate(weeks, (w) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Column(
                                children: List.generate(7, (d) {
                                  final entry = gridEntries[w * 7 + d];
                                  final isSelected = entry.dateKey == selected.dateKey;
                                  return GestureDetector(
                                    onTap: () => setState(() => _selectedDay = entry),
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      margin: const EdgeInsets.only(bottom: 4),
                                      decoration: BoxDecoration(
                                        color: _heatmapColor(
                                          entry.intensityLevelForThreshold(streakThreshold),
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        border: isSelected
                                            ? Border.all(color: Catppuccin.sky, width: 1.8)
                                            : entry.bossCompleted
                                                ? Border.all(color: Catppuccin.yellow, width: 1.2)
                                                : null,
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('Moins', style: TextStyle(color: Catppuccin.overlay, fontSize: 10)),
                    const SizedBox(width: 6),
                    for (final lvl in [
                      0,
                      if (streakThreshold > 1) -1,
                      1,
                      2,
                      3,
                      4,
                    ])
                      Container(
                        width: 11,
                        height: 11,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(
                          color: _heatmapColor(lvl),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    const SizedBox(width: 3),
                    const Text('Plus', style: TextStyle(color: Catppuccin.overlay, fontSize: 10)),
                    const Spacer(),
                    Text(
                      'Seuil : $streakThreshold/j',
                      style: const TextStyle(
                        color: Catppuccin.subtext,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Catppuccin.crust,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Catppuccin.surface0),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '📅 ${selected.dateKey} : ${selected.reviewedCount} rév. • ${selected.newCardsCount} nouv.',
                          style: const TextStyle(
                            color: Catppuccin.text,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (selected.bossCompleted)
                        const Text('🏆 Boss', style: TextStyle(color: Catppuccin.yellow, fontSize: 11.5, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // --- RÉPARTITION DES 4 NOTES AUJOURD'HUI ---
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Catppuccin.mantle,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Catppuccin.surface0, width: 2.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Répartition des notes (aujourd\'hui)',
                  style: TextStyle(
                    color: Catppuccin.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 14),
                _buildRatingsBar(today),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _buildLegendDot('À revoir (${today.againCount})', Catppuccin.red),
                    _buildLegendDot('Trop dur (${today.hardCount})', Catppuccin.peach),
                    _buildLegendDot('Je sais (${today.goodCount})', Catppuccin.green),
                    _buildLegendDot('Trop facile (${today.easyCount})', Catppuccin.blue),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // --- TROPHÉES BOSS & TOTAL ---
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Catppuccin.mantle,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Catppuccin.mauve.withValues(alpha: 0.6), width: 2.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Catppuccin.crust,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Catppuccin.mauve, width: 2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/boss/boss_mascot.png',
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const Center(child: Text('⚔️', style: TextStyle(fontSize: 26))),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Duels Boss de fin de journée',
                        style: TextStyle(
                          color: Catppuccin.mauve,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Boss vaincus au total : ${statsProvider.totalBossDefeated} 🏆',
                        style: const TextStyle(color: Catppuccin.text, fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        today.bossCompleted
                            ? '✅ Boss du jour déjà terrassé !'
                            : '⚔️ Boss du jour prêt en fin de quota.',
                        style: TextStyle(
                          color: today.bossCompleted ? Catppuccin.green : Catppuccin.subtext,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBentoCard({
    required String emoji,
    required String title,
    required Color accent,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Catppuccin.mantle,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 2.5),
        boxShadow: const [
          BoxShadow(
            color: Catppuccin.surface0,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Catppuccin.subtext,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildQuotaRow({
    required String label,
    required int value,
    required int limit,
    required Color color,
  }) {
    final String limitText = limit <= 0 ? '∞' : '$limit';
    final double ratio = limit <= 0 ? (value > 0 ? 1.0 : 0.0) : (value / limit).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(color: Catppuccin.text, fontSize: 11.5, fontWeight: FontWeight.bold)),
            Text('$value / $limitText', style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w900)),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 5,
            backgroundColor: Catppuccin.surface0,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _buildRatingsBar(DailyStatsEntry today) {
    final total = today.againCount + today.hardCount + today.goodCount + today.easyCount;
    if (total == 0) {
      return Container(
        height: 12,
        decoration: BoxDecoration(
          color: Catppuccin.surface0,
          borderRadius: BorderRadius.circular(8),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 14,
        child: Row(
          children: [
            if (today.againCount > 0)
              Expanded(flex: today.againCount, child: Container(color: Catppuccin.red)),
            if (today.hardCount > 0)
              Expanded(flex: today.hardCount, child: Container(color: Catppuccin.peach)),
            if (today.goodCount > 0)
              Expanded(flex: today.goodCount, child: Container(color: Catppuccin.green)),
            if (today.easyCount > 0)
              Expanded(flex: today.easyCount, child: Container(color: Catppuccin.blue)),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(color: Catppuccin.subtext, fontSize: 11.5, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Future<void> _shareStatsStory({
    required DateTime refNow,
    required DailyStatsEntry today,
    required int accuracyPercent,
    required int bestTimeAttackScore,
    required int bestQcmStreak,
    required List<DailyStatsEntry> heatmapEntries,
    required StatsProvider statsProvider,
    required StreakProvider streakProvider,
    required SettingsProvider settingsProvider,
  }) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);

    OverlayEntry? overlayEntry;
    try {
      final storyKey = GlobalKey();
      final overlay = Overlay.of(context);
      final reviewedToday = streakProvider.reviewedToday ||
          (streakProvider.lastReviewDate != null &&
              streakProvider.daysSinceLastReview(refNow) == 0);

      overlayEntry = OverlayEntry(
        builder: (_) => Positioned(
          left: -4000,
          top: -4000,
          child: Material(
            type: MaterialType.transparency,
            child: RepaintBoundary(
              key: storyKey,
              child: StatsStoryCard(
                date: refNow,
                currentStreak: streakProvider.currentStreak,
                bestStreak: streakProvider.bestStreak,
                todayReviewed: today.reviewedCount,
                todayNewCards: today.newCardsCount,
                accuracyPercent: accuracyPercent,
                bestTimeAttackScore: bestTimeAttackScore,
                bestQcmStreak: bestQcmStreak,
                todayTimeSeconds: today.timeSpentSeconds,
                totalReviewsAllTime: statsProvider.totalReviewsAllTime,
                bossCompletedToday: today.bossCompleted,
                heatmapEntries: heatmapEntries,
                minCardsForStreak: settingsProvider.minCardsForStreak,
                reviewedToday: reviewedToday,
              ),
            ),
          ),
        ),
      );

      overlay.insert(overlayEntry);
      await WidgetsBinding.instance.endOfFrame;

      final boundary = storyKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Impossible de capturer la carte Story.');
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        throw StateError('Encodage PNG impossible.');
      }

      final Uint8List bytes = byteData.buffer.asUint8List();
      final stamp =
          '${refNow.year}-${refNow.month.toString().padLeft(2, '0')}-${refNow.day.toString().padLeft(2, '0')}';
      final fileName = 'kawaii_flashcards_story_$stamp.png';

      if (widget.onShareStoryOverride != null) {
        await widget.onShareStoryOverride!(bytes, fileName);
      } else {
        await FileSaverService.shareBytes(
          fileName: fileName,
          bytes: bytes,
          mimeType: 'image/png',
          subject: 'Mes stats Kawaii Flashcards 📸',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Catppuccin.red,
            content: Text(
              'Impossible de partager la Story : $e',
              style: const TextStyle(color: Catppuccin.crust, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } finally {
      overlayEntry?.remove();
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }
}
