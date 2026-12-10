import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/deck_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/streak_provider.dart';
import '../services/fsrs_optimizer_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../theme/catppuccin.dart';
import 'dashboard_screen.dart';
import 'deck_manager_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  late int _currentIndex;
  late final PageController _pageController;
  bool _isAutoOptimizing = false;
  DateTime? _foregroundStart;
  Timer? _timeFlushTimer;

  late final List<Widget> _screens = const [
    _KeepAlivePage(child: DashboardScreen()),
    _KeepAlivePage(child: DeckManagerScreen()),
    _KeepAlivePage(child: StatsScreen()),
    _KeepAlivePage(child: SettingsScreen()),
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 3);
    _pageController = PageController(initialPage: _currentIndex);
    WidgetsBinding.instance.addObserver(this);
    _foregroundStart = DateTime.now();
    _timeFlushTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _foregroundStart != null) {
        _flushElapsedTime(restartAfter: true);
      }
    });
    NotificationService().requestPermissions();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final deckProvider = Provider.of<DeckProvider>(context, listen: false);
      final streakProvider = Provider.of<StreakProvider>(context, listen: false);
      final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
      final statsProvider = Provider.of<StatsProvider>(context, listen: false);
      final storage = Provider.of<StorageService>(context, listen: false);

      await deckProvider.loadDecks();
      streakProvider.checkStreakStatus();

      if (storage.didAutoRestoreFromMirror && mounted) {
        storage.didAutoRestoreFromMirror = false;
        await settingsProvider.init();
        await streakProvider.init();
        await statsProvider.init();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Catppuccin.mantle,
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.cloud_done_rounded, color: Catppuccin.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '✨ Sauvegarde restaurée automatiquement (${storage.autoRestoredDeckCount} paquets, ${storage.autoRestoredCardCount} cartes) !',
                    style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      await _maybeRunSundayAutoOptimize();
    });
  }

  Future<void> _maybeRunSundayAutoOptimize() async {
    if (_isAutoOptimizing || !mounted) return;
    final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
    final storage = Provider.of<StorageService>(context, listen: false);
    final now = DateTime.now();

    if (!settingsProvider.shouldRunSundayAutoOptimization(
      now: now,
      totalReviews: storage.reviewLogCount,
      multiDayTransitions: storage.multiDayTransitionCount,
      firstReviewLogDate: storage.firstReviewLogDate,
    )) {
      return;
    }

    _isAutoOptimizing = true;
    try {
      final outcome = await FsrsOptimizerService.optimizeInBackground(
        storage.reviewLogs,
        currentWeights: settingsProvider.fsrsWeights,
        now: now,
      );
      final report = outcome.report;
      if (report != null) {
        await settingsProvider.applyOptimizationReport(
          report,
          sundayKey: SettingsProvider.sundayKeyForDate(now),
        );
        if (mounted && report.improved) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Catppuccin.mantle,
              duration: const Duration(seconds: 4),
              content: Text(
                '🧠 Auto-optimisation FSRS appliquée (Log-Loss ${report.logLossBefore.toStringAsFixed(3)} → ${report.logLossAfter.toStringAsFixed(3)})',
                style: const TextStyle(color: Catppuccin.green, fontWeight: FontWeight.bold, fontSize: 12.5),
              ),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Auto-optimize Sunday error: $e');
    } finally {
      _isAutoOptimizing = false;
    }
  }

  void _flushElapsedTime({bool restartAfter = true}) {
    final start = _foregroundStart;
    final now = DateTime.now();
    if (start != null) {
      final elapsedSec = now.difference(start).inSeconds;
      if (elapsedSec > 0 && mounted) {
        try {
          Provider.of<StatsProvider>(context, listen: false)
              .addTimeSpentSeconds(elapsedSec, nowOverride: now);
        } catch (_) {}
      }
    }
    _foregroundStart = restartAfter ? now : null;
  }

  @override
  void dispose() {
    _timeFlushTimer?.cancel();
    _flushElapsedTime(restartAfter: false);
    _pageController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foregroundStart ??= DateTime.now();
      Provider.of<StreakProvider>(context, listen: false).checkStreakStatus();
      _maybeRunSundayAutoOptimize();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _flushElapsedTime(restartAfter: false);
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        final provider = Provider.of<DeckProvider>(context, listen: false);
        final settingsProvider = Provider.of<SettingsProvider>(context, listen: false);
        final streakProvider = Provider.of<StreakProvider>(context, listen: false);
        final storage = Provider.of<StorageService>(context, listen: false);
        final activeCards = provider.getActiveCardsPool();

        storage.flushMirrorBackup();
        NotificationService().scheduleOnAppPause(
          allCards: activeCards,
          desiredRetention: settingsProvider.desiredRetention,
          streakProvider: streakProvider,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageView(
        controller: _pageController,
        onPageChanged: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Catppuccin.surface0, width: 2)),
        ),
        child: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: _currentIndex,
          backgroundColor: Catppuccin.crust,
          selectedItemColor: Catppuccin.sky,
          unselectedItemColor: Catppuccin.overlay,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          onTap: (index) {
            setState(() => _currentIndex = index);
            _pageController.animateToPage(
              index,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOutCubic,
            );
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.flash_on),
              label: 'Accueil',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.style),
              label: 'Mes Paquets',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_rounded),
              label: 'Stats',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings),
              label: 'Réglages',
            ),
          ],
        ),
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;
  const _KeepAlivePage({required this.child});

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
