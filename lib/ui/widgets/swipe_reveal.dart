import 'package:flutter/material.dart';

import '../theme.dart';

/// A small, deliberately non-destructive swipe action.
///
/// Swiping only reveals the action. The caller remains responsible for showing
/// a confirmation dialog before changing data.
class SwipeReveal extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final String deleteTooltip;
  final double height;

  const SwipeReveal({
    super.key,
    required this.child,
    required this.onTap,
    required this.onDelete,
    this.deleteTooltip = '移除此项',
    this.height = 48,
  });

  @override
  State<SwipeReveal> createState() => _SwipeRevealState();
}

class _SwipeRevealState extends State<SwipeReveal>
    with SingleTickerProviderStateMixin {
  static _SwipeRevealState? _openedState;
  static const _actionWidth = 56.0;
  static const _revealThreshold = _actionWidth * .60;

  late final AnimationController _controller;
  double _offset = 0;
  bool _open = false;
  VoidCallback? _animationListener;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
  }

  void _animateTo(double target) {
    final previousListener = _animationListener;
    if (previousListener != null) _controller.removeListener(previousListener);
    final begin = _offset;
    _controller
      ..stop()
      ..value = 0;
    final animation = Tween<double>(begin: begin, end: target).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _animationListener = () {
      if (mounted) setState(() => _offset = animation.value);
    };
    _controller.addListener(_animationListener!);
    _controller.forward();
    if (target != 0) {
      if (_openedState != null && _openedState != this) _openedState!._close();
      _openedState = this;
    } else if (_openedState == this) {
      _openedState = null;
    }
    _open = target != 0;
  }

  void _close() => _animateTo(0);

  void _handleTap() {
    if (_open) {
      _close();
    } else {
      widget.onTap();
    }
  }

  @override
  void dispose() {
    if (_openedState == this) _openedState = null;
    final listener = _animationListener;
    if (listener != null) _controller.removeListener(listener);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return SizedBox(
      height: widget.height,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: _actionWidth,
                height: double.infinity,
                child: Material(
                  color: error.withValues(alpha: .10),
                  child: IconButton(
                    tooltip: widget.deleteTooltip,
                    onPressed: () {
                      _close();
                      widget.onDelete();
                    },
                    icon: Icon(Icons.remove_circle_outline,
                        color: error, size: 22),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: Offset(_offset, 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleTap,
                onHorizontalDragUpdate: (details) {
                  final next = (_offset + details.delta.dx)
                      .clamp(-_actionWidth, 0.0)
                      .toDouble();
                  if (next != _offset) setState(() => _offset = next);
                },
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (_offset <= -_revealThreshold || velocity < -240) {
                    _animateTo(-_actionWidth);
                  } else {
                    _close();
                  }
                },
                child: Material(
                  color: kSurface,
                  child: widget.child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
