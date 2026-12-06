import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xinji/ocr/ocr_progress.dart';
import 'package:xinji/ui/widgets/home_swipe_reveal.dart';
import 'package:xinji/ui/widgets/import_progress_panel.dart';

void main() {
  for (final width in [320.0, 430.0, 800.0]) {
    for (final direction in [-1.0, 1.0]) {
      testWidgets('宽 $width 方向 $direction 的提示在实时露出区域正中', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        for (final distance in [8.0, width / 6, width / 3]) {
          await tester.pumpWidget(MaterialApp(
              home: HomeSwipeReveal(
            offset: direction * distance,
            color: Colors.red,
          )));
          final icon = find.byIcon(direction < 0
              ? Icons.bar_chart_outlined
              : Icons.settings_outlined);
          final expectedX = direction > 0 ? distance / 2 : width - distance / 2;
          expect(tester.getCenter(icon).dx, closeTo(expectedX, 0.01));
          final content =
              find.byKey(const ValueKey('home-swipe-reveal-content'));
          expect(tester.getCenter(content).dy, closeTo(320, 0.01));
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('按组件实际宽度而不是外层屏幕宽度定位', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Center(
      child: SizedBox(
          width: 240,
          height: 400,
          child: HomeSwipeReveal(offset: -80, color: Colors.red)),
    )));
    final bounds = tester.getRect(find.byType(HomeSwipeReveal));
    expect(tester.getCenter(find.byIcon(Icons.bar_chart_outlined)).dx,
        closeTo(bounds.right - 40, 0.01));
  });

  testWidgets('进度卡显示真实阶段和数量，初始化不伪造百分比', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Center(
      child: ImportProgressPanel(
          title: '步骤 2/3 · 识别文字',
          detail: '已完成 1/3 张\n第 2 张：已识别 3/8 块',
          progress: 0.5),
    ))));
    expect(find.text('当前阶段 50%'), findsOneWidget);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        0.5);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Center(
      child: ImportProgressPanel(title: '准备识别引擎', detail: '首次使用可能稍久'),
    ))));
    expect(find.textContaining('当前阶段'), findsNothing);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        isNull);
  });

  testWidgets('OCR 进行中显示可操作的取消按钮', (tester) async {
    var cancelled = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ImportProgressPanel(
            title: '步骤 2/3 · 识别文字',
            detail: '正在识别',
            onCancel: () => cancelled = true,
          ),
        ),
      ),
    ));
    expect(find.text('取消识别'), findsOneWidget);
    await tester.tap(find.text('取消识别'));
    expect(cancelled, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('解析并行识别进度，不把未知进度误显示为完成', () {
    final progress = OcrProgress.fromMap({
      'stage': 'recognizing',
      'imageCount': 3,
      'imageIndex': 1,
      'completedImages': 1,
      'completedTiles': 3,
      'totalTiles': 8,
      'fraction': 0.5,
    });
    expect(progress.imageIndex, 1);
    expect(progress.completedImages, 1);
    expect(progress.totalTiles, 8);
    expect(progress.fraction, 0.5);
    expect(OcrProgress.fromMap({}).fraction, isNull);
    expect(OcrProgress.fromMap({'fraction': double.nan}).fraction, isNull);
    expect(OcrProgress.fromMap({'fraction': 2}).fraction, 1);
  });
}
