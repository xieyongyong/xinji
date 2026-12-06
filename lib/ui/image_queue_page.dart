import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'theme.dart';
import 'widgets/app_tip.dart';
import 'widgets/image_viewer.dart';

class ImageQueuePage extends StatefulWidget {
  final List<String> paths;
  final bool attachments;

  const ImageQueuePage({
    super.key,
    this.paths = const [],
    this.attachments = false,
  });

  @override
  State<ImageQueuePage> createState() => _ImageQueuePageState();
}

class _ImageQueuePageState extends State<ImageQueuePage> {
  late final List<String> _paths = [...widget.paths];
  bool _picking = false;

  Future<void> _add({bool camera = false}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picker = ImagePicker();
      if (camera) {
        final file = await picker.pickImage(source: ImageSource.camera);
        if (file != null && mounted) setState(() => _paths.add(file.path));
      } else {
        final files = await picker.pickMultiImage();
        if (files.isNotEmpty && mounted) {
          setState(() => _paths.addAll(files.map((file) => file.path)));
        }
      }
    } catch (_) {
      if (mounted) showTip(context, '未能添加图片，请重试');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex >= _paths.length || _paths.length < 2) return;
    if (newIndex > oldIndex) newIndex--;
    newIndex = newIndex.clamp(0, _paths.length - 1);
    setState(() {
      _paths.insert(newIndex, _paths.removeAt(oldIndex));
    });
  }

  @override
  Widget build(BuildContext context) {
    final actionLabel = widget.attachments ? '完成' : '开始识别';
    return Scaffold(
      backgroundColor: kScaffold,
      appBar: AppBar(title: Text(widget.attachments ? '管理图片' : '确认图片')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.attachments
                    ? '按住左侧拖动排序；点缩略图预览。保存记录后才会应用图片调整。'
                    : '共 ${_paths.length} 张 · 按工资条顺序排列后开始识别。',
                style: TextStyle(color: kTextSecondary, height: 1.4),
              ),
            ),
          ),
          Expanded(
            child: _paths.isEmpty
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      _emptyState(),
                      const SizedBox(height: 12),
                      _imageActions(),
                    ],
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: _paths.length + 1,
                    onReorder: _reorder,
                    itemBuilder: (context, index) {
                      if (index == _paths.length) {
                        return KeyedSubtree(
                          key: const ValueKey('image-queue-actions'),
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: _imageActions(),
                          ),
                        );
                      }
                      return _imageCard(index);
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
          child: SizedBox(
            height: 58,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: SizedBox(
                  height: 58,
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        _picking || (!widget.attachments && _paths.isEmpty)
                            ? null
                            : () => Navigator.pop(context, _paths),
                    icon: Icon(widget.attachments
                        ? Icons.check_rounded
                        : Icons.document_scanner_outlined),
                    label: Text(actionLabel,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        decoration: cardDecoration(),
        child: Column(
          children: [
            Icon(Icons.photo_library_outlined, size: 30, color: kTextHint),
            const SizedBox(height: 10),
            Text('还没有添加图片',
                style: TextStyle(color: kTextSecondary, fontSize: 14)),
          ],
        ),
      );

  Widget _imageCard(int index) {
    final path = _paths[index];
    return Card(
      key: ValueKey('image-$index-$path'),
      color: kSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: SizedBox(
                width: 42,
                height: 68,
                child: Icon(Icons.drag_indicator, color: kTextHint),
              ),
            ),
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        ImageViewerPage(paths: _paths, initial: index)),
              ),
              borderRadius: BorderRadius.circular(9),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.file(
                  File(path),
                  width: 58,
                  height: 68,
                  cacheWidth: 180,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 58,
                    height: 68,
                    color: kSurfaceAlt,
                    child: Icon(Icons.broken_image_outlined, color: kTextHint),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('第 ${index + 1} 张',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            IconButton(
              tooltip: '移除图片',
              onPressed: _picking
                  ? null
                  : () => setState(() => _paths.removeAt(index)),
              icon: const Icon(Icons.close_rounded),
              color: kTextSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageActions() => Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _picking ? null : () => _add(camera: true),
              icon: const Icon(Icons.camera_alt_outlined),
              label: const Text('继续拍摄'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _picking ? null : () => _add(),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('相册添加'),
            ),
          ),
        ],
      );
}
