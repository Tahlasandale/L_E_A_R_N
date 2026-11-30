import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/catppuccin.dart';

/// En-tête RPG Kawaii-Dark pour le Duel Boss de fin de session.
class BossBattleHeader extends StatefulWidget {
  final int hpRemaining;
  final int maxHp;
  final int cardFailCount;
  final int hitNonce;
  final int missNonce;

  const BossBattleHeader({
    super.key,
    required this.hpRemaining,
    required this.maxHp,
    required this.cardFailCount,
    this.hitNonce = 0,
    this.missNonce = 0,
  });

  @override
  State<BossBattleHeader> createState() => _BossBattleHeaderState();
}

class _BossBattleHeaderState extends State<BossBattleHeader>
    with SingleTickerProviderStateMixin {
  late AnimationController _shakeController;
  Color? _flashTint;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  @override
  void didUpdateWidget(covariant BossBattleHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hitNonce != oldWidget.hitNonce) {
      setState(() => _flashTint = Catppuccin.green);
      _shakeController.forward(from: 0.0).whenComplete(() {
        if (mounted) setState(() => _flashTint = null);
      });
    } else if (widget.missNonce != oldWidget.missNonce) {
      setState(() => _flashTint = Catppuccin.red);
      _shakeController.forward(from: 0.0).whenComplete(() {
        if (mounted) setState(() => _flashTint = null);
      });
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final safeMax = max(1, widget.maxHp);
    final hpRatio = (widget.hpRemaining / safeMax).clamp(0.0, 1.0);

    return AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        final progress = _shakeController.value;
        final dx = _shakeController.isAnimating
            ? sin(progress * pi * 5) * (1.0 - progress) * 8.0
            : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _flashTint != null
              ? _flashTint!.withValues(alpha: 0.20)
              : Catppuccin.mantle,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _flashTint ?? Catppuccin.red,
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Catppuccin.mauve.withValues(alpha: 0.35),
              offset: const Offset(0, 4),
              blurRadius: 0,
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Catppuccin.mantle,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Catppuccin.mauve, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/boss/boss_mascot.png',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Text('👾', style: TextStyle(fontSize: 30)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '⚔️ BOSS FINAL',
                          style: TextStyle(
                            color: Catppuccin.red,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(safeMax, (i) {
                          final alive = i < widget.hpRemaining;
                          return Padding(
                            padding: const EdgeInsets.only(left: 2),
                            child: Text(
                              alive ? '❤️' : '🖤',
                              style: const TextStyle(fontSize: 13),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: Catppuccin.surface0,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        widthFactor: hpRatio,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Catppuccin.red, Catppuccin.mauve],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '⚠️ Ratée ${widget.cardFailCount}× cette semaine • PV ${widget.hpRemaining}/$safeMax',
                    style: const TextStyle(
                      color: Catppuccin.mauve,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
