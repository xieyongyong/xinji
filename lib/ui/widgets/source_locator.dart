import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'image_viewer.dart';

Map<String, dynamic>? savedSource(PayRecord record, int index) {
  final sources = record.extra?['item_sources'];
  if (sources is! List ||
      index < 0 ||
      index >= sources.length ||
      sources[index] is! Map) return null;
  return Map<String, dynamic>.from(sources[index] as Map);
}

bool validSource(List<PayImage> images, Map<String, dynamic>? source) {
  final index = source?['image'];
  return index is int && index >= 0 && index < images.length;
}

void locateSource(
    BuildContext context, List<PayImage> images, Map<String, dynamic>? source) {
  final index = source?['image'];
  if (index is! int || index < 0 || index >= images.length) return;
  final box = source?['box'];
  if (box is List &&
      box.length == 4 &&
      box.every((e) => e is num && e.isFinite) &&
      (box[2] as num) > (box[0] as num) &&
      (box[3] as num) > (box[1] as num)) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => SourceImagePage(
                path: images[index].filePath,
                bounds: box
                    .cast<num>()
                    .map((n) => n.toDouble().clamp(0.0, 1.0))
                    .toList())));
  } else {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ImageViewerPage(
                paths: images.map((e) => e.filePath).toList(),
                initial: index)));
  }
}

class LocateButton extends StatelessWidget {
  final VoidCallback onPressed;

  /// 图标色；不传时用当前主题的次要文字色。
  /// 不能写成默认值 `= kTextSecondary`：那是运行时 getter，不是常量。
  final Color? color;

  /// 紧凑尺寸：要跟金额/文字放在同一行时用，避免 40 高把行撑开
  final bool compact;
  const LocateButton({
    super.key,
    required this.onPressed,
    this.color,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) => SizedBox(
        width: compact ? 28 : 34,
        height: compact ? 28 : 40,
        child: IconButton(
          tooltip: '定位',
          onPressed: onPressed,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          icon: Icon(Icons.my_location_outlined,
              size: compact ? 15 : 17, color: color ?? kTextSecondary),
        ),
      );
}

class SourceImagePage extends StatefulWidget {
  final String path;
  final List<double> bounds;
  const SourceImagePage({super.key, required this.path, required this.bounds});
  @override
  State<SourceImagePage> createState() => _SourceImagePageState();
}

class _SourceImagePageState extends State<SourceImagePage> {
  final _transform = TransformationController();
  late final Future<Size> _size = _readSize();
  bool _positioned = false;
  Future<Size> _readSize() async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(widget.path);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: const Text('来源定位'),
          actions: [CloseButton(onPressed: () => Navigator.pop(context))]),
      body: FutureBuilder<Size>(
          future: _size,
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return const Center(child: Text('原图不可用，请重新添加或识别'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            return LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height =
                  width * snapshot.data!.height / snapshot.data!.width;
              final b = widget.bounds;
              if (!_positioned) {
                _positioned = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  final y =
                      ((b[1] + b[3]) / 2 * height - constraints.maxHeight / 2)
                          .clamp(
                              0.0,
                              height > constraints.maxHeight
                                  ? height - constraints.maxHeight
                                  : 0.0);
                  _transform.value = Matrix4.translationValues(0, -y, 0);
                });
              }
              return InteractiveViewer(
                  transformationController: _transform,
                  constrained: false,
                  minScale: .5,
                  maxScale: 6,
                  child: SizedBox(
                      width: width,
                      height: height,
                      child: Stack(children: [
                        Positioned.fill(
                            child: Image.file(File(widget.path),
                                cacheWidth: 1400, fit: BoxFit.fill)),
                        Positioned(
                            left: b[0] * width,
                            top: b[1] * height,
                            width: ((b[2] - b[0]) * width).clamp(8.0, width),
                            height:
                                ((b[3] - b[1]) * height).clamp(10.0, height),
                            child: IgnorePointer(
                                child: Container(
                                    decoration: BoxDecoration(
                                        color: const Color(0x33FFB300),
                                        border: Border.all(
                                            color: Colors.orange, width: 2))))),
                      ])));
            });
          }));
}
