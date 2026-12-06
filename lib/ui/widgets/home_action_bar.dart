import 'package:flutter/material.dart';

/// Each button fades at its own position; wide windows keep the pair in reach.
class HomeActionBar extends StatelessWidget {
  final bool visible;
  final Widget left;
  final Widget right;
  const HomeActionBar(
      {super.key,
      required this.visible,
      required this.left,
      required this.right});

  Widget _action(Widget child) => IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, 0.25),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: child,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [_action(left), _action(right)]),
              ),
            )),
      );
}
