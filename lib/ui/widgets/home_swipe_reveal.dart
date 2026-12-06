import 'package:flutter/material.dart';

/// Center the cue in the strip actually exposed by the moving home page.
class HomeSwipeReveal extends StatelessWidget {
  final double offset;
  final Color color;

  const HomeSwipeReveal({super.key, required this.offset, required this.color});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final exposed = offset.abs().clamp(0.0, width).toDouble();
      final toStats = offset < 0;
      final opacity =
          width > 0 ? (exposed / (width / 3)).clamp(0.0, 1.0).toDouble() : 0.0;
      return ColoredBox(
        color: color,
        child: Stack(children: [
          Positioned(
            left: toStats ? null : 0,
            right: toStats ? 0 : null,
            top: 0,
            bottom: 0,
            width: exposed,
            child: ClipRect(
              child: OverflowBox(
                minWidth: 72,
                maxWidth: 72,
                minHeight: 0,
                maxHeight: double.infinity,
                alignment: Alignment.center,
                child: Opacity(
                  opacity: opacity,
                  child: Column(
                    key: const ValueKey('home-swipe-reveal-content'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        toStats
                            ? Icons.bar_chart_outlined
                            : Icons.settings_outlined,
                        size: 44,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        toStats ? '统计' : '设置',
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
    });
  }
}
