import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/swipe_mapping.dart';
import '../theme/catppuccin.dart';

enum _SwipeDir { none, left, right, up, down }

class _SwipeStyle {
  final int rating;
  final String label;
  final Color color;
  final double tilt;

  const _SwipeStyle({
    required this.rating,
    required this.label,
    required this.color,
    required this.tilt,
  });
}

/// Enveloppe de geste Tinder 2D fluide en 4 directions configurables :
/// Valeurs par défaut (v1.3.0) :
/// - Droite (→) : Je sais (rating 3, vert)
/// - Gauche (←) : Trop dur (rating 2, pêche)
/// - Haut (↑)   : Trop facile (rating 4, bleu)
/// - Bas (↓)    : À revoir (rating 1, rouge)
class SwipeableReviewCard extends StatefulWidget {
  final Object? cardKey;
  final bool canSwipe;
  final ValueChanged<int> onSwiped;
  final VoidCallback? onSwipeBlocked;
  final SwipeMapping swipeMapping;
  final Widget child;
  final Widget Function(Color? borderOverride)? builder;

  const SwipeableReviewCard({
    super.key,
    this.cardKey,
    required this.canSwipe,
    required this.onSwiped,
    this.onSwipeBlocked,
    this.swipeMapping = SwipeMapping.defaults,
    required this.child,
    this.builder,
  });

  @override
  State<SwipeableReviewCard> createState() => _SwipeableReviewCardState();
}

class _SwipeableReviewCardState extends State<SwipeableReviewCard>
    with SingleTickerProviderStateMixin {
  static const double _thresholdPx = 85.0;
  static const double _flingVelocity = 650.0;

  late AnimationController _animController;
  Animation<Offset>? _offsetAnim;

  Offset _dragOffset = Offset.zero;
  bool _crossedThreshold = false;
  bool _isFlyingOut = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this);
    _animController.addListener(() {
      if (_offsetAnim != null) {
        setState(() {
          _dragOffset = _offsetAnim!.value;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant SwipeableReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cardKey != oldWidget.cardKey) {
      _animController.stop();
      _offsetAnim = null;
      _dragOffset = Offset.zero;
      _crossedThreshold = false;
      _isFlyingOut = false;
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  _SwipeDir _resolveDirection(Offset offset) {
    if (offset.dx.abs() < 8 && offset.dy.abs() < 8) return _SwipeDir.none;
    if (offset.dx.abs() >= offset.dy.abs()) {
      return offset.dx >= 0 ? _SwipeDir.right : _SwipeDir.left;
    } else {
      return offset.dy <= 0 ? _SwipeDir.up : _SwipeDir.down;
    }
  }

  _SwipeStyle? _styleForDir(_SwipeDir dir) {
    final SwipeDirection? mappedDir;
    final double tilt;
    switch (dir) {
      case _SwipeDir.right:
        mappedDir = SwipeDirection.right;
        tilt = -0.14;
        break;
      case _SwipeDir.left:
        mappedDir = SwipeDirection.left;
        tilt = 0.14;
        break;
      case _SwipeDir.up:
        mappedDir = SwipeDirection.up;
        tilt = -0.06;
        break;
      case _SwipeDir.down:
        mappedDir = SwipeDirection.down;
        tilt = 0.06;
        break;
      case _SwipeDir.none:
        return null;
    }

    final rating = widget.swipeMapping.ratingFor(mappedDir);
    if (rating == SwipeMapping.noneRating) return null;
    return _SwipeStyle(
      rating: rating,
      label: SwipeMapping.ratingOverlayLabel(rating),
      color: SwipeMapping.ratingColor(rating),
      tilt: tilt,
    );
  }

  double _primaryMagnitude(Offset offset, _SwipeDir dir) {
    switch (dir) {
      case _SwipeDir.left:
      case _SwipeDir.right:
        return offset.dx.abs();
      case _SwipeDir.up:
      case _SwipeDir.down:
        return offset.dy.abs();
      case _SwipeDir.none:
        return 0.0;
    }
  }

  Future<void> _animateSpringBack() async {
    _animController.duration = const Duration(milliseconds: 220);
    _offsetAnim = Tween<Offset>(
      begin: _dragOffset,
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOutBack));
    _crossedThreshold = false;
    await _animController.forward(from: 0.0);
  }

  Future<void> _animateFlyOut(_SwipeDir dir, int rating) async {
    _isFlyingOut = true;
    final Offset target = switch (dir) {
      _SwipeDir.right => const Offset(520, 40),
      _SwipeDir.left => const Offset(-520, 40),
      _SwipeDir.up => const Offset(0, -520),
      _SwipeDir.down => const Offset(0, 520),
      _SwipeDir.none => Offset.zero,
    };

    _animController.duration = const Duration(milliseconds: 170);
    _offsetAnim = Tween<Offset>(
      begin: _dragOffset,
      end: target,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeInCubic));
    await _animController.forward(from: 0.0);

    if (!mounted) return;
    _dragOffset = Offset.zero;
    _crossedThreshold = false;
    _isFlyingOut = false;
    widget.onSwiped(rating);
  }

  void _onPanStart(DragStartDetails details) {
    if (_isFlyingOut) return;
    _animController.stop();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_isFlyingOut || widget.swipeMapping.isAllDisabled) return;
    final candidate = _dragOffset + details.delta;
    final candidateDir = _resolveDirection(candidate);
    final hasDirAction = candidateDir == _SwipeDir.none || _styleForDir(candidateDir) != null;
    final factor = (widget.canSwipe && hasDirAction) ? 1.0 : 0.25;
    final next = _dragOffset + details.delta * factor;
    final dir = _resolveDirection(next);
    final mag = _primaryMagnitude(next, dir);

    if (widget.canSwipe && _styleForDir(dir) != null) {
      final crossed = mag >= _thresholdPx;
      if (crossed && !_crossedThreshold) {
        HapticFeedback.selectionClick();
      }
      _crossedThreshold = crossed;
    } else {
      _crossedThreshold = false;
    }

    setState(() {
      _dragOffset = next;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (_isFlyingOut) return;

    if (!widget.canSwipe) {
      if (_dragOffset.distance > 18) {
        HapticFeedback.lightImpact();
        widget.onSwipeBlocked?.call();
      }
      _animateSpringBack();
      return;
    }

    final velocity = details.velocity.pixelsPerSecond;
    final dir = _resolveDirection(_dragOffset);
    final mag = _primaryMagnitude(_dragOffset, dir);

    // Vérifier aussi la vélocité de fling
    final _SwipeDir flingDir;
    if (velocity.dx.abs() >= velocity.dy.abs() && velocity.dx.abs() > _flingVelocity) {
      flingDir = velocity.dx > 0 ? _SwipeDir.right : _SwipeDir.left;
    } else if (velocity.dy.abs() > velocity.dx.abs() && velocity.dy.abs() > _flingVelocity) {
      flingDir = velocity.dy < 0 ? _SwipeDir.up : _SwipeDir.down;
    } else {
      flingDir = _SwipeDir.none;
    }

    final chosenDir = mag >= _thresholdPx ? dir : (mag >= 28 ? flingDir : _SwipeDir.none);
    final style = _styleForDir(chosenDir);

    if (style != null) {
      HapticFeedback.mediumImpact();
      _animateFlyOut(chosenDir, style.rating);
    } else {
      _animateSpringBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dir = _resolveDirection(_dragOffset);
    final style = widget.canSwipe ? _styleForDir(dir) : null;
    final mag = _primaryMagnitude(_dragOffset, dir);
    final progress = (mag / _thresholdPx).clamp(0.0, 1.0);

    final Color? liveBorder = (style != null && progress > 0.15)
        ? Color.lerp(null, style.color, progress)
        : null;

    final double rotation = (_dragOffset.dx / 300.0).clamp(-0.35, 0.35) * 0.4;
    final double scale = 1.0 - min(0.04, progress * 0.03);

    final cardContent = widget.builder != null ? widget.builder!(liveBorder) : widget.child;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: widget.swipeMapping.isAllDisabled ? null : _onPanStart,
      onPanUpdate: widget.swipeMapping.isAllDisabled ? null : _onPanUpdate,
      onPanEnd: widget.swipeMapping.isAllDisabled ? null : _onPanEnd,
      onPanCancel: widget.swipeMapping.isAllDisabled ? null : () => _animateSpringBack(),
      child: Transform.translate(
        offset: _dragOffset,
        child: Transform.rotate(
          angle: rotation,
          child: Transform.scale(
            scale: scale,
            child: Stack(
              alignment: Alignment.center,
              children: [
                cardContent,
                if (style != null && progress > 0.12)
                  IgnorePointer(
                    child: Opacity(
                      opacity: progress,
                      child: Transform.rotate(
                        angle: style.tilt,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          decoration: BoxDecoration(
                            color: Catppuccin.crust.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: style.color, width: 3.5),
                            boxShadow: [
                              BoxShadow(
                                color: style.color.withValues(alpha: 0.45),
                                offset: const Offset(0, 4),
                                blurRadius: 0,
                              ),
                            ],
                          ),
                          child: Text(
                            style.label,
                            style: TextStyle(
                              color: style.color,
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!widget.canSwipe && _dragOffset.distance > 14)
                  IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Catppuccin.crust.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Catppuccin.yellow, width: 2.5),
                      ),
                      child: const Text(
                        'Retourne d\'abord la carte 👆',
                        style: TextStyle(
                          color: Catppuccin.yellow,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
