import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A compact hue ring with a saturation/value square, following the familiar
/// color-wheel interaction used by visual palette editors.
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

  void _update(Offset point, HSVColor current) {
    final center = Offset(size / 2, size / 2);
    final radius = size * .385;
    final ringWidth = size * .085;
    final distance = (point - center).distance;
    if ((distance - radius).abs() <= ringWidth * .9) {
      final radians = math.atan2(point.dy - center.dy, point.dx - center.dx);
      final hue = (radians * 180 / math.pi + 90 + 360) % 360;
      onChanged(HSVColor.fromAHSV(1, hue, current.saturation, current.value)
          .toColor());
      return;
    }

    final squareSize = size * .50;
    final left = center.dx - squareSize / 2;
    final top = center.dy - squareSize / 2;
    if (point.dx < left ||
        point.dx > left + squareSize ||
        point.dy < top ||
        point.dy > top + squareSize) return;
    final saturation = ((point.dx - left) / squareSize).clamp(0.0, 1.0);
    final value = (1 - (point.dy - top) / squareSize).clamp(0.0, 1.0);
    onChanged(HSVColor.fromAHSV(1, current.hue, saturation, value).toColor());
  }

  @override
  Widget build(BuildContext context) {
    final selected = HSVColor.fromColor(color);
    return Semantics(
      label: '自定义配色：拖动色环调整色相，拖动方块调整饱和度和明度',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (event) => _update(event.localPosition, selected),
        onPanUpdate: (event) => _update(event.localPosition, selected),
        child: CustomPaint(
          size: Size.square(size),
          painter: _HsvPalettePainter(selected),
        ),
      ),
    );
  }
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
