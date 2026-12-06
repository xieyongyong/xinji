import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/cloud_auto_backup.dart';
import '../core/app_settings.dart';
import '../core/app_update.dart';
import '../core/home_swipe.dart';
import '../core/money.dart';
import '../data/employer.dart';
import '../data/models.dart';
import '../security/lock_service.dart';
import '../state/app_state.dart';
import '../stats/salary_stats.dart';
import 'detail_page.dart';
import 'compare_page.dart';
import 'employer_page.dart';
import 'import_page.dart';
import 'lock_page.dart';
import 'review_page.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'widgets/app_tip.dart';
import 'widgets/home_swipe_reveal.dart';
import 'stats_page.dart';
import 'update_dialog.dart';
import 'widgets/home_action_bar.dart';
import 'year_picker.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final LockService _lock;
  Timer? _reminderTimer;
  Timer? _midnightTimer;
  bool _checkingReminder = false;
  String? _reminder;
  String? _reminderOwner;
  int _year = DateTime.now().year;

  /// 月份列表的滚动控制器，供「回到本月」精确滚动定位。
  final ScrollController _monthScrollController = ScrollController();

  /// 本月卡片的 key：卡片高度不固定（有数据/未录入不同高），
  /// 不能用 index × 固定高度估算，靠它做精确滚动定位。
  final GlobalKey _thisMonthKey = GlobalKey();

  /// 横滑手势的起点（记录 global 坐标，用来判定方向 + 避开边缘/顶部横滑区）。
  Offset? _swipeStart;
  Offset? _swipeLatest;

  /// 跟手位移：手指往左移主页左移（负）露统计，往右移主页右移（正）露设置。
  /// 左侧仅保留系统返回手势的避让区。
  double _swipeDx = 0;

  /// 松手后要打开的目标页（由本次滑动方向决定），在动画回调里用。
  Widget? _swipeTargetPage;

  /// 导入按钮随列表滚动显隐：向下滚（看历史）隐藏，回到顶部显示。
  bool _fabVisible = true;
  double _lastScrollOffset = 0;

  /// 松手后的回弹动画：跟手位移平滑归位。
  late final AnimationController _swipeController;

  /// 当前挂着的回弹 listener，重复触发前先摘掉，避免累积。
  VoidCallback? _swipeAnimListener;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lock.removeListener(_onLockChanged);
    _reminderTimer?.cancel();
    _midnightTimer?.cancel();
    _monthScrollController.removeListener(_onMonthScroll);
    _monthScrollController.dispose();
    final listener = _swipeAnimListener;
    if (listener != null) _swipeController.removeListener(listener);
    _swipeController.dispose();
    super.dispose();
  }

  /// 月份列表滚动：向下（看历史）隐藏导入按钮，向上（回顶部）显示。
  void _onMonthScroll() {
    if (!_monthScrollController.hasClients || !mounted) return;
    final offset = _monthScrollController.offset;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;
    // 留 2px 死区，避免惯性细微抖动导致按钮来回闪。
    if (delta > 2 && _fabVisible) {
      setState(() => _fabVisible = false);
    } else if (delta < -2 && !_fabVisible) {
      setState(() => _fabVisible = true);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock = context.read<LockService>();
    _lock.addListener(_onLockChanged);
    _swipeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _monthScrollController.addListener(_onMonthScroll);
    // 排成一条链：先问要不要开锁，再查更新。
    // 两个弹窗同时抢屏会叠在一起，而且"要不要加把锁"优先级更高。
    final settings = context.read<AppSettings>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybePromptLock();
      await _maybeCheckUpdate();
      // 排在最后：定时云盘备份是背景活，别跟弹窗抢时间
      if (mounted) _checkReminder();
      await CloudAutoBackup.runIfDue(settings);
    });
  }

  /// 启动时静默检查更新（一天最多一次）。
  ///
  /// 失败一律不打扰：这类"锦上添花"的功能不该在打开 App 时弹错误框。
  /// 想主动看结果去「设置 → 检查更新」。
  Future<void> _maybeCheckUpdate() async {
    final latest = await UpdateChecker.autoCheck();
    if (latest == null || !mounted) return;
    final current = await UpdateChecker.currentVersion();
    if (!mounted) return;
    await showUpdateDialog(context, latest,
        currentVersion: current, auto: true);
  }

  /// 首次使用时引导开启应用锁（只弹一次，随时可跳过）
  Future<void> _maybePromptLock() async {
    final lock = context.read<LockService>();
    if (lock.enabled || !lock.needsSetup) return;

    final sp = await SharedPreferences.getInstance();
    if (sp.getBool('lock_prompt_shown') == true) return;
    await sp.setBool('lock_prompt_shown', true);
    if (!mounted) return;

    final goSetup = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('要不要加把锁？'),
        content: const Text(
          '工资条属于敏感数据。开启应用锁后，打开薪迹需要指纹或 PIN，'
          '别人拿到你的手机也看不到工资明细。',
          style: TextStyle(height: 1.6, fontSize: 14),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('以后再说')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去设置')),
        ],
      ),
    );

    if (goSetup == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) => const SetupLockPage(allowSkip: false)),
      );
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    await context.read<AppState>().reload();
    if (mounted) _checkReminder();
  }

  /// 底部圆形悬浮按钮：主题色半透明底 + 白色图标。
  /// hero 必须两者不同，否则 Flutter 会报「多个 FAB 共用同一个 hero tag」。
  Widget _roundFab({
    required String hero,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return FloatingActionButton(
      heroTag: hero,
      tooltip: tooltip,
      onPressed: onPressed,
      backgroundColor: kSeed.withOpacity(0.88),
      foregroundColor: Colors.white,
      child: Icon(icon, size: 26),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // 金额打码的开关放在顶栏：这是随时要用的"遮挡一下"，不该藏在设置里翻三层
    final hideAmounts = context.watch<AppSettings>().hideAmounts;
    final year = _year;
    final summary = StatsBuilder.buildYear(state.scopedRecords, year);
    final now = DateTime.now();
    final employer = state.currentEmployer;
    // 已经离职的雇主不该再提醒"这个月还没录入"
    final stillActive =
        employer == null || employer.covers(now.year, now.month);

    WidgetsBinding.instance.addPostFrameCallback((_) => _checkReminder());
    final home = Scaffold(
      appBar: AppBar(
        // 左上角「薪迹」logo 即设置入口（右上角不再单独放设置按钮）。
        title: GestureDetector(
          onTap: () => _open(const SettingsPage()),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 22),
              SizedBox(width: 8),
              Text('薪迹'),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: hideAmounts ? '显示金额' : '隐藏金额（当着别人查数据时用）',
            icon: Icon(
              hideAmounts
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: () {
              context.read<AppSettings>().setHideAmounts(!hideAmounts);
              showTip(context, hideAmounts ? '金额已显示' : '金额已打码，再点一次恢复',
                  duration: const Duration(seconds: 2));
            },
          ),
          IconButton(
            tooltip: '统计（总计 / 年度 / 月度 / 项目 / 雇主）',
            // 柱状图图标，和截图一致（方框内竖条）。
            icon: const Icon(Icons.bar_chart_outlined),
            onPressed: () => _open(const StatsPage()),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(children: [
        Column(
          children: [
            // 下载进度条已改成全局浮层（见 main.dart），切到任何页面都可见。
            if (state.employers.length > 1) _employerBar(state),
            _yearBar(year),
            _summaryStrip(summary),
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('home-month-list'),
                controller: _monthScrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                child: Column(
                  children: [
                    for (final month in List.generate(12, (index) => 12 - index))
                      if (year != now.year || month <= now.month)
                        _monthListEntry(month, year, summary, state),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_reminder != null &&
            stillActive &&
            _reminderOwner == '${state.currentEmployerId}' &&
            !state.scopedRecords.any((r) =>
                r.isMonthly &&
                r.periodYear == now.year &&
                r.periodMonth == now.month))
          Positioned(
              left: 16,
              right: 16,
              bottom: 96,
              child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  color: kWarnBg,
                  child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.notifications_none),
                      title: Text(_reminder!),
                      trailing: IconButton(
                          tooltip: '关闭提醒',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _reminder = null))))),
      ]),
      // 底部两个圆形按钮：左下「回到本月」、右下「导入」，主题色半透明。
      // 向下滚看历史时一起缩没，回到顶部时一起弹回来（钱迹式）。
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: HomeActionBar(
        visible: _fabVisible,
        left: _roundFab(
          hero: 'fab_this_month',
          tooltip: '回到本月',
          icon: Icons.my_location,
          onPressed: _goToThisMonth,
        ),
        right: _roundFab(
          hero: 'fab_import',
          tooltip: '导入工资条',
          icon: Icons.add,
          onPressed: () => _open(const ImportPage()),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        // 底层双向预览：左滑露统计（右）、右滑露设置（左），跟手渐显。
        Positioned.fill(
          child: HomeSwipeReveal(offset: _swipeDx, color: kSeed),
        ),
        // 上层主页：跟手平移。去掉高斯模糊，只平移露出底层预览层。
        Transform.translate(
          offset: Offset(_swipeDx, 0),
          child: DecoratedBox(
            decoration:
                BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  // 左滑进统计、右滑进设置；起点限制避开系统返回与横滑区。
                  behavior: HitTestBehavior.deferToChild,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: _onSwipeStart,
                  onHorizontalDragUpdate: _onSwipeUpdate,
                  onHorizontalDragEnd: _onSwipeEnd,
                  child: home,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ 横滑进统计 / 设置

  /// 这个起点能不能作为横滑手势：
  /// 起点只避让两侧系统手势区（至少 24dp），顶部雇主横滑栏也让开。
  bool _swipeStartAllowed(Offset start, Size size) {
    final media = MediaQuery.of(context);
    return homeSwipeStartAllowed(
      start: start,
      size: size,
      systemGestureInsets: media.systemGestureInsets,
      topInset: media.padding.top,
      hasEmployerBar: context.read<AppState>().employers.length > 1,
    );
  }

  void _onSwipeStart(DragStartDetails d) {
    _swipeStart = d.globalPosition;
    _swipeLatest = d.globalPosition;
  }

  void _onSwipeUpdate(DragUpdateDetails d) {
    final start = _swipeStart;
    if (start == null || !mounted) return;
    _swipeLatest = d.globalPosition;

    // 无效起点的手势不让主页跟着动，否则边缘返回、雇主横滑都会带着整页偏。
    final size = MediaQuery.of(context).size;
    if (!_swipeStartAllowed(start, size)) return;

    // 双向跟手：左移露统计（负），右移露设置（正），最多 1/3 屏。
    final limit = size.width / 3;
    final dx = d.globalPosition.dx - start.dx;
    final offset = dx.clamp(-limit, limit);
    if (offset != _swipeDx) setState(() => _swipeDx = offset);
  }

  void _onSwipeEnd(DragEndDetails d) {
    final start = _swipeStart;
    final latest = _swipeLatest;
    _swipeStart = null;
    _swipeLatest = null;
    if (start == null || latest == null || !mounted) return;

    final size = MediaQuery.of(context).size;
    final dx = latest.dx - start.dx;
    final v = d.primaryVelocity;
    final limit = size.width / 3;

    // 距离超过 1/3 屏，或末端速度够快（快速轻扫）即触发；方向决定目标页。
    final farEnough = dx.abs() >= limit;
    final fastEnough = v != null && v.abs() >= 400 && (dx.sign == v.sign);
    final commit = _swipeStartAllowed(start, size) && (farEnough || fastEnough);

    if (!commit) {
      _animateSwipeBack(to: 0);
      return;
    }

    // 左滑（负）→ 统计；右滑（正）→ 设置。
    _swipeTargetPage = dx < 0 ? const StatsPage() : const SettingsPage();
    // 顺势滑完到目标侧 1/3 屏，动画尾 push 目标页。
    _animateSwipeBack(
        to: dx < 0 ? -limit : limit,
        onDone: () {
          if (!mounted) return;
          final page = _swipeTargetPage ?? const SettingsPage();
          _swipeTargetPage = null;
          // 进入要动画、返回不要过渡：push 动画一结束（新页已完全盖住主页）
          // 就把主页静默归零。不能像原来那样等 pop 返回才复位 ——
          // 那样从设置/统计返回时会看到主页偏着、底下预览层露出的那一瞬过渡。
          final route = MaterialPageRoute(builder: (_) => page);
          Navigator.of(context).push(route).then((_) async {
            if (!mounted) return;
            // 兜底：push 动画没走完就快速返回时，复位仍要保证。
            if (_swipeDx != 0) setState(() => _swipeDx = 0);
            await context.read<AppState>().reload();
          });
          // push 之后 route.animation 才挂上；进入动画一结束（新页完全盖住主页）
          // 就把主页静默归零，返回时便是正常位，不露预览层、没有过渡。
          route.animation?.addStatusListener((status) {
            if (status == AnimationStatus.completed &&
                mounted &&
                _swipeDx != 0) {
              setState(() => _swipeDx = 0);
            }
          });
        });
  }

  /// 松手后把跟手位移动画到 [to]。
  void _animateSwipeBack({required double to, VoidCallback? onDone}) {
    // 上一次动画若还没结束，先摘掉它的 listener，避免多个 listener 叠加 setState。
    final prev = _swipeAnimListener;
    if (prev != null) _swipeController.removeListener(prev);

    final from = _swipeDx;
    if (from == to) {
      onDone?.call();
      return;
    }
    final anim = Tween<double>(begin: from, end: to).animate(
      CurvedAnimation(parent: _swipeController, curve: Curves.easeOut),
    );
    void listener() {
      if (!mounted) return;
      setState(() => _swipeDx = anim.value);
    }

    _swipeAnimListener = listener;
    _swipeController
      ..reset()
      ..addListener(listener);
    _swipeController.forward().then((_) {
      _swipeController.removeListener(listener);
      if (identical(_swipeAnimListener, listener)) _swipeAnimListener = null;
      onDone?.call();
    });
  }

  // ------------------------------------------------------------ 顶部区域

  /// 雇主切换。只有一家时不显示 —— 没有可切的东西，白占一行。
  Widget _employerBar(AppState state) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        itemCount: state.employers.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == state.employers.length) {
            return GestureDetector(
              onTap: () => _open(const EmployerPage()),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 2),
                child: Icon(Icons.tune, size: 18, color: kTextHint),
              ),
            );
          }
          final Employer e = state.employers[i];
          final selected = e.id == state.currentEmployerId;
          return GestureDetector(
            onTap: () => state.switchEmployer(e.id!),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: selected ? kSeed : kSurfaceAlt,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Center(
                child: Text(
                  e.name,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: selected ? Colors.white : kTextMedium,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _yearBar(int year) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(children: [
        IconButton(
            tooltip: '上一年',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _changeHomeYear(year - 1)),
        Expanded(
            child: TextButton.icon(
          onPressed: _pickHomeYear,
          icon: Icon(Icons.calendar_month_outlined, size: 19, color: kSeed),
          label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                    '$year 年',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: kTextPrimary)),
                const SizedBox(width: 4),
                Icon(Icons.expand_more, size: 18, color: kTextHint),
              ])),
        )),
        IconButton(
            tooltip: '下一年',
            icon: const Icon(Icons.chevron_right),
            onPressed: year < DateTime.now().year
                ? () => _changeHomeYear(year + 1)
                : null),
      ]),
    );
  }

  void _changeHomeYear(int year) {
    setState(() {
      _year = year;
      _fabVisible = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _monthScrollController.hasClients)
        _monthScrollController.jumpTo(0);
    });
  }

  Future<void> _pickHomeYear() async {
    final records = context.read<AppState>().scopedRecords;
    final years = <int>{DateTime.now().year, ...records.map((r) => r.periodYear)}
        .toList();
    final netByYear = <int, int>{};
    for (final record in records) {
      netByYear.update(record.periodYear, (net) => net + record.netCents,
          ifAbsent: () => record.netCents);
    }
    final pick = await showYearPicker(
      context,
      years: years,
      initial: _year,
      netByYear: netByYear,
      title: '选择年份',
    );
    final year = pick?.year;
    if (year != null && mounted) _changeHomeYear(year);
  }

  /// 回到实时当前月份：保留全年列表，并滚动到本月卡片。
  /// 月卡高度会随记录数变化，使用 GlobalKey 让 Scrollable 计算准确位置。
  void _goToThisMonth() {
    final now = DateTime.now();
    setState(() {
      _year = now.year;
      _fabVisible = true;
    });
    // 一年只有 12 张月卡，列表在此处一次构建，下一帧即可按 key 精确定位。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _thisMonthKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.15,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Widget _summaryStrip(YearSummary s) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: kSeed,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$_year 年实发合计',
                  style: TextStyle(
                      fontSize: 12, color: Colors.white.withOpacity(0.8)),
                ),
                const SizedBox(height: 4),
                Text(
                  displayCents(s.totalNet),
                  style: moneyStyle(size: 24, color: Colors.white),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _stripMini('工资', displayCents(s.totalMonthlyNet)),
              const SizedBox(height: 3),
              _stripMini('奖金', displayCents(s.totalExtraNet)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stripMini(String label, String value) => Text(
        '$label $value',
        style: TextStyle(fontSize: 11.5, color: Colors.white.withOpacity(0.85)),
      );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkReminder();
  }

  void _onLockChanged() {
    if (!_lock.locked && !_lock.masked) _checkReminder();
  }

  Future<void> _checkReminder() async {
    if (!mounted || _checkingReminder || _lock.locked || _lock.masked) return;
    _checkingReminder = true;
    try {
      final state = context.read<AppState>();
      final now = DateTime.now();
      _midnightTimer?.cancel();
      _midnightTimer = Timer(
          DateTime(now.year, now.month, now.day + 1).difference(now),
          _checkReminder);
      final employer = state.currentEmployer;
      if (employer == null ||
          !employer.covers(now.year, now.month) ||
          state.scopedRecords.any((r) =>
              r.isMonthly &&
              r.periodYear == now.year &&
              r.periodMonth == now.month)) {
        if (_reminder != null) setState(() => _reminder = null);
        return;
      }
      final key = 'salary_reminder_${employer.id}';
      final day = '${now.year}-${now.month}-${now.day}';
      final prefs = await SharedPreferences.getInstance();
      if (!mounted ||
          prefs.getString(key) == day ||
          employer.id != state.currentEmployerId) return;
      if (ModalRoute.of(context)?.isCurrent != true ||
          _lock.locked ||
          _lock.masked) return;
      await prefs.setString(key, day);
      if (!mounted) return;
      setState(() {
        _reminder = '本月工资尚未录入，记得保存工资条';
        _reminderOwner = '${employer.id}';
      });
      _reminderTimer?.cancel();
      _reminderTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _reminder = null);
      });
    } finally {
      _checkingReminder = false;
    }
  }

  // ------------------------------------------------------------ 月份卡片

  Widget _monthListEntry(
      int month, int year, YearSummary summary, AppState state) {
    final m = summary.months[month - 1];
    final prev = month > 1
        ? summary.months[month - 2]
        : StatsBuilder.buildYear(state.scopedRecords, year - 1).months[11];
    final card = _monthCard(m, prev, year);
    return year == DateTime.now().year && month == DateTime.now().month
        ? KeyedSubtree(key: _thisMonthKey, child: card)
        : card;
  }

  Widget _monthCard(MonthSummary m, MonthSummary? prev, int year) {
    if (m.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(ReviewPage.create(year: year, month: m.month)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kDivider, style: BorderStyle.solid),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text('${m.month}月',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: kTextHint)),
                ),
                Text('未录入', style: TextStyle(fontSize: 13, color: kTextHint)),
                const Spacer(),
                Icon(Icons.add, size: 18, color: kTextHint),
              ],
            ),
          ),
        ),
      );
    }

    final monthlyNet = m.monthlyNet;
    int? delta;
    if (prev != null && prev.monthly.isNotEmpty && m.monthly.isNotEmpty) {
      delta = monthlyNet - prev.monthlyNet;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: cardDecoration(),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 70,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${m.month}月',
                            style: const TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w700)),
                        if (m.hasMultiple)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('${m.monthly.length} 笔工资',
                                style: TextStyle(
                                    fontSize: 10.5, color: kTextSecondary)),
                          ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(displayCents(m.totalNet),
                          style: moneyStyle(size: 17)),
                      if (m.monthly.isNotEmpty)
                        InkWell(
                          onTap: delta == null
                              ? null
                              : () => _open(ComparePage(
                                  year: year, focusMonth: m.month)),
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              delta == null
                                  ? '上月未录入'
                                  : delta == 0
                                      ? '较上月持平'
                                      : '较上月${delta > 0 ? '增加' : '减少'} ${displayCents(delta.abs())}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: delta == null || delta == 0
                                    ? kTextSecondary
                                    : context
                                        .read<AppSettings>()
                                        .diffColor(delta),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 每条记录一行（同月多笔：正常 + 补发 + 奖金）
            for (final r in m.monthly) _recordRow(r),
            for (final r in m.extras) _recordRow(r, isExtra: true),
          ],
        ),
      ),
    );
  }

  Widget _recordRow(PayRecord r, {bool isExtra = false}) {
    return InkWell(
      onTap: () => _open(DetailPage(recordId: r.id!)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 15,
              decoration: BoxDecoration(
                color: isExtra ? kDeductionFg : kSeed,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                isExtra ? (r.recordLabel ?? '其他收入') : '工资明细',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: kTextBody),
              ),
            ),
            if (isExtra) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: kExtraBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('额外',
                    style: TextStyle(fontSize: 10, color: kDeductionFg)),
              ),
            ],
            const SizedBox(width: 10),
            Text(
              displayCents(r.netCents),
              style: TextStyle(
                fontSize: 13.5,
                color: kTextPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 16, color: kTextFaint),
          ],
        ),
      ),
    );
  }
}
