import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/core/app_settings.dart';
import 'package:xinji/core/money.dart';
import 'package:xinji/data/models.dart';
import 'package:xinji/ui/compare_page.dart';
import 'package:xinji/ui/detail_page.dart';
import 'package:xinji/ui/history_page.dart';
import 'package:xinji/ui/stats_page.dart';
import 'package:xinji/ui/theme.dart';
import 'package:xinji/ui/widgets/comparison_change_card.dart';
import 'package:xinji/ui/widgets/info_hint.dart';
import 'package:xinji/ui/widgets/salary_summary_cards.dart';
import 'ui_refresh_test.dart' as fixture;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    kMaskAmounts = false;
  });
  tearDown(() => kMaskAmounts = false);

  testWidgets('项目历史趋势使用干净的主题卡片和半透明分段筛选', (tester) async {
    final record = fixture.pay(2026, 1, 100000).copyWith(id: 1);
    await tester.pumpWidget(fixture.app(
        const ProjectHistoryPage(
            project: '基本工资与很长的项目名称',
            category: kCategoryIncome,
            valueType: kValueAmount),
        state: fixture.MemoryState([record])));
    await tester.pumpAndSettle();

    final card = tester.widget<Card>(find.byType(Card).first);
    expect(card.color, kSurface);
    expect(card.elevation, 0);
    expect(card.surfaceTintColor, Colors.transparent);
    expect(card.shape, isA<RoundedRectangleBorder>());
    final segments = tester
        .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>));
    expect(segments.showSelectedIcon, isFalse);
    final selected =
        segments.style!.backgroundColor!.resolve({WidgetState.selected});
    final unselected =
        segments.style!.backgroundColor!.resolve(<WidgetState>{});
    expect(selected, isNot(Colors.transparent));
    expect(
        selected,
        Theme.of(tester.element(find.byType(SegmentedButton<String>)))
            .colorScheme
            .primary);
    expect(unselected, Colors.white);
    expect(tester.takeException(), isNull);
  });

  testWidgets('统计雇主和年份选择整框可点并显示居中雇主选项', (tester) async {
    final state = fixture.MemoryState([
      fixture.pay(2026, 1, 100000),
      fixture.pay(2025, 1, 200000, employer: 2),
    ]);
    await tester.pumpWidget(fixture.app(const StatsPage(), state: state));
    await tester.pumpAndSettle();

    expect(find.text('全部年份'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stats-employer-selector')));
    await tester.pumpAndSettle();
    expect(find.text('选择雇主'), findsOneWidget);
    expect(find.text('当前雇主名称很长时也应该正常显示').last, findsOneWidget);
    await tester.tap(find.text('第二家公司'));
    await tester.pumpAndSettle();
    expect(state.currentEmployerId, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换雇主保留当前维度和有效年份，失效年份回到全部范围', (tester) async {
    final state = fixture.MemoryState([
      fixture.pay(2025, 1, 100000),
      fixture.pay(2024, 1, 200000, employer: 2),
    ]);
    await tester.pumpWidget(
        fixture.app(const StatsPage(initialYear: 2025), state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('项目'));
    await tester.pumpAndSettle();
    expect(find.text('2025 年'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('stats-employer-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二家公司'));
    await tester.pumpAndSettle();

    final dimensions = tester.widget<SegmentedButton<StatsDimension>>(
        find.byType(SegmentedButton<StatsDimension>));
    expect(dimensions.selected, {StatsDimension.item});
    expect(find.text('全部年份'), findsOneWidget);
    expect(
        tester.widget<Text>(find.byKey(const ValueKey('stats-total-net'))).data,
        displayCents(200000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('年份选择器在横屏高度不足时可以滚动且不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final records = [
      for (var year = 2018; year <= 2026; year++)
        fixture.pay(year, 1, year * 100),
    ];
    await tester.pumpWidget(
        fixture.app(const StatsPage(), state: fixture.MemoryState(records)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('stats-year-selector')));
    await tester.pumpAndSettle();
    expect(find.text('统计范围'), findsNothing);
    expect(find.text('今年'), findsNothing);
    expect(find.text('去年'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('输入框无主题填充，奖金辅色跟随主色搭配', () {
    final indigoTheme = buildTheme(seedIndex: 0);
    final greenTheme = buildTheme(seedIndex: 1);
    final indigoPalette = AppPalette(
        dark: false,
        seed: kSeedSchemes[0].seed,
        accent: kSeedSchemes[0].accent);
    final greenPalette = AppPalette(
        dark: false,
        seed: kSeedSchemes[1].seed,
        accent: kSeedSchemes[1].accent);

    expect(indigoTheme.inputDecorationTheme.filled, isFalse);
    expect(indigoTheme.inputDecorationTheme.fillColor, Colors.transparent);
    expect(greenTheme.inputDecorationTheme.fillColor, Colors.transparent);
    expect(indigoPalette.extra, isNot(greenPalette.extra));
    expect(indigoPalette.extraBg, isNot(greenPalette.extraBg));
  });

  testWidgets('统计页取消重复的全部工资奖金筛选', (tester) async {
    await tester.pumpWidget(fixture.app(const StatsPage(),
        state: fixture.MemoryState([fixture.pay(2026, 1, 100000)])));
    await tester.pumpAndSettle();

    expect(find.text('全部'), findsNothing);
    expect(find.text('工资'), findsNothing);
    expect(find.text('奖金'), findsNothing);
    final overview = tester.widget<Container>(find
        .ancestor(of: find.text('累计实发'), matching: find.byType(Container))
        .first);
    expect(overview.decoration, isA<BoxDecoration>());
    expect((overview.decoration as BoxDecoration).color, kSeed);
    expect(tester.takeException(), isNull);
  });

  testWidgets('统计累计实发卡片在窄屏使用紧凑尺寸', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(fixture.app(const StatsPage(),
        state: fixture.MemoryState([fixture.pay(2026, 1, 100000)])));
    await tester.pumpAndSettle();

    final card = tester
        .widget<Container>(find.byKey(const ValueKey('stats-overview-card')));
    expect(card.padding, const EdgeInsets.all(14));
    final key = find.byKey(const ValueKey('stats-overview-card'));
    final narrowSize = tester.getSize(key);
    expect(narrowSize.width, lessThan(380));
    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    final wideCard = tester.widget<Container>(key);
    expect(wideCard.padding, const EdgeInsets.all(20));
    expect(tester.getSize(key).height, lessThan(narrowSize.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('工资详情卡片先显示实发标签再显示金额', (tester) async {
    final record = fixture.pay(2026, 1, 100000).copyWith(id: 1);
    await tester.pumpWidget(fixture.app(const DetailPage(recordId: 1),
        state: fixture.MemoryState([record])));
    await tester.pumpAndSettle();

    final label =
        tester.getRect(find.byKey(const ValueKey('detail-net-label')));
    final amount =
        tester.getRect(find.byKey(const ValueKey('detail-net-value')));
    expect(label.bottom, lessThanOrEqualTo(amount.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('信息说明弹框提供主题色知道了按钮和正文样式', (tester) async {
    await tester.pumpWidget(fixture.app(
        const Scaffold(
          body: Center(
            child: InfoHint(title: '操作说明', text: '这是用于说明功能的正文内容。'),
          ),
        ),
        state: fixture.MemoryState([])));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InfoHint));
    await tester.pumpAndSettle();

    expect(find.text('操作说明'), findsOneWidget);
    final body = tester.widget<Text>(find.text('这是用于说明功能的正文内容。'));
    expect(body.style!.fontSize, 14);
    expect(find.text('知道了'), findsOneWidget);
    expect(find.byType(CloseButton), findsNothing);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('自定义主色与奖金辅色分别保存，切换预设后恢复预设色', () async {
    final settings = AppSettings();
    const custom = Color(0xFF9D315E);
    final presetAccent = settings.themeAccent;
    await settings.setCustomSeed(custom.toARGB32());
    expect(settings.themeSeed, custom);
    expect(settings.customSeedValue, custom.toARGB32());
    expect(settings.themeAccent, presetAccent);
    expect(appPalette.extra, presetAccent);

    const customAccent = Color(0xFF1685C0);
    await settings.setCustomAccent(customAccent.toARGB32());
    expect(settings.themeAccent, customAccent);
    expect(appPalette.extra, customAccent);

    await settings.setSeedIndex(4);
    expect(settings.customSeedValue, isNull);
    expect(settings.themeSeed, kSeedSchemes[4].seed);
    expect(settings.customAccentValue, isNull);
    expect(settings.themeAccent, kSeedSchemes[4].accent);
    expect(appPalette.extra, kSeedSchemes[4].accent);
  });

  test('调色盘主色、辅色和涨跌色分别保存并可重新载入', () async {
    final settings = AppSettings();
    const primary = Color(0xFFB4434C);
    const bonus = Color(0xFF1685C0);
    const up = Color(0xFF673AB7);
    const down = Color(0xFF008A9A);

    await settings.setColorPalette(
      presetIndex: 4,
      seedArgb: primary.toARGB32(),
      accentArgb: bonus.toARGB32(),
      upArgb: up.toARGB32(),
      downArgb: down.toARGB32(),
    );
    expect(settings.themeSeed, primary);
    expect(settings.themeAccent, bonus);
    expect(appPalette.extra, bonus);
    expect(settings.upColor, up);
    expect(settings.downColor, down);

    final restored = AppSettings();
    await restored.load();
    expect(restored.themeSeed, primary);
    expect(restored.themeAccent, bonus);
    expect(restored.upColor, up);
    expect(restored.downColor, down);
  });

  testWidgets('工资对比窄屏仍保持四列金额对齐', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final records = [
      fixture.pay(2025, 12, 123456789012).copyWith(id: 21),
      fixture.pay(2026, 1, 123456789112).copyWith(id: 22),
    ];
    await tester.pumpWidget(fixture.app(const ComparePage(),
        state: fixture.MemoryState(records), scale: 1.4));
    await tester.pumpAndSettle();

    final table = tester.widget<Table>(find.ancestor(
      of: find.text('基准期'),
      matching: find.byType(Table),
    ));
    expect(table.children.first.children, hasLength(4));
    expect(find.byType(InfoHint), findsOneWidget);
    final headers = tester.widgetList<Text>(find.text('基准期'));
    expect(headers.any((header) => header.style?.fontWeight == FontWeight.w700),
        isTrue);
    await tester.tap(find.byType(InfoHint));
    await tester.pumpAndSettle();
    expect(find.textContaining('扣款增加代表'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情收入扣款用颜色区分且不显示正负号', (tester) async {
    final record = fixture.pay(2026, 1, 100000).copyWith(id: 1, items: [
      PayItem(name: '基本工资', category: kCategoryIncome, amountCents: 110000),
      PayItem(name: '个税', category: kCategoryDeduction, amountCents: 10000),
      PayItem(
          name: '推算基数',
          category: kCategoryIncome,
          valueType: kValueDerived,
          amountCents: 50000),
      PayItem(name: '零扣款', category: kCategoryDeduction, amountCents: 0),
    ]);
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(fixture.app(const DetailPage(recordId: 1),
        state: fixture.MemoryState([record])));
    await tester.pumpAndSettle();
    final employer = tester.widget<Text>(find.text('当前雇主名称很长时也应该正常显示'));
    expect(employer.style!.fontSize, 15);
    expect(employer.style!.fontWeight, FontWeight.w700);
    expect(find.text('合计'), findsNWidgets(2));
    expect(find.text('收入明细合计'), findsNothing);
    expect(
        tester.getRect(find.byKey(const ValueKey('detail-net-label'))).bottom,
        lessThan(tester
            .getRect(find.byKey(const ValueKey('detail-net-value')))
            .top));
    expect(find.text('¥1,100.00'), findsWidgets);
    expect(find.text('¥100.00'), findsWidgets);
    expect(find.text('+¥1,100.00'), findsNothing);
    expect(find.text('-¥100.00'), findsNothing);
    expect(find.text('¥500.00'), findsOneWidget);
    expect(find.text('-¥0.00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('工资对比的扣款金额差额统一使用正负号', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final before = fixture.pay(2025, 12, 300000).copyWith(
      id: 11,
      grossCents: 310000,
      deductionCents: 10000,
      items: [
        PayItem(name: '工资', category: kCategoryIncome, amountCents: 310000),
        PayItem(name: '个税', category: kCategoryDeduction, amountCents: 10000),
      ],
    );
    final after = fixture.pay(2026, 1, 310000).copyWith(
      id: 12,
      grossCents: 325000,
      deductionCents: 15000,
      items: [
        PayItem(name: '工资', category: kCategoryIncome, amountCents: 325000),
        PayItem(name: '个税', category: kCategoryDeduction, amountCents: 15000),
      ],
    );
    await tester.pumpWidget(fixture.app(const ComparePage(),
        state: fixture.MemoryState([before, after])));
    await tester.pumpAndSettle();

    expect(find.text('+¥50.00'), findsWidgets);
    expect(find.textContaining('多扣'), findsNothing);
    expect(find.textContaining('少扣'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final bonus in [false, true]) {
    testWidgets('${bonus ? '奖金' : '工资'}对比增减背景使用自定义涨跌色，交换后方向一起改变',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final a = fixture.pay(2025, 12, 300000, extra: bonus).copyWith(id: 1);
      final b = fixture.pay(2026, 1, 100000, extra: bonus).copyWith(id: 2);
      await tester.pumpWidget(fixture.app(ComparePage(initialExtra: bonus),
          state: fixture.MemoryState([a, b])));
      await tester.pumpAndSettle();
      final card = find.byType(ComparisonChangeCard);
      final settings = tester.element(card).read<AppSettings>();
      await settings.setUpColor(Colors.orange.toARGB32());
      await settings.setDownColor(Colors.blue.toARGB32());
      await tester.pumpAndSettle();
      expect(tester.widget<ComparisonChangeCard>(card).difference, -200000);
      expect(
          find.descendant(of: card, matching: find.byIcon(Icons.trending_down)),
          findsOneWidget);
      final down = tester
          .widget<Container>(
              find.byKey(const ValueKey('comparison-change-card')))
          .decoration as BoxDecoration;
      expect(down.border!.top.color, Colors.blue.withValues(alpha: .35));
      expect(find.descendant(of: card, matching: find.text('-¥2,000.00')),
          findsOneWidget);
      await tester.tap(find.byTooltip('交换两期'));
      await tester.pumpAndSettle();
      expect(tester.widget<ComparisonChangeCard>(card).difference, 200000);
      final up = tester
          .widget<Container>(
              find.byKey(const ValueKey('comparison-change-card')))
          .decoration as BoxDecoration;
      expect(up.border!.top.color, Colors.orange.withValues(alpha: .35));
      expect(up.color, isNot(down.color));
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 800.0]) {
    testWidgets('全年卡与跨年横条宽 $width 放大字体，平均按有记录年份计算且打码', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final records = [
        fixture.pay(2025, 1, 100000),
        fixture.pay(2025, 1, 100000),
        fixture.pay(2026, 1, -100000)
      ];
      bool average = true;
      await tester.pumpWidget(fixture.app(
          Scaffold(
              body: SingleChildScrollView(
                  child: StatefulBuilder(
                      builder: (context, setState) => Column(children: [
                            const SalaryAnnualCard(
                                year: 2026,
                                gross: 123456789012,
                                deduction: 100000,
                                net: 123456689012,
                                months: 2),
                            CrossYearMonthCard(
                                records: records,
                                metric: '实发',
                                average: average,
                                onAverageChanged: (v) =>
                                    setState(() => average = v)),
                          ])))),
          scale: 1.4));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('salary-annual-card')), findsOneWidget);
      await tester.tap(find.text('更多分析 · 跨年同月'));
      await tester.pumpAndSettle();
      expect(find.text('¥500.00'), findsOneWidget);
      expect(find.text('2 年 · 实发平均'), findsOneWidget);
      await tester.tap(find.text('同月累计'));
      await tester.pumpAndSettle();
      expect(find.text('¥1,000.00'), findsWidgets);
      expect(find.byType(SignedAmountBar), findsWidgets);
      kMaskAmounts = true;
      await tester.tap(find.text('同月平均'));
      await tester.pumpAndSettle();
      expect(find.text('¥500.00'), findsNothing);
      expect(find.text('¥****'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
