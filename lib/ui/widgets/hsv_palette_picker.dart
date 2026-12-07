import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A compact hue ring with a saturation/value square, following the familiar
/// color-wheel interaction used by visual palette editors.
///
/// 命中策略（解决"误触"）：
/// - 只有**色环带**和**方块内部**接收手势，两者之间的空白不拦截，
///   手指落在空白处可以正常滚动外层对话框。
/// - 按下（pan down）不改色，只有单击或拖动才改色；避免滚动时一碰就跳色。
/// - 色环只跟随**水平拖动**，垂直拖动留给外层滚动；色相可点按任意角度选。
class HsvPalettePicker extends StatelessWidget {
  final Color color;
  final ValueChanged<Color> onChanged;
  final double size;

  const HsvPalettePicker({
    super.key,
    required this.color,
    required this.onChanged,
    this.size = 240,
  });

  Offset get _center => Offset(size / 2, size / 2);
  double get _radius => size * .385;
  double get _ringWidth => size * .085;
  double get _squareSize => size * .50;

  /// [fromCenter] 是以控件中心为原点的偏移。
  void _updateHue(Offset fromCenter, HSVColor current) {
    final radians = math.atan2(fromCenter.dy, fromCenter.dx);
    final hue = (radians * 180 / math.pi + 90 + 360) % 360;
    onChanged(HSVColor.fromAHSV(1, hue, current.saturation, current.value)
        .toColor());
  }

  /// [local] 是相对方块左上角的坐标。
  void _updateSquare(Offset local, HSVColor current) {
    final saturation = (local.dx / _squareSize).clamp(0.0, 1.0);
    final value = (1 - local.dy / _squareSize).clamp(0.0, 1.0);
    onChanged(HSVColor.fromAHSV(1, current.hue, saturation, value).toColor());
  }

  @override
  Widget build(BuildContext context) {
    final selected = HSVColor.fromColor(color);
    // 环区外扩一点给描边留位置；实际命中由 _RingClipper 收在环带上。
    final ringHalf = _radius + _ringWidth / 2 + 3;
    final square = _squareSize;

    return Semantics(
      label: '自定义配色：点按色环选色相，点按方块选饱和度和明度，左右拖动可微调',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(children: [
          Positioned.fill(
            child: CustomPaint(painter: _HsvPalettePainter(selected)),
          ),
          // 色环：ClipPath 让命中只落在环带上，环内/环外的空白都会穿透。
          Positioned(
            left: _center.dx - ringHalf,
            top: _center.dy - ringHalf,
            width: ringHalf * 2,
            height: ringHalf * 2,
            child: ClipPath(
              clipper: _RingClipper(radius: _radius, width: _ringWidth),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (event) => _updateHue(
                    event.localPosition - Offset(ringHalf, ringHalf), selected),
                onHorizontalDragUpdate: (event) => _updateHue(
                    event.localPosition - Offset(ringHalf, ringHalf), selected),
              ),
            ),
          ),
          // 方块：内部双向拖动，不改饱和度/明度以外的状态。
          Positioned(
            left: _center.dx - square / 2,
            top: _center.dy - square / 2,
            width: square,
            height: square,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (event) => _updateSquare(event.localPosition, selected),
              onPanUpdate: (event) =>
                  _updateSquare(event.localPosition, selected),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 只保留圆环区域（外圆挖掉内圆）参与命中测试。
class _RingClipper extends CustomClipper<Path> {
  final double radius;
  final double width;

  const _RingClipper({required this.radius, required this.width});

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = radius + width * .55;
    final inner = radius - width * .55;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: outer))
      ..addOval(Rect.fromCircle(center: center, radius: inner));
  }

  @override
  bool shouldReclip(_RingClipper oldClipper) =>
      oldClipper.radius != radius || oldClipper.width != width;
}

class _HsvPalettePainter extends CustomPainter {
  final HSVColor color;

  const _HsvPalettePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final shortest = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = shortest * .385;
    final ringWidth = shortest * .085;
    final ringRect = Rect.fromCircle(center: center, radius: radius);

    final huePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ringWidth
      ..strokeCap = StrokeCap.butt;
    const steps = 240;
    for (var i = 0; i < steps; i++) {
      huePaint.color = HSVColor.fromAHSV(1, i * 360 / steps, 1, 1).toColor();
      canvas.drawArc(
        ringRect,
        (i * 2 * math.pi / steps) - math.pi / 2,
        (2 * math.pi / steps) + .006,
        false,
        huePaint,
      );
    }

    final squareSize = shortest * .50;
    final square =
        Rect.fromCenter(center: center, width: squareSize, height: squareSize);
    final hueColor = HSVColor.fromAHSV(1, color.hue, 1, 1).toColor();
    canvas.drawRect(
      square,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, hueColor],
        ).createShader(square),
    );
    canvas.drawRect(
      square,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(square),
    );
    canvas.drawRect(
      square,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: .9),
    );

    final squarePoint = Offset(
      square.left + color.saturation * square.width,
      square.bottom - color.value * square.height,
    );
    canvas.drawCircle(squarePoint, 7, Paint()..color = Colors.black45);
    canvas.drawCircle(
        squarePoint,
        5.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);

    final radians = (color.hue - 90) * math.pi / 180;
    final huePoint =
        center + Offset(math.cos(radians), math.sin(radians)) * radius;
    canvas.drawCircle(
        huePoint, ringWidth * .58, Paint()..color = Colors.black45);
    canvas.drawCircle(
      huePoint,
      ringWidth * .48,
      Paint()
        ..color = color.toColor()
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      huePoint,
      ringWidth * .48,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_HsvPalettePainter oldDelegate) =>
      oldDelegate.color != color;
}
