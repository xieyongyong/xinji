import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/core/app_settings.dart';
import 'package:xinji/core/money.dart';
import 'package:xinji/data/employer.dart';
import 'package:xinji/data/models.dart';
import 'package:xinji/security/lock_service.dart';
import 'package:xinji/state/app_state.dart';
import 'package:xinji/ui/stats_page.dart';
import 'package:xinji/ui/home_page.dart';
import 'package:xinji/ui/widgets/home_action_bar.dart';
import 'package:xinji/ui/widgets/pin_confirm_dialog.dart';
import 'package:xinji/ui/widgets/stats_item_card.dart';

class MemoryState extends AppState {
  MemoryState(List<PayRecord> data) {
    records = data;
    employers = [
      Employer(id: 1, name: '当前雇主名称很长时也应该正常显示'),
      Employer(id: 2, name: '第二家公司')
    ];
    currentEmployerId = 1;
  }
  @override
  List<PayRecord> get scopedRecords =>
      records.where((r) => r.employerId == currentEmployerId).toList();
}

class CooldownLock extends LockService {
  int remaining = 2;
  @override
  int get retryAfterSeconds => remaining;
}

PayRecord pay(int year, int month, int net,
        {int employer = 1, bool extra = false}) =>
    PayRecord(
        employerId: employer,
        periodYear: year,
        periodMonth: month,
        recordType: extra ? kTypeExtra : kTypeMonthly,
        recordLabel: extra ? '很长的年度奖金与额外收入名称' : null,
        grossCents: net + 10000,
        deductionCents: 10000,
        netCents: net,
        createdAt: 1,
        updatedAt: 1,
        items: [
          PayItem(
              name: '基本工资与很长的项目名称',
              category: kCategoryIncome,
              amountCents: net + 10000),
          PayItem(name: '个税', category: kCategoryDeduction, amountCents: 10000)
        ]);

Widget app(Widget page, {AppState? state, double scale = 1}) => MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(
              value: state ?? MemoryState([])),
          ChangeNotifierProvider(create: (_) => AppSettings()),
          ChangeNotifierProvider(create: (_) => LockService())
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: page));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    kMaskAmounts = false;
  });
  tearDown(() => kMaskAmounts = false);

  testWidgets('首页只按年切换，显示全年月份并将环比放在金额下方', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'lock_prompt_shown': true,
      'update_last_check': now.millisecondsSinceEpoch,
    });
    await tester.pumpWidget(app(const HomePage(),
        state: MemoryState([
          pay(now.year, 1, 100000),
          pay(now.year - 1, 12, 80000),
        ])));
    await tester.pumpAndSettle();
    expect(find.byTooltip('历史查找'), findsNothing);
    expect(find.text('${now.year} 年'), findsOneWidget);
    expect(find.text('选择年月'), findsNothing);
    expect(find.text('查看全年'), findsNothing);
    expect(find.text('1月'), findsOneWidget);
    final month = find.text('1月');
    final netCandidates = find.text('¥1,000.00');
    final monthRect = tester.getRect(month);
    final netRects = List.generate(
      netCandidates.evaluate().length,
      (index) => tester.getRect(netCandidates.at(index)),
    );
    final monthNetIndex = netRects.indexOf(netRects.reduce((a, b) =>
        (a.center.dy - monthRect.center.dy).abs() <=
                (b.center.dy - monthRect.center.dy).abs()
            ? a
            : b));
    final net = netCandidates.at(monthNetIndex);
    expect(tester.getRect(month).left, lessThan(tester.getRect(net).left));
    expect(find.text('较上月增加 ¥200.00'), findsOneWidget);
    expect(tester.widgetList(find.byType(HomeActionBar)).length, 1);
    await tester.tap(find.text('${now.year} 年'));
    await tester.pumpAndSettle();
    expect(find.text('选择年份'), findsOneWidget);
    expect(find.text('全部年份'), findsNothing);
    expect(find.text('查看全年'), findsNothing);
    await tester.tap(find.text('${now.year} 年').last);
    await tester.pumpAndSettle();
    expect(find.text('较上月增加 ¥200.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('PIN 错误留在弹窗内，重新输入正确后返回成功', (tester) async {
    final lock = LockService();
    await lock.setupPin(
        pin: '1234', hintText: 'answer', enableBiometric: false);
    bool? result;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      result = await showDialog<bool>(
                          context: context,
                          builder: (_) => PinConfirmDialog(lock: lock));
                    },
                    child: const Text('验证'))))));
    await tester.tap(find.text('验证'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9999');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('PIN 不正确，请重新输入'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PIN 冷却禁用验证，结束后恢复且定时器随弹窗销毁', (tester) async {
    final lock = CooldownLock();
    await tester.pumpWidget(MaterialApp(home: PinConfirmDialog(lock: lock)));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    lock.remaining = 0;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('项目独立展开，打码隐藏金额与占比', (tester) async {
    kMaskAmounts = true;
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(Scaffold(
        body: Row(children: [
      for (final title in ['收入', '扣款'])
        Expanded(
            child: StatsItemCard(
                title: title,
                entries: List.generate(9, (i) => MapEntry('$title项目$i', 10000)),
                color: Colors.blue)),
    ]))));
    await tester.pumpAndSettle();
    expect(find.text('收入项目8'), findsNothing);
    await tester.tap(find.text('查看全部 9 项').first);
    await tester.pumpAndSettle();
    expect(find.text('收入项目8'), findsOneWidget);
    expect(find.text('扣款项目8'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('¥****'), findsWidgets);
  });

  testWidgets('雇主维度顶栏与年份使用全部雇主，其他维度仅当前雇主', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(const StatsPage(),
        state: MemoryState([
          pay(2026, 1, 100000),
          pay(2024, 1, 200000, employer: 2),
        ])));
    await tester.pumpAndSettle();
    String? total() =>
        tester.widget<Text>(find.byKey(const ValueKey('stats-total-net'))).data;
    expect(total(), displayCents(100000));
    await tester.tap(find.text('雇主'));
    await tester.pumpAndSettle();
    expect(total(), displayCents(300000));
    expect(find.text('全部雇主'), findsOneWidget);
    await tester.tap(find.text('全部年份'));
    await tester.pumpAndSettle();
    expect(find.text('2024 年'), findsOneWidget);
    await tester.tap(find.text('2024 年'));
    await tester.pumpAndSettle();
    expect(total(), displayCents(200000));
    await tester.tap(find.text('年度'));
    await tester.pumpAndSettle();
    expect(total(), displayCents(100000));
    expect(find.text('全部年份'), findsOneWidget);
  });

  for (final width in [320.0, 800.0, 1200.0]) {
    testWidgets('底部按钮宽 $width 保持在底部并独立淡出', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var visible = true;
      var taps = 0;
      late StateSetter refresh;
      await tester.pumpWidget(
          MaterialApp(home: StatefulBuilder(builder: (context, set) {
        refresh = set;
        return Scaffold(
            floatingActionButtonLocation:
                FloatingActionButtonLocation.centerFloat,
            floatingActionButton: HomeActionBar(
                visible: visible,
                left: FloatingActionButton(
                    heroTag: 'left',
                    key: const ValueKey('left'),
                    onPressed: () => taps++,
                    child: const Icon(Icons.today)),
                right: FloatingActionButton(
                    heroTag: 'right',
                    key: const ValueKey('right'),
                    onPressed: () => taps++,
                    child: const Icon(Icons.add))));
      })));
      final left = find.byKey(const ValueKey('left'));
      final right = find.byKey(const ValueKey('right'));
      final beforeLeft = tester.getCenter(left);
      final beforeRight = tester.getCenter(right);
      expect(beforeLeft.dy, greaterThan(700));
      expect(beforeRight.dx - beforeLeft.dx, lessThanOrEqualTo(560));
      await tester.tap(left);
      expect(taps, 1);
      refresh(() => visible = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getCenter(left).dx, closeTo(beforeLeft.dx, .01));
      expect(tester.getCenter(right).dx, closeTo(beforeRight.dx, .01));
      expect(tester.getCenter(left).dy, greaterThan(beforeLeft.dy));
      await tester.pumpAndSettle();
      await tester.tap(left, warnIfMissed: false);
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 360.0, 800.0]) {
    testWidgets('统计四维度宽 $width 大额、负数、长名称不溢出', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = MemoryState([
        pay(2026, 1, 123456789012),
        pay(2026, 2, -900000),
        pay(2025, 1, 300000),
        pay(2025, 2, -800000),
        pay(2025, 3, 400000, extra: true),
        pay(2024, 1, 900000, employer: 2)
      ]);
      await tester.pumpWidget(app(const StatsPage(), state: state, scale: 1.4));
      await tester.pumpAndSettle();
      for (final dimension in ['年度', '月度', '项目', '雇主']) {
        await tester.drag(find.byType(ListView).first, const Offset(0, 10000));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(dimension));
        await tester.tap(find.text(dimension));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, -380));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dimension);
        if (dimension == '月度') {
          await tester.drag(
              find.byType(ListView).first, const Offset(0, -10000));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('更多分析 · 跨年同月'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('更多分析 · 跨年同月'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '跨年合并负数');
        }
      }
    });
  }
}
