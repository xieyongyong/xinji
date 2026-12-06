/// Actual work reported by the isolated OCR process; never a timer estimate.
class OcrProgress {
  final String stage;
  final int imageCount;
  final int imageIndex;
  final int completedImages;
  final int completedTiles;
  final int totalTiles;
  final double? fraction;

  const OcrProgress({
    required this.stage,
    required this.imageCount,
    this.imageIndex = -1,
    this.completedImages = 0,
    this.completedTiles = 0,
    this.totalTiles = 0,
    this.fraction,
  });

  factory OcrProgress.fromMap(Map<dynamic, dynamic> map) {
    int count(String key, [int fallback = 0]) =>
        (map[key] as num?)?.toInt() ?? fallback;
    final value = map['fraction'];
    return OcrProgress(
      stage: map['stage'] as String? ?? 'initializing',
      imageCount: count('imageCount'),
      imageIndex: count('imageIndex', -1),
      completedImages: count('completedImages'),
      completedTiles: count('completedTiles'),
      totalTiles: count('totalTiles'),
      fraction: value is num && value.isFinite
          ? value.toDouble().clamp(0.0, 1.0)
          : null,
    );
  }
}
