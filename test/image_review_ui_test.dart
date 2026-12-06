import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/data/models.dart';
import 'package:xinji/ocr/merge_engine.dart';
import 'package:xinji/ocr/ocr_models.dart';
import 'package:xinji/ocr/ocr_progress.dart';
import 'package:xinji/state/app_state.dart';
import 'package:xinji/ui/image_queue_page.dart';
import 'package:xinji/ui/review_page.dart';
import 'package:xinji/ui/theme.dart';
import 'package:xinji/ui/widgets/import_progress_panel.dart';

import 'ui_refresh_test.dart' as fixture;

class PausedRecognitionState extends fixture.MemoryState {
  PausedRecognitionState() : super([]);

  final result = Completer<RecognizeOutcome>();

  @override
  Future<RecognizeOutcome> recognizeImages(
    List<String> filePaths, {
    List<String>? keepPaths,
    bool deWatermark = true,
    void Function(OcrProgress)? onProgress,
  }) {
    onProgress?.call(const OcrProgress(
      stage: 'recognizing',
      imageCount: 1,
      imageIndex: 0,
      completedTiles: 3,
      totalTiles: 8,
      fraction: .375,
    ));
    return result.future;
  }
}

MergeResult mergeResult(List<PayItemDraft> items,
        {List<PayInfo> infos = const []}) =>
    MergeResult(
      items: items,
      infos: infos,
      removedDuplicates: const [],
      issues: const [],
      grossCents: 110000,
      deductionTotalCents: 10000,
      netCents: 100000,
      overlapRemovedRows: 0,
      imageCount: 1,
    );

RecognizeOutcome outcome({
  List<PayItemDraft>? items,
  List<PayInfo> infos = const [],
  List<ParsedRow> rows = const [],
}) =>
    RecognizeOutcome(
      mergeResult(items ?? [], infos: infos),
      [
        ParsedImage(
          index: 0,
          filePath: '/missing-slip.png',
          rows: rows,
          rawText: '',
        ),
      ],
    );

List<PayItemDraft> displayItems() => [
      PayItemDraft(
        name: '基本工资',
        category: kCategoryIncome,
        amountCents: 110000,
        sourceImageIndex: 0,
      ),
      PayItemDraft(
        name: '个税',
        category: kCategoryDeduction,
        amountCents: 10000,
        sourceImageIndex: 0,
      ),
      PayItemDraft(
        name: '绩效系数',
        category: kCategoryIncome,
        valueType: kValueCoefficient,
        coefficient: 1.2,
      ),
      PayItemDraft(
        name: '推算基数',
        category: kCategoryIncome,
        valueType: kValueDerived,
        amountCents: 30000,
      ),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(
      {'review_swipe_remove_hint_shown': true}));

  testWidgets('首次进入校对页提示左滑项目可移除', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(fixture.app(
      ReviewPage.fromOutcome(
          outcome: outcome(items: displayItems()), recordType: kTypeMonthly),
      state: fixture.MemoryState([]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('左滑项目可进行移除'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片队列将拖动手柄放在缩略图前，移除替换并将添加入口放在列表后', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const MaterialApp(
        home: ImageQueuePage(paths: ['/missing-a.png', '/missing-b.png'])));
    await tester.pumpAndSettle();

    expect(find.text('替换'), findsNothing);
    expect(find.byTooltip('移除图片'), findsNWidgets(2));
    for (final path in ['/missing-a.png', '/missing-b.png']) {
      expect(
        find.byKey(ValueKey('image-${path == '/missing-a.png' ? 0 : 1}-$path')),
        findsOneWidget,
      );
    }
    expect(find.text('继续拍摄'), findsOneWidget);
    expect(find.text('相册添加'), findsOneWidget);
    expect(
        tester.getRect(find.byKey(const ValueKey('image-queue-actions'))).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(Card).last).bottom));
    expect(tester.getCenter(find.byIcon(Icons.drag_indicator).first).dx,
        lessThan(tester.getRect(find.byType(Image).first).left));

    final start = find.ancestor(
      of: find.text('开始识别'),
      matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
    );
    expect(tester.getRect(start).height, 58);
    expect(tester.getRect(start).width, lessThanOrEqualTo(320));
    expect(tester.getCenter(start).dx, closeTo(180, .1));
    expect(tester.takeException(), isNull);
  });

  test('浅色页面表面与输入框会跟随选定主色', () {
    addTearDown(() => applyAppTheme(
        seedIndex: 0,
        mode: ThemeMode.light,
        platformBrightness: Brightness.light));
    applyAppTheme(
        seedIndex: 2,
        mode: ThemeMode.light,
        platformBrightness: Brightness.light);
    final inputFill = buildTheme(seedIndex: 2).inputDecorationTheme.fillColor;

    expect(kScaffold, isNot(const Color(0xFFF7F8F7)));
    expect(kSurface, isNot(Colors.white));
    expect(kSurfaceAlt, isNot(const Color(0xFFF2F4F2)));
    expect(buildTheme(seedIndex: 2).scaffoldBackgroundColor, kScaffold);
    expect(inputFill, Colors.transparent);
  });

  testWidgets('核对明细整行可编辑，收窄操作列并保持金额对齐', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(fixture.app(
      ReviewPage.fromOutcome(
          outcome: outcome(items: displayItems()), recordType: kTypeMonthly),
      state: fixture.MemoryState([]),
    ));
    await tester.pumpAndSettle();

    final income = find.text('¥1,100.00');
    final deduction = find.text('¥100.00');
    expect(income, findsOneWidget);
    expect(deduction, findsOneWidget);
    expect(tester.widget<Text>(income).style!.color, kIncomeFg);
    expect(tester.widget<Text>(deduction).style!.color, kDeductionFg);
    expect(find.text('+¥1,100.00'), findsNothing);
    expect(find.text('-¥100.00'), findsNothing);
    expect(tester.getRect(income).right,
        closeTo(tester.getRect(deduction).right, .1));
    expect(find.text('× 1.20'), findsOneWidget);
    expect(
        tester.widget<Text>(find.text('× 1.20')).style!.color, kTextSecondary);
    expect(tester.widget<Text>(find.text('推算 ¥300.00')).style!.color,
        kTextSecondary);

    final locateButtons = find.byTooltip('定位');
    // 只有确实有来源的项目显示定位；没有来源时不渲染灰色禁用按钮。
    expect(locateButtons, findsNWidgets(2));
    final iconButtons = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '定位',
    );
    final enabled = iconButtons
        .evaluate()
        .map((element) => (element.widget as IconButton).onPressed != null)
        .toList();
    expect(enabled, everyElement(isTrue));
    expect(find.byTooltip('编辑'), findsNothing);
    expect(find.byTooltip('删除'), findsNothing);
    await tester.tap(find.text('基本工资'));
    await tester.pumpAndSettle();
    expect(find.text('编辑项目'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('信息项与合计来源定位统一在每行最右侧', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final sourceRows = [
      ParsedRow(
        name: '姓名',
        infoValue: '张三',
        kind: ParsedRowKind.info,
        raw: '姓名 张三',
        imageIndex: 0,
        top: .1,
      )..sourceBounds = [.1, .1, .3, .14],
      ParsedRow(
        name: '应发合计',
        amountCents: 110000,
        kind: ParsedRowKind.totalGross,
        raw: '应发合计 1100',
        imageIndex: 0,
        top: .8,
      )..sourceBounds = [.1, .8, .3, .84],
    ];
    await tester.pumpWidget(fixture.app(
      ReviewPage.fromOutcome(
        outcome: outcome(
          items: displayItems(),
          infos: [
            PayInfo(name: '姓名', value: '张三'),
            PayInfo(name: '工号', value: 'A1234'),
          ],
          rows: sourceRows,
        ),
        recordType: kTypeMonthly,
      ),
      state: fixture.MemoryState([]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('工号'), findsOneWidget);
    final locateButtons = find.byTooltip('定位');
    expect(locateButtons, findsWidgets);
    expect(find.text('定位'), findsNothing); // 定位统一用图标，不再混用文字按钮。
    for (final locator in locateButtons.evaluate()) {
      expect(tester.getRect(find.byWidget(locator.widget)).right,
          lessThanOrEqualTo(390));
      expect((locator.widget as Tooltip).message, '定位');
    }
    expect(
        find.byWidgetPredicate((widget) =>
            widget is IconButton &&
            widget.tooltip == '定位' &&
            widget.onPressed == null),
        findsNothing);
    await tester.tap(find.text('张三'));
    await tester.pumpAndSettle();
    expect(find.text('编辑信息项'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('重新识别期间显示原生阶段与分块进度，取消确认后恢复操作', (tester) async {
    final state = PausedRecognitionState();
    await tester.pumpWidget(fixture.app(
      ReviewPage.fromOutcome(
          outcome: outcome(items: displayItems()), recordType: kTypeMonthly),
      state: state,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('重新识别'));
    await tester.pump();
    expect(find.byType(ImportProgressPanel), findsOneWidget);
    expect(find.text('步骤 1/2 · 识别文字'), findsOneWidget);
    expect(find.textContaining('已识别 3/8 块'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .375,
    );

    state.result.complete(outcome(items: displayItems()));
    await tester.pumpAndSettle();
    expect(find.text('应用新的识别结果？'), findsOneWidget);
    await tester.tap(find.text('保留原内容'));
    await tester.pumpAndSettle();
    expect(find.byType(ImportProgressPanel), findsNothing);
    expect(find.text('重新识别'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
