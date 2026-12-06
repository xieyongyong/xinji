import 'package:flutter/material.dart';

import '../theme.dart';

class ImportProgressPanel extends StatelessWidget {
  final String title;
  final String detail;
  final double? progress;
  final VoidCallback? onCancel;

  const ImportProgressPanel({
    super.key,
    required this.title,
    required this.detail,
    this.progress,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              semanticsLabel: title,
            ),
            const SizedBox(height: 12),
            Text(detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12.5, color: kTextSecondary, height: 1.5)),
            if (progress != null) ...[
              const SizedBox(height: 4),
              Text('当前阶段 ${(progress!.clamp(0.0, 1.0) * 100).floor()}%',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: kTextSecondary)),
            ],
            const SizedBox(height: 12),
            Text('全程离线处理，图片不会上传',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: kTextHint)),
            if (onCancel != null) ...[
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.close, size: 16),
                label: const Text('取消识别'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
