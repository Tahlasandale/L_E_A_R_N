import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/review_item.dart';
import '../providers/deck_provider.dart';
import '../providers/review_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../theme/catppuccin.dart';
import '../widgets/kawaii_button.dart';
import 'csv_io_modal.dart';
import 'qcm_screen.dart';
import 'review_screen.dart';
import 'time_attack_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _isRandomOrder = false;

  void _toggleRandom() {
    setState(() {
      _isRandomOrder = !_isRandomOrder;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Catppuccin.mantle,
        duration: const Duration(seconds: 1),
        content: Text(
          _isRandomOrder
              ? '🔀 Mode Aléatoire ACTIVÉ !'
              : '⬇️ Mode Chronologique ACTIVÉ (urgences d\'abord)',
          style: const TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Future<void> _cycleDirection(SettingsProvider settingsProvider) async {
    HapticFeedback.lightImpact();
    final next = await settingsProvider.cycleCardDirectionMode();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Catppuccin.mantle,
        duration: const Duration(milliseconds: 1000),
        content: Text(
          '${next.emoji} Sens d\'affichage : ${next.label}',
          style: const TextStyle(color: Catppuccin.lavender, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Future<void> _startClassicReview() async {
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    final selectedIds = deckProvider.selectedDeckIds.toList();
    final allDue = deckProvider.getDueCardsForSelected();
    final remainingNewMin = max(0, settingsProvider.dailyMinNewCards - statsProvider.todayNewCardsCount);
    final quotaCards = deckProvider.getDailyDueCardsForSelected(
      dailyNewCardsLimit: settingsProvider.dailyNewCardsLimit,
      dailyReviewCardsLimit: settingsProvider.dailyReviewCardsLimit,
      dailyMinNewCards: settingsProvider.dailyMinNewCards,
      todayNewCardsCount: statsProvider.todayNewCardsCount,
      todayReviewedCount: statsProvider.todayReviewedCount,
    );

    if (quotaCards.isEmpty) {
      final allCards = deckProvider.getAllCardsForSelected();
      if (allCards.isEmpty) {
        _showNoCardsDialog('Aucune carte dans les paquets sélectionnés.');
        return;
      }

      final String title = allDue.isEmpty
          ? '✨ Aucune carte en attente !'
          : '🎯 Quota du jour atteint !';
      final String message = allDue.isEmpty
          ? 'Tu as révisé toutes tes cartes dues. Veux-tu t\'entraîner librement sur les ${allCards.length} cartes sélectionnées ?'
          : 'Tu as déjà atteint ta limite quotidienne (${statsProvider.todayReviewedCount} révisions). Veux-tu continuer en entraînement libre sur les ${allCards.length} cartes sélectionnées ?';

      _showAllCardsOptionDialog(
        title: title,
        message: message,
        onConfirm: () {
          final items = deckProvider.buildReviewItems(
            allCards,
            directionMode: settingsProvider.cardDirectionMode,
          );
          reviewProvider.initSession(
            items: items,
            isRandomOrder: _isRandomOrder,
            directionMode: settingsProvider.cardDirectionMode,
          );
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ReviewScreen(
                isDailyQuotaSession: !statsProvider.todayBossCompleted,
                sessionDeckIds: selectedIds,
              ),
            ),
          );
        },
      );
      return;
    }

    final prioritizeNewCount = quotaCards.take(remainingNewMin).where((c) => c.reps == 0).length;
    final items = deckProvider.buildReviewItems(
      quotaCards,
      directionMode: settingsProvider.cardDirectionMode,
    );
    reviewProvider.initSession(
      items: items,
      isRandomOrder: _isRandomOrder,
      directionMode: settingsProvider.cardDirectionMode,
      prioritizeNewCardsCount: prioritizeNewCount,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewScreen(
          isDailyQuotaSession: true,
          sessionDeckIds: selectedIds,
        ),
      ),
    );
  }

  Future<void> _startQcm() async {
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);
    final reviewProvider = Provider.of<ReviewProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    final selectedIds = deckProvider.selectedDeckIds.toList();
    final allDue = deckProvider.getDueCardsForSelected();
    final remainingNewMin = max(0, settingsProvider.dailyMinNewCards - statsProvider.todayNewCardsCount);
    final quotaCards = deckProvider.getDailyDueCardsForSelected(
      dailyNewCardsLimit: settingsProvider.dailyNewCardsLimit,
      dailyReviewCardsLimit: settingsProvider.dailyReviewCardsLimit,
      dailyMinNewCards: settingsProvider.dailyMinNewCards,
      todayNewCardsCount: statsProvider.todayNewCardsCount,
      todayReviewedCount: statsProvider.todayReviewedCount,
    );

    if (quotaCards.isEmpty) {
      final allCards = deckProvider.getAllCardsForSelected();
      if (allCards.isEmpty) {
        _showNoCardsDialog('Aucune carte dans les paquets sélectionnés.');
        return;
      }

      final String title = allDue.isEmpty
          ? '✨ Aucune carte en attente !'
          : '🎯 Quota du jour atteint !';
      final String message = allDue.isEmpty
          ? 'Tu as révisé toutes tes cartes dues. Veux-tu t\'entraîner librement en QCM sur les ${allCards.length} cartes sélectionnées ?'
          : 'Tu as déjà atteint ta limite quotidienne (${statsProvider.todayReviewedCount} révisions). Veux-tu continuer en QCM libre sur les ${allCards.length} cartes sélectionnées ?';

      _showAllCardsOptionDialog(
        title: title,
        message: message,
        onConfirm: () async {
          final poolCards = await deckProvider.getAllCardsPool();
          final items = deckProvider.buildReviewItems(
            allCards,
            directionMode: settingsProvider.cardDirectionMode,
          );
          reviewProvider.initSession(
            items: items,
            isRandomOrder: _isRandomOrder,
            directionMode: settingsProvider.cardDirectionMode,
          );
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => QcmScreen(
                poolCards: poolCards,
                sessionItems: items,
                isDailyQuotaSession: !statsProvider.todayBossCompleted,
                sessionDeckIds: selectedIds,
              ),
            ),
          );
        },
      );
      return;
    }

    final prioritizeNewCount = quotaCards.take(remainingNewMin).where((c) => c.reps == 0).length;
    final poolCards = await deckProvider.getAllCardsPool();
    final items = deckProvider.buildReviewItems(
      quotaCards,
      directionMode: settingsProvider.cardDirectionMode,
    );

    reviewProvider.initSession(
      items: items,
      isRandomOrder: _isRandomOrder,
      directionMode: settingsProvider.cardDirectionMode,
      prioritizeNewCardsCount: prioritizeNewCount,
    );
    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => QcmScreen(
          poolCards: poolCards,
          sessionItems: items,
          isDailyQuotaSession: true,
          sessionDeckIds: selectedIds,
        ),
      ),
    );
  }

  Future<void> _startTimeAttack() async {
    final deckProvider = Provider.of<DeckProvider>(context, listen: false);
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final statsProvider = Provider.of<StatsProvider>(context, listen: false);

    final selectedIds = deckProvider.selectedDeckIds.toList();
    final allDue = deckProvider.getDueCardsForSelected();
    final remainingNewMin = max(0, settingsProvider.dailyMinNewCards - statsProvider.todayNewCardsCount);
    final quotaCards = deckProvider.getDailyDueCardsForSelected(
      dailyNewCardsLimit: settingsProvider.dailyNewCardsLimit,
      dailyReviewCardsLimit: settingsProvider.dailyReviewCardsLimit,
      dailyMinNewCards: settingsProvider.dailyMinNewCards,
      todayNewCardsCount: statsProvider.todayNewCardsCount,
      todayReviewedCount: statsProvider.todayReviewedCount,
    );

    if (quotaCards.isEmpty) {
      final allCards = deckProvider.getAllCardsForSelected();
      if (allCards.isEmpty) {
        _showNoCardsDialog('Aucune carte dans les paquets sélectionnés.');
        return;
      }

      final String title = allDue.isEmpty
          ? '✨ Aucune carte en attente !'
          : '🎯 Quota du jour atteint !';
      final String message = allDue.isEmpty
          ? 'Tu as révisé toutes tes cartes dues. Veux-tu lancer un Time Attack libre sur les ${allCards.length} cartes sélectionnées ?'
          : 'Tu as déjà atteint ta limite quotidienne (${statsProvider.todayReviewedCount} révisions). Veux-tu lancer un Time Attack libre sur les ${allCards.length} cartes sélectionnées ?';

      _showAllCardsOptionDialog(
        title: title,
        message: message,
        onConfirm: () async {
          final poolCards = await deckProvider.getAllCardsPool();
          final items = deckProvider.buildReviewItems(
            allCards,
            directionMode: settingsProvider.cardDirectionMode,
          );
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TimeAttackScreen(
                sessionItems: items,
                poolCards: poolCards,
                isDailyQuotaSession: false,
                sessionDeckIds: selectedIds,
              ),
            ),
          );
        },
      );
      return;
    }

    final prioritizeNewCount = quotaCards.take(remainingNewMin).where((c) => c.reps == 0).length;
    final poolCards = await deckProvider.getAllCardsPool();
    final items = deckProvider.buildReviewItems(
      quotaCards,
      directionMode: settingsProvider.cardDirectionMode,
    );
    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TimeAttackScreen(
          sessionItems: items,
          poolCards: poolCards,
          isDailyQuotaSession: true,
          sessionDeckIds: selectedIds,
          prioritizeNewCardsCount: prioritizeNewCount,
        ),
      ),
    );
  }

  void _showNoCardsDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
        title: const Text('Information (◕‿◕)', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
        content: Text(message, style: const TextStyle(color: Catppuccin.text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK', style: TextStyle(color: Catppuccin.blue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showAllCardsOptionDialog({
    required String title,
    required String message,
    required VoidCallback onConfirm,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
        title: Text(title, style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold)),
        content: Text(message, style: const TextStyle(color: Catppuccin.text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Non', style: TextStyle(color: Catppuccin.overlay)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              onConfirm();
            },
            child: const Text('Oui, réviser ! 🚀', style: TextStyle(color: Catppuccin.blue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showCreateDeckDialog() {
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
        title: const Text('Nouveau Paquet 📚', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Catppuccin.text),
          decoration: const InputDecoration(
            labelText: 'Nom du paquet (ex: Maths, Japonais...)',
            labelStyle: TextStyle(color: Catppuccin.overlay),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          TextButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                final provider = Provider.of<DeckProvider>(context, listen: false);
                await provider.createDeck(name);
                if (context.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Créer ⚡', style: TextStyle(color: Catppuccin.blue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  Widget _buildStreakBanner(
    StreakProvider streakProvider,
    StatsProvider statsProvider,
    SettingsProvider settingsProvider,
  ) {
    Color bgColor;
    Color borderColor;
    Color textColor;
    String text;
    IconData icon;

    final int target = settingsProvider.minCardsForStreak;
    final int done = statsProvider.todayReviewedCount;

    if (streakProvider.reviewedToday) {
      bgColor = Catppuccin.green.withValues(alpha: 0.12);
      borderColor = Catppuccin.green.withValues(alpha: 0.4);
      textColor = Catppuccin.green;
      text = '✨ Série du jour validée ! (${streakProvider.currentStreak} j consécutifs) 🎉';
      icon = Icons.check_circle_rounded;
    } else if (streakProvider.isAtRisk) {
      bgColor = Catppuccin.red.withValues(alpha: 0.15);
      borderColor = Catppuccin.red;
      textColor = Catppuccin.red;
      text = target > 1
          ? '⚠️ 1 jour sauté ! $done/$target cartes aujourd\'hui pour sauver ta flamme de ${streakProvider.currentStreak} j !'
          : '⚠️ 1 jour sauté ! Révise aujourd\'hui pour sauver ta flamme de ${streakProvider.currentStreak} j !';
      icon = Icons.warning_amber_rounded;
    } else if (streakProvider.currentStreak > 0) {
      bgColor = Catppuccin.peach.withValues(alpha: 0.12);
      borderColor = Catppuccin.peach.withValues(alpha: 0.4);
      textColor = Catppuccin.peach;
      text = target > 1
          ? '🔥 ${streakProvider.currentStreak} j • $done/$target cartes aujourd\'hui pour valider la streak !'
          : '🔥 ${streakProvider.currentStreak} jours en cours • Révise aujourd\'hui pour l\'augmenter !';
      icon = Icons.local_fire_department_rounded;
    } else {
      bgColor = Catppuccin.surface0.withValues(alpha: 0.4);
      borderColor = Catppuccin.surface0;
      textColor = Catppuccin.subtext;
      text = target > 1
          ? '🔥 0 jour • $done/$target cartes aujourd\'hui pour allumer ta flamme !'
          : '🔥 0 jour • Fais une révision pour allumer ta première flamme !';
      icon = Icons.bolt_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 2),
      ),
      child: Row(
        children: [
          Icon(icon, color: textColor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: textColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showStreakDialog(BuildContext context, StreakProvider streakProvider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        title: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('🔥 Série de Révision 🔥', style: TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.w900)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              r'\(^ヮ^)/',
              style: TextStyle(fontSize: 32, color: Catppuccin.sky, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Catppuccin.crust,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Catppuccin.surface0, width: 2),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      Text(
                        '${streakProvider.currentStreak}',
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Catppuccin.peach),
                      ),
                      const Text('Série actuelle', style: TextStyle(color: Catppuccin.subtext, fontSize: 12)),
                    ],
                  ),
                  Container(width: 2, height: 36, color: Catppuccin.surface0),
                  Column(
                    children: [
                      Text(
                        '${streakProvider.bestStreak}',
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Catppuccin.yellow),
                      ),
                      const Text('Record 🏆', style: TextStyle(color: Catppuccin.subtext, fontSize: 12)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '💡 Règle de Tolérance :\nTa série continue si tu révises au moins une carte par jour.\nTu peux sauter 1 jour sans pénalité : la flamme ne s\'éteint que si tu manques 2 jours consécutifs !',
              textAlign: TextAlign.center,
              style: TextStyle(color: Catppuccin.text, fontSize: 13, height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Super ! ⚡', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deckProvider = Provider.of<DeckProvider>(context);
    final streakProvider = Provider.of<StreakProvider>(context);
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final statsProvider = Provider.of<StatsProvider>(context);
    final decks = deckProvider.decks;
    final dirMode = settingsProvider.cardDirectionMode;

    final revLimit = settingsProvider.dailyReviewCardsLimit;
    final newLimit = settingsProvider.dailyNewCardsLimit;
    final quotaRevStr = revLimit <= 0 ? '∞' : '$revLimit';
    final quotaNewStr = newLimit <= 0 ? '∞' : '$newLimit';

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Flashcards ⚡',
          style: TextStyle(
            color: Catppuccin.sky,
            fontWeight: FontWeight.w900,
            fontSize: 21,
          ),
        ),
        actions: [
          // Sens 3 états à côté de l'option Aléatoire
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _cycleDirection(settingsProvider),
            icon: Text(dirMode.emoji, style: const TextStyle(fontSize: 16)),
            label: Text(
              dirMode.shortLabel,
              style: TextStyle(
                color: dirMode == CardDirectionMode.normal ? Catppuccin.overlay : Catppuccin.lavender,
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
              ),
            ),
          ),
          IconButton(
            icon: Text(
              _isRandomOrder ? '🔀' : '⬇️',
              style: const TextStyle(fontSize: 19),
            ),
            tooltip: _isRandomOrder ? 'Ordre Aléatoire' : 'Ordre Chronologique',
            onPressed: _toggleRandom,
          ),
          InkWell(
            onTap: () => _showStreakDialog(context, streakProvider),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: streakProvider.reviewedToday
                    ? Catppuccin.green.withValues(alpha: 0.15)
                    : streakProvider.isAtRisk
                        ? Catppuccin.red.withValues(alpha: 0.15)
                        : Catppuccin.peach.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: streakProvider.reviewedToday
                      ? Catppuccin.green
                      : streakProvider.isAtRisk
                          ? Catppuccin.red
                          : Catppuccin.peach,
                  width: 2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    streakProvider.currentStreak > 0 ? '🔥' : '❄️',
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '${streakProvider.currentStreak}',
                    style: TextStyle(
                      color: streakProvider.reviewedToday
                          ? Catppuccin.green
                          : streakProvider.isAtRisk
                              ? Catppuccin.red
                              : Catppuccin.peach,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10.0),
            child: Center(
              child: Text(
                '(◕‿◕)',
                style: TextStyle(
                  color: Catppuccin.blue,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
      body: deckProvider.isLoading
          ? const Center(child: CircularProgressIndicator(color: Catppuccin.sky))
          : decks.isEmpty
              ? _buildEmptyState()
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // --- PROGRESSION CARD ---
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Catppuccin.mantle,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: Catppuccin.blue, width: 4),
                          boxShadow: const [
                            BoxShadow(
                              color: Catppuccin.surface0,
                              offset: Offset(0, 8),
                              blurRadius: 0,
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            const Text(
                              r'\(^ヮ^)/',
                              style: TextStyle(
                                fontSize: 24,
                                color: Catppuccin.text,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Progression',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Catppuccin.text,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                for (int i = 0; i < settingsProvider.dashboardStatCount; i++) ...[
                                  if (i > 0)
                                    Container(width: 2, height: 34, color: Catppuccin.surface0),
                                  Expanded(
                                    child: _buildDashboardStatSlot(
                                      type: settingsProvider.dashboardStatSlots[i],
                                      deckProvider: deckProvider,
                                      streakProvider: streakProvider,
                                      statsProvider: statsProvider,
                                      settingsProvider: settingsProvider,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 12),
                            // Pilule Quotas du jour
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: Catppuccin.crust,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Catppuccin.surface0),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text('🎯 Quotas : ', style: TextStyle(color: Catppuccin.subtext, fontSize: 11.5, fontWeight: FontWeight.bold)),
                                  Text(
                                    'Nouv. ${statsProvider.todayNewCardsCount}/$quotaNewStr',
                                    style: const TextStyle(color: Catppuccin.sky, fontSize: 11.5, fontWeight: FontWeight.w900),
                                  ),
                                  const Text('  •  ', style: TextStyle(color: Catppuccin.overlay)),
                                  Text(
                                    'Total ${statsProvider.todayReviewedCount}/$quotaRevStr',
                                    style: const TextStyle(color: Catppuccin.blue, fontSize: 11.5, fontWeight: FontWeight.w900),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildStreakBanner(streakProvider, statsProvider, settingsProvider),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),

                      // --- CHIPS SÉLECTION DE PAQUETS ---
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Paquets à réviser :',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Catppuccin.text),
                            ),
                          ),
                          Row(
                            children: [
                              TextButton(
                                onPressed: deckProvider.selectAllDecks,
                                child: const Text('Tout', style: TextStyle(color: Catppuccin.sky, fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                              TextButton(
                                onPressed: deckProvider.clearSelection,
                                child: const Text('Aucun', style: TextStyle(color: Catppuccin.overlay, fontSize: 12)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8.0,
                        runSpacing: 8.0,
                        children: deckProvider.activeDecks.map((deck) {
                          final isSelected = deckProvider.selectedDeckIds.contains(deck.id);
                          final due = deckProvider.getDueCardsCountForDeck(deck);

                          return FilterChip(
                            label: Text(
                              '${deck.name} ($due)',
                              style: TextStyle(
                                color: isSelected ? Catppuccin.crust : Catppuccin.text,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: Catppuccin.sky,
                            backgroundColor: Catppuccin.mantle,
                            side: BorderSide(
                              color: isSelected ? Catppuccin.sky : Catppuccin.surface0,
                              width: 2,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                            onSelected: (_) => deckProvider.toggleDeckSelection(deck.id),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 28),

                      // --- BOUTONS D'ACTION PRINCIPAUX ---
                      KawaiiButton(
                        height: 56,
                        onPressed: _startClassicReview,
                        child: const Text('Révision Classique 🃏', style: TextStyle(fontSize: 17)),
                      ),
                      const SizedBox(height: 14),
                      KawaiiButton.secondary(
                        height: 56,
                        onPressed: _startQcm,
                        child: const Text('Entraînement QCM 📝', style: TextStyle(fontSize: 17)),
                      ),
                      const SizedBox(height: 14),
                      // --- MODE TIME ATTACK ---
                      GestureDetector(
                        onTap: _startTimeAttack,
                        child: Container(
                          height: 54,
                          decoration: BoxDecoration(
                            color: Catppuccin.peach,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Catppuccin.surface0, width: 3.5),
                            boxShadow: const [
                              BoxShadow(
                                color: Catppuccin.surface0,
                                offset: Offset(0, 5),
                                blurRadius: 0,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              'Time Attack ⏱️ (${settingsProvider.formatTimeAttackInitialLabel()} • +${settingsProvider.timeAttackBonusSeconds}s)',
                              style: const TextStyle(
                                color: Catppuccin.crust,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildDashboardStatSlot({
    required DashboardStatType type,
    required DeckProvider deckProvider,
    required StreakProvider streakProvider,
    required StatsProvider statsProvider,
    required SettingsProvider settingsProvider,
  }) {
    if (type == DashboardStatType.streak) {
      return InkWell(
        onTap: () => _showStreakDialog(context, streakProvider),
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  streakProvider.currentStreak > 0 ? '🔥' : '❄️',
                  style: const TextStyle(fontSize: 19),
                ),
                const SizedBox(width: 3),
                Text(
                  '${streakProvider.currentStreak}',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: streakProvider.reviewedToday
                        ? Catppuccin.green
                        : streakProvider.isAtRisk
                            ? Catppuccin.red
                            : Catppuccin.peach,
                  ),
                ),
              ],
            ),
            Text(
              'Série',
              style: TextStyle(
                color: streakProvider.reviewedToday
                    ? Catppuccin.green
                    : Catppuccin.subtext,
                fontSize: 11,
                fontWeight: streakProvider.reviewedToday
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          ],
        ),
      );
    }

    final (String value, String label, Color color) = switch (type) {
      DashboardStatType.unseenCards => (
          '${deckProvider.selectedUnseenCardsCount}',
          'Jamais vues',
          Catppuccin.sky,
        ),
      DashboardStatType.dueCards => (
          '${deckProvider.selectedDueCardsCount}',
          'À réviser',
          Catppuccin.blue,
        ),
      DashboardStatType.totalCards => (
          '${deckProvider.selectedTotalCardsCount}',
          'Total cartes',
          Catppuccin.lavender,
        ),
      DashboardStatType.knownCards => (
          '${deckProvider.selectedKnownCardsCount}',
          'Cartes sues',
          Catppuccin.green,
        ),
      DashboardStatType.retentionRate => (
          '${deckProvider.selectedCardBreakdown.retentionPercent}%',
          'Retenu',
          Catppuccin.green,
        ),
      DashboardStatType.todayReviewed => (
          '${statsProvider.todayReviewedCount}',
          'Rév. auj.',
          Catppuccin.blue,
        ),
      DashboardStatType.todayTime => (
          StatsProvider.formatDuration(statsProvider.todayStats.timeSpentSeconds),
          'Temps auj.',
          Catppuccin.mauve,
        ),
      DashboardStatType.bestQcmStreak => (
          '×${max(statsProvider.allTimeBestQcmStreak, settingsProvider.bestQcmStreak)}',
          'Série QCM',
          Catppuccin.peach,
        ),
      DashboardStatType.streak => ('0', 'Série', Catppuccin.peach),
    };

    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Catppuccin.subtext, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('ʕ•́ᴥ•̀ʔ', style: TextStyle(fontSize: 48, color: Catppuccin.sky)),
            const SizedBox(height: 16),
            const Text(
              'Bienvenue dans Kawaii Flashcards !',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Catppuccin.text),
            ),
            const SizedBox(height: 8),
            const Text(
              'Aucune carte n\'est codée en dur. Crée ton premier paquet ou importe un CSV pour commencer !',
              textAlign: TextAlign.center,
              style: TextStyle(color: Catppuccin.subtext, fontSize: 14),
            ),
            const SizedBox(height: 32),
            KawaiiButton(
              onPressed: _showCreateDeckDialog,
              child: const Text('➕ Créer un premier paquet'),
            ),
            const SizedBox(height: 14),
            KawaiiButton.secondary(
              onPressed: () async {
                final provider = Provider.of<DeckProvider>(context, listen: false);
                final deck = await provider.createDeck('Général');
                if (mounted) {
                  CsvIoModal.showImportModal(context, deck);
                }
              },
              child: const Text('📥 Importer un paquet CSV'),
            ),
          ],
        ),
      ),
    );
  }
}
