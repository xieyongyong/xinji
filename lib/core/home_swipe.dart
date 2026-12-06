import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 首页横滑只避让系统边缘手势与顶部横向控件，不再屏蔽左侧三分之一。
bool homeSwipeStartAllowed({
  required Offset start,
  required Size size,
  required EdgeInsets systemGestureInsets,
  required double topInset,
  required bool hasEmployerBar,
}) {
  final left = math.max(24.0, systemGestureInsets.left);
  final right = math.max(24.0, systemGestureInsets.right);
  final top = topInset + kHomeToolbarHeight + (hasEmployerBar ? 40 : 0);
  return start.dx >= left &&
      start.dx <= size.width - right &&
      start.dy >= top &&
      start.dy <= size.height;
}

const double kHomeToolbarHeight = 56;
