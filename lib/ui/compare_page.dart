import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_settings.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../stats/salary_stats.dart';
import 'theme.dart';
import 'widgets/comparison_change_card.dart';
import 'widgets/info_hint.dart';

/// 两期逐项对比：看出哪一项多了、哪一项少了。
///
/// 两个关键点：
/// 1. **可以跨年**（2025-12 ↔ 2026-01）—— 只按"年"取数据时，跨年对比根本选不出来；
/// 2. 除了钱，还比**绩效系数**和**信息项**（部门、应出勤天数…）——
///    "绩效工资少了 800" 往往答案在系数上，只有金额对比看不出来。
///
/// 两种对比模式：
/// - 「月度工资」：逐项环比（收入/扣款/系数/信息项），奖金不掺进来以免失真；
/// - 「奖金」：两笔额外收入对比（按记录选，因为奖金不定期、同月可多笔）。
class ComparePage extends StatefulWidget {
  /// 进来时优先看哪一年（可空：空则取最近两期）
  final int? year;

  /// 进来时 B 侧优先看这个月（从统计页点柱子进来时用）
  final int? focusMonth;

  /// 进来时默认模式：extra = 奖金对比
  final bool initialExtra;

  const ComparePage({
    super.key,
    this.year,
    this.focusMonth,
    this.initialExtra = false,
  });

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  /// false = 月度工资对比，true = 奖金对比
  late bool _extraMode = widget.initialExtra;

  /// 期间键：year * 100 + month（月度模式）
  int? _keyA;
  int? _keyB;

  /// 奖金记录 id（奖金模式）
  int? _extraIdA;
  int? _extraIdB;

  /// 哪些卡片展开了"无变化项目"
  final Set<String> _expandedGroups = {};

  AppSettings get _settings => context.watch<AppSettings>();

  static int _keyOf(MonthSummary m) => m.year * 100 + m.month;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final employerName = state.currentEmployer?.name;

    // 奖金模式：两笔额外收入对比
    if (_extraMode) return _buildExtraCompare(state, employerName);

    // 只看当前雇主，且只看有月度工资的期
    final periods = StatsBuilder.buildPeriods(state.scopedRecords)
        .where((m) => m.monthly.isNotEmpty)
        .toList();

    if (periods.length < 2) {
      return Scaffold(
        appBar: AppBar(title: const Text('工资对比')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _modeSwitch(),
                const SizedBox(height: 20),
                Icon(Icons.compare_arrows, size: 40, color: kTextFaint),
                const SizedBox(height: 14),
                Text(
                  periods.isEmpty ? '还没有月度工资记录' : '只有一个月的数据，至少要两个月才能对比',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13.5, color: kTextSecondary, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final keys = periods.map(_keyOf).toList();
    final bKey =
        _keyB != null && keys.contains(_keyB) ? _keyB! : _defaultB(periods);
    final aKey = _keyA != null && keys.contains(_keyA) && _keyA != bKey
        ? _keyA!
        : _defaultA(keys, bKey);

    final a = periods.firstWhere((m) => _keyOf(m) == aKey);
    final b = periods.firstWhere((m) => _keyOf(m) == bKey);
    final cmp = StatsBuilder.compare(a, b);

    return Scaffold(
      appBar: AppBar(
        title: const Text('工资对比'),
        bottom: employerName == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(20),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('$employerName · 可跨年选择',
                      style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
                ),
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _modeSwitch(),
          const SizedBox(height: 16),
          _pickerRow(periods, aKey, bKey),
          const SizedBox(height: 14),
          _headlineCard(cmp),
          const SizedBox(height: 14),
          _totalsCompare(cmp),
          const SizedBox(height: 14),
          _diffCard(
            title: '收入项变化',
            color: kIncomeFg,
            diffs: cmp.incomeDiffs,
            emptyHint: '两期收入项目完全相同',
          ),
          const SizedBox(height: 14),
          if (cmp.deductionDiffs.isNotEmpty)
            _diffCard(
              title: '扣款项变化',
              color: kDeductionFg,
              diffs: cmp.deductionDiffs,
              emptyHint: '两期扣款项目完全相同',
            ),
          const SizedBox(height: 14),
          if (cmp.coefDiffs.isNotEmpty || cmp.derivedDiffs.isNotEmpty)
            _metricCard(cmp),
          const SizedBox(height: 14),
          if (cmp.infoDiffs.isNotEmpty) _infoCard(cmp.infoDiffs),
        ],
      ),
    );
  }

  /// 默认 B：优先焦点月（且优先 widget.year 那年），否则最近一期
  int _defaultB(List<MonthSummary> periods) {
    final focus = widget.focusMonth;
    final year = widget.year;
    for (final m in periods.reversed) {
      if (year != null && m.year != year) continue;
      if (focus != null && m.month != focus) continue;
      return _keyOf(m);
    }
    return _keyOf(periods.last);
  }

  /// 默认 A：B 的前一期；B 已经是第一期就取最后一期
  int _defaultA(List<int> keys, int bKey) {
    final i = keys.indexOf(bKey);
    if (i > 0) return keys[i - 1];
    return keys.last;
  }

  Widget _pickerRow(List<MonthSummary> periods, int aKey, int bKey) {
    return Row(
      children: [
        Expanded(
          child: _periodField(
              '基准期', aKey, bKey, periods, (v) => setState(() => _keyA = v)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 18, 6, 0),
          child: SizedBox(
            width: 38,
            height: 38,
            child: IconButton.filledTonal(
                tooltip: '交换两期',
                style: IconButton.styleFrom(
                  backgroundColor: kSurfaceAlt,
                  foregroundColor: kTextBody,
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.swap_horiz, size: 19),
                onPressed: () => setState(() {
                      _keyA = bKey;
                      _keyB = aKey;
                    })),
          ),
        ),
        Expanded(
          child: _periodField(
              '对比期', bKey, aKey, periods, (v) => setState(() => _keyB = v)),
        ),
      ],
    );
  }

  Widget _periodField(
    String label,
    int value,
    int otherKey,
    List<MonthSummary> periods,
    ValueChanged<int> onPicked,
  ) {
    final m = periods.firstWhere((e) => _keyOf(e) == value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () async {
            final picked = await _pickPeriod(periods,
                exclude: otherKey, initial: value, selected: {value, otherKey});
            if (picked != null) onPicked(picked);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kDivider),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${m.year}年${m.month}月',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: kTextPrimary),
                  ),
                ),
                Icon(Icons.expand_more, size: 18, color: kTextHint),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child:
                Text(displayCents(m.monthlyNet), style: moneyStyle(size: 18))),
      ],
    );
  }

  /// 选月份：年份一行 + 12 个月格子。
  ///
  /// 为什么不用下拉：月份一多（三年就 36 项）下拉列表要滚很久，
  /// 而且"哪个月有记录"完全看不出来，只能盲选。格子铺开后一眼看全，
  /// 没记录的月份直接置灰点不动。
  Future<int?> _pickPeriod(
    List<MonthSummary> periods, {
    required int exclude,
    required int initial,
    required Set<int> selected,
  }) {
    final byKey = {for (final m in periods) _keyOf(m): m};
    final years = periods.map((e) => e.year).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    var year = initial ~/ 100;
    if (!years.contains(year)) year = years.first;

    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: kSurface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('选择月份',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                if (years.length > 1)
                  SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: years.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final y = years[i];
                        final selected = y == year;
                        return GestureDetector(
                          onTap: () => setSheet(() => year = y),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected ? kSeed : kSurfaceAlt,
                              borderRadius: BorderRadius.circular(17),
                            ),
                            child: Text(
                              '$y 年',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: selected ? Colors.white : kTextMedium,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (years.length > 1) const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.5,
                  children: [
                    for (var m = 1; m <= 12; m++)
                      _monthCell(
                        ctx,
                        year: year,
                        month: m,
                        summary: byKey[year * 100 + m],
                        isOtherSide: year * 100 + m == exclude,
                        selected: selected.contains(year * 100 + m),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _monthCell(
    BuildContext sheetCtx, {
    required int year,
    required int month,
    required MonthSummary? summary,
    required bool isOtherSide,
    required bool selected,
  }) {
    final key = year * 100 + month;
    // 没记录的月份、以及另一侧已经选中的月份都不让点（两边同一期没有意义）
    final enabled = summary != null && !isOtherSide;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: enabled ? () => Navigator.pop(sheetCtx, key) : null,
      child: Container(
        decoration: BoxDecoration(
          color: enabled ? (selected ? kSeed : kSurface) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected && enabled ? kSeed : Colors.transparent,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$month 月',
              style: TextStyle(
                fontSize: 13,
                fontWeight: enabled ? FontWeight.w600 : FontWeight.normal,
                color: selected && enabled
                    ? Colors.white
                    : enabled
                        ? kTextPrimary
                        : kTextFaint,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              summary == null
                  ? '—'
                  : (isOtherSide ? '已选' : displayCents(summary.monthlyNet)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: selected && enabled
                    ? Colors.white.withValues(alpha: .8)
                    : enabled
                        ? kTextHint
                        : kTextFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headlineCard(MonthComparison c) =>
      ComparisonChangeCard(difference: c.netDiff);

  Widget _totalsCompare(MonthComparison c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
                child: Text('合计变化',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            const InfoHint(
              title: '金额对比说明',
              text: '金额变化会按主题里的涨跌颜色显示。扣款增加代表从工资中扣除的金额增加。'
                  '绩效系数和信息项只作参考，不计入合计。',
            ),
          ]),
          const SizedBox(height: 4),
          _comparisonTable([
            ('应发', c.a.monthlyGross, c.b.monthlyGross),
            ('代扣', c.a.monthlyDeduction, c.b.monthlyDeduction),
            ('实发', c.a.monthlyNet, c.b.monthlyNet),
          ]),
        ],
      ),
    );
  }

  Widget _comparisonTable(List<(String, int, int)> rows) {
    Widget cell(String text,
            {TextAlign align = TextAlign.right, TextStyle? style}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: style,
          ),
        );

    Widget amountCell(String text, TextStyle style) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(text, maxLines: 1, style: style),
            ),
          ),
        );

    Widget headerCell(String text,
            {bool first = false, bool difference = false}) =>
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          decoration: BoxDecoration(
            color: difference ? kSeed.withValues(alpha: .10) : kSurfaceAlt,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: first ? TextAlign.left : TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: difference ? kSeed : kTextPrimary,
            ),
          ),
        );

    return Table(
      columnWidths: const {
        0: FixedColumnWidth(50),
        1: FlexColumnWidth(1),
        2: FlexColumnWidth(1),
        3: FlexColumnWidth(1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
        horizontalInside: BorderSide(color: kDivider, width: .7),
      ),
      children: [
        TableRow(
          children: [
            headerCell('项目', first: true),
            headerCell('基准期'),
            headerCell('对比期'),
            headerCell('差额', difference: true),
          ],
        ),
        for (final (label, before, after) in rows)
          TableRow(
            children: [
              cell(label,
                  align: TextAlign.left,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: label == '实发' ? kTextPrimary : kTextBody,
                      fontWeight:
                          label == '实发' ? FontWeight.w700 : FontWeight.w600)),
              amountCell(
                displayCents(before),
                moneyStyle(
                    size: label == '实发' ? 13 : 12,
                    weight: label == '实发' ? FontWeight.w700 : FontWeight.w500,
                    color: label == '实发' ? kSeed : kTextPrimary),
              ),
              amountCell(
                displayCents(after),
                moneyStyle(
                    size: label == '实发' ? 13 : 12,
                    weight: label == '实发' ? FontWeight.w700 : FontWeight.w500,
                    color: label == '实发' ? kSeed : kTextPrimary),
              ),
              amountCell(
                after == before
                    ? '持平'
                    : displayCents(after - before, withSign: true),
                moneyStyle(
                  size: 11.5,
                  color: after == before
                      ? kTextHint
                      : _settings.diffColor(after - before),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _diffCard({
    required String title,
    required Color color,
    required List<ItemDiff> diffs,
    required String emptyHint,
  }) {
    // 有变化的默认展开；无变化的默认收起，点一下才看得到具体哪几项没动
    final changed =
        diffs.where((d) => d.diff != 0 || d.isNew || d.isGone).toList();
    final unchanged =
        diffs.where((d) => !(d.diff != 0 || d.isNew || d.isGone)).toList();
    final expanded = _expandedGroups.contains(title);

    return _cardShell(
      title: title,
      color: color,
      trailing: '${changed.length} 项变化',
      children: [
        if (changed.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(emptyHint,
                style: TextStyle(fontSize: 12.5, color: kTextHint)),
          ),
        for (final d in changed) _diffRow(d),
        if (unchanged.isNotEmpty) ...[
          const SizedBox(height: 4),
          _expandToggle(
            title: title,
            expanded: expanded,
            count: unchanged.length,
          ),
          if (expanded)
            for (final d in unchanged)
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: _diffRow(d),
              ),
        ],
      ],
    );
  }

  Widget _expandToggle({
    required String title,
    required bool expanded,
    required int count,
  }) {
    return InkWell(
      onTap: () => setState(() {
        if (expanded) {
          _expandedGroups.remove(title);
        } else {
          _expandedGroups.add(title);
        }
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(
              expanded ? '收起无变化项目' : '查看 $count 项无变化项目',
              style: TextStyle(fontSize: 11.8, color: kSeed),
            ),
            Icon(expanded ? Icons.expand_less : Icons.expand_more,
                size: 15, color: kSeed),
          ],
        ),
      ),
    );
  }

  Widget _cardShell({
    required String title,
    required Color color,
    required String trailing,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                    color: color, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text(trailing,
                  style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _diffRow(ItemDiff d) {
    final color = _settings.diffColor(d.diff);

    final flat = d.diff == 0;
    // 新增 / 消失也要给真实金额："本月无此项"看不出到底差了多少
    final amountText = flat ? '持平' : displayCents(d.diff, withSign: true);

    String subtitle;
    if (d.isNew) {
      subtitle = '基准期没有这项';
    } else if (d.isGone) {
      subtitle = '对比期没有 · 基准期 ${displayCents(d.aCents)}';
    } else {
      subtitle = '${displayCents(d.aCents)} → ${displayCents(d.bCents)}'
          '${!kMaskAmounts && d.changeRate != null ? '  ${(d.changeRate! * 100).toStringAsFixed(1)}%' : ''}';
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: d.isNotable ? 7 : 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.name,
                  style: TextStyle(
                    fontSize: 13,
                    color: kTextPrimary,
                    fontWeight:
                        d.isNotable ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 10.5, color: kTextHint),
                ),
              ],
            ),
          ),
          Text(
            amountText,
            style: TextStyle(
              fontSize: 13,
              color: flat ? kTextHint : color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// 绩效与系数：系数型 + 推算值
  Widget _metricCard(MonthComparison c) {
    final changedCoef = c.coefDiffs.where((d) => d.changed).toList();
    final unchangedCoef = c.coefDiffs.where((d) => !d.changed).toList();
    final changedDerived = c.derivedDiffs.where((d) => d.diff != 0).toList();
    final unchangedDerived = c.derivedDiffs.where((d) => d.diff == 0).toList();
    final expanded = _expandedGroups.contains('绩效与系数');
    final totalChanged = changedCoef.length + changedDerived.length;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                    color: kSeed, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 8),
              const Text('绩效与系数',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('$totalChanged 项变化',
                  style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '系数不是钱，但它决定了绩效工资按几倍发',
            style: TextStyle(fontSize: 11, color: kTextHint),
          ),
          const SizedBox(height: 8),
          if (changedCoef.isEmpty && changedDerived.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text('两期系数与基数完全相同',
                  style: TextStyle(fontSize: 12.5, color: kTextHint)),
            ),
          for (final d in changedCoef) _coefRow(d),
          for (final d in changedDerived) _diffRow(d),
          if (unchangedCoef.isNotEmpty || unchangedDerived.isNotEmpty) ...[
            const SizedBox(height: 4),
            _expandToggle(
              title: '绩效与系数',
              expanded: expanded,
              count: unchangedCoef.length + unchangedDerived.length,
            ),
            if (expanded) ...[
              for (final d in unchangedCoef) _coefRow(d),
              for (final d in unchangedDerived) _diffRow(d),
            ],
          ],
        ],
      ),
    );
  }

  Widget _coefRow(CoefDiff d) {
    final Color color;
    if (!d.changed) {
      color = kTextHint;
    } else if (d.diff >= 0) {
      color = kSeed;
    } else {
      color = kDeductionFg;
    }

    String right;
    if (!d.changed) {
      right = '持平';
    } else if (d.isNew) {
      right = '新增 ${d.b!.toStringAsFixed(2)}';
    } else if (d.isGone) {
      right = '对比期无 · 基准期 ${d.a!.toStringAsFixed(2)}';
    } else {
      right = '${d.diff > 0 ? '+' : ''}${d.diff.toStringAsFixed(2)}';
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: d.changed ? 7 : 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.name,
                  style: TextStyle(
                    fontSize: 13,
                    color: kTextPrimary,
                    fontWeight: d.changed ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                Text(
                  '${d.a?.toStringAsFixed(2) ?? '—'} → ${d.b?.toStringAsFixed(2) ?? '—'}',
                  style: TextStyle(fontSize: 10.5, color: kTextHint),
                ),
              ],
            ),
          ),
          Text(
            right,
            style: TextStyle(
                fontSize: 13, color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// 信息项：部门、薪级、应出勤天数这些只记录不前合计的内容
  Widget _infoCard(List<InfoDiff> diffs) {
    final changed = diffs.where((d) => d.changed).toList();
    final unchanged = diffs.where((d) => !d.changed).toList();
    final expanded = _expandedGroups.contains('信息项变化');

    return _cardShell(
      title: '信息项变化',
      color: kTextMedium,
      trailing: '${changed.length} 项变化',
      children: [
        if (changed.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('两期信息项完全相同',
                style: TextStyle(fontSize: 12.5, color: kTextHint)),
          ),
        for (final d in changed) _infoRow(d),
        if (unchanged.isNotEmpty) ...[
          const SizedBox(height: 4),
          _expandToggle(
            title: '信息项变化',
            expanded: expanded,
            count: unchanged.length,
          ),
          if (expanded)
            for (final d in unchanged) _infoRow(d),
        ],
      ],
    );
  }

  Widget _infoRow(InfoDiff d) {
    final a = d.inA ? d.aValue : '—';
    final b = d.inB ? d.bValue : '—';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: d.changed ? 7 : 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              d.name,
              style: TextStyle(
                fontSize: 12.5,
                color: kTextPrimary,
                fontWeight: d.changed ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
          Expanded(
            child: Text(
              '$a → $b',
              style: TextStyle(
                fontSize: 12.5,
                color: d.changed ? kTextBody : kTextHint,
                height: 1.4,
              ),
            ),
          ),
          if (d.changed)
            Text('已变化', style: TextStyle(fontSize: 10.5, color: kSeed)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 模式切换

  Widget _modeSwitch() {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      style: themedSegmentedButtonStyle(context),
      segments: const [
        ButtonSegment(value: false, label: Text('月度工资')),
        ButtonSegment(value: true, label: Text('奖金')),
      ],
      selected: {_extraMode},
      onSelectionChanged: (s) => setState(() => _extraMode = s.first),
    );
  }

  // ------------------------------------------------------------ 奖金对比

  Widget _buildExtraCompare(AppState state, String? employerName) {
    // 奖金 = 额外收入记录。按月/名目排列，供两笔互相比。
    final extras = state.scopedRecords
        .where((r) => r.recordType == kTypeExtra)
        .toList()
      ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
    final ids = extras.map((r) => r.id).whereType<int>().toList();

    Widget empty(String msg) => Scaffold(
          appBar: AppBar(
              title: const Text('工资对比'),
              bottom: employerName == null
                  ? null
                  : PreferredSize(
                      preferredSize: const Size.fromHeight(20),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('$employerName · 两笔奖金逐项对比',
                            style: TextStyle(
                                fontSize: 11.5, color: kTextSecondary)),
                      ),
                    )),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _modeSwitch(),
                  const SizedBox(height: 20),
                  Icon(Icons.card_giftcard_outlined,
                      size: 40, color: kTextFaint),
                  const SizedBox(height: 14),
                  Text(msg,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13.5, color: kTextSecondary, height: 1.6)),
                ],
              ),
            ),
          ),
        );

    if (extras.length < 2) {
      return empty(extras.isEmpty ? '还没有奖金 / 额外收入记录' : '只有一笔奖金，至少要两笔才能对比');
    }

    // 默认 B 取最新一笔，A 取次新；无效 id（如新记录还没存库）回退到默认
    final bId =
        _extraIdB != null && ids.contains(_extraIdB) ? _extraIdB! : ids.first;
    final aId = _extraIdA != null && ids.contains(_extraIdA) && _extraIdA != bId
        ? _extraIdA!
        : (ids.length > 1 ? ids[1] : ids.first);

    final a = extras.firstWhere((r) => r.id == aId);
    final b = extras.firstWhere((r) => r.id == bId);
    final comparison = StatsBuilder.compareRecords(a, b);
    final diff = b.netCents - a.netCents;
    final color = _settings.diffColor(diff);

    return Scaffold(
      appBar: AppBar(
        title: const Text('工资对比'),
        bottom: employerName == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(20),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('$employerName · 两笔奖金逐项对比',
                      style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
                ),
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          _modeSwitch(),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                  child: _extraField('基准期', a, extras, bId,
                      (v) => setState(() => _extraIdA = v))),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 0),
                child: IconButton(
                    tooltip: '交换两期',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: () => setState(() {
                          _extraIdA = bId;
                          _extraIdB = aId;
                        })),
              ),
              Expanded(
                  child: _extraField('对比期', b, extras, aId,
                      (v) => setState(() => _extraIdB = v))),
            ],
          ),
          const SizedBox(height: 14),
          ComparisonChangeCard(difference: diff),
          const SizedBox(height: 14),
          _cardShell(
            title: '金额变化',
            color: color,
            trailing: '实发差额',
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: InfoHint(
                  title: '奖金对比说明',
                  text: '奖金可能不定期发放、同月也可能有多笔，所以按记录逐项对比。'
                      '金额变化按主题设置的涨跌颜色显示。',
                ),
              ),
              _comparisonTable([
                ('应发', a.grossCents, b.grossCents),
                ('代扣', a.deductionCents, b.deductionCents),
                ('实发', a.netCents, b.netCents),
              ])
            ],
          ),
          const SizedBox(height: 14),
          _diffCard(
              title: '收入项变化',
              color: kIncomeFg,
              diffs: comparison.incomeDiffs,
              emptyHint: '两期收入项目完全相同'),
          const SizedBox(height: 14),
          _diffCard(
              title: '扣款项变化',
              color: kDeductionFg,
              diffs: comparison.deductionDiffs,
              emptyHint: '两期扣款项目完全相同'),
          const SizedBox(height: 14),
          if (comparison.coefDiffs.isNotEmpty ||
              comparison.derivedDiffs.isNotEmpty) ...[
            _metricCard(comparison),
            const SizedBox(height: 14)
          ],
          if (comparison.infoDiffs.isNotEmpty) ...[
            _infoCard(comparison.infoDiffs),
            const SizedBox(height: 14)
          ],
          _cardShell(
            title: '基本信息',
            color: kSeed,
            trailing: '两笔对比',
            children: [
              _extraInfoHeader(),
              _extraInfoRow('名目', a.displayTitle, b.displayTitle),
              _extraInfoRow('期间', '${a.periodYear}-${a.periodMonth}',
                  '${b.periodYear}-${b.periodMonth}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _extraField(String label, PayRecord current, List<PayRecord> extras,
      int otherId, ValueChanged<int> onPicked) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () async {
            final picked = await showModalBottomSheet<int>(
              context: context,
              showDragHandle: true,
              backgroundColor: kSurface,
              builder: (ctx) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in extras)
                      if (r.id != null && r.id != otherId)
                        ListTile(
                          title: Text(r.displayTitle,
                              style: const TextStyle(fontSize: 13)),
                          subtitle: Text(displayCents(r.netCents),
                              style:
                                  TextStyle(fontSize: 11.5, color: kTextHint)),
                          onTap: () => Navigator.pop(ctx, r.id),
                        ),
                  ],
                ),
              ),
            );
            if (picked != null) onPicked(picked);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kDivider),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    current.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: kTextPrimary),
                  ),
                ),
                Icon(Icons.expand_more, size: 18, color: kTextHint),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _extraInfoHeader() => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            const SizedBox(width: 48),
            Expanded(
                child: Text('基准期',
                    style: TextStyle(fontSize: 10.5, color: kTextHint))),
            const SizedBox(width: 8),
            Expanded(
                child: Text('对比期',
                    style: TextStyle(fontSize: 10.5, color: kTextHint))),
          ],
        ),
      );

  Widget _extraInfoRow(String label, String a, String b) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(label,
                style: TextStyle(fontSize: 12.5, color: kTextSecondary)),
          ),
          Expanded(
            child: Text(a,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: kTextBody)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(b,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: kTextBody)),
          ),
        ],
      ),
    );
  }
}
