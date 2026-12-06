import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/money.dart';
import '../data/employer.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../stats/range_stats.dart';
import 'compare_page.dart';
import 'history_page.dart';
import 'widgets/monthly_breakdown.dart';
import 'theme.dart';
import 'year_picker.dart';
import 'widgets/stats_overview.dart';
import 'widgets/stats_item_card.dart';

/// 统计维度。用户嘴上说的"按维度看"，落到代码就是这四种切换：
/// 年度（每年拿了多少）/ 月度（哪个月通常高）/ 项目（钱从哪来、扣在哪）/ 雇主（跳槽前后的对比）
enum StatsDimension { year, month, item, employer }

extension on StatsDimension {
  String get label => switch (this) {
        StatsDimension.year => '年度',
        StatsDimension.month => '月度',
        StatsDimension.item => '项目',
        StatsDimension.employer => '雇主',
      };
}

/// 统计页：范围可切「全部 / 某一年」，维度可切「年度 / 月度 / 项目 / 雇主」。
///
/// 为什么要有「全部」这一档：原来只能一年年看，想知道"毕业到现在一共拿了多少"
/// 得自己把数字加起来。总计是工资记录类应用最常被问的一句话。
class StatsPage extends StatefulWidget {
  /// 进来时先看哪一年；为空表示「全部年份」
  final int? initialYear;

  const StatsPage({super.key, this.initialYear});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int? _year;
  StatsDimension _dim = StatsDimension.year;

  @override
  void initState() {
    super.initState();
    _year = widget.initialYear;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final allEmployers = _dim == StatsDimension.employer;
    final original = allEmployers ? state.records : state.scopedRecords;
    final base = original;
    final years = base.map((r) => r.periodYear).toSet().toList()
      ..sort((a, b) => b.compareTo(a));

    if (_year != null && !years.contains(_year)) {
      final staleYear = _year;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _year == staleYear) setState(() => _year = null);
      });
    }

    final inScope = _year == null
        ? base
        : base.where((r) => r.periodYear == _year).toList();
    final sum = RangeSummary(inScope);
    final netByYear = _yearNetByYear(base);
    final employerLabel =
        allEmployers ? '全部雇主' : (state.currentEmployer?.name ?? '当前雇主');

    return Scaffold(
      appBar: AppBar(
        title: const Text('统计'),
        actions: [
          if (!allEmployers && base.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.compare_arrows),
              tooltip: '月份对比',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ComparePage(year: _year)),
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(children: [
                  _scopeBar(years, netByYear, employerLabel),
                  const SizedBox(height: 8),
                  _dimensionSwitch(),
                ])),
            Expanded(
                child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    children: [
                  StatsOverview(summary: sum),
                  const SizedBox(height: 16),
                  ..._content(state, sum),
                ])),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 范围选择

  Widget _scopeBar(
      List<int> years, Map<int, int> netByYear, String employerLabel) {
    final label = _year == null ? '全部年份' : '$_year 年';
    final tappable = years.isNotEmpty || _year != null;
    final state = context.read<AppState>();
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Material(
            key: const ValueKey('stats-employer-selector'),
            color: kSurface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _dim == StatsDimension.employer || state.employers.isEmpty
                  ? null
                  : () => _pickEmployer(state),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: kDivider),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(Icons.business_outlined,
                      size: 18, color: kTextSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      employerLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: kTextPrimary),
                    ),
                  ),
                  if (_dim != StatsDimension.employer &&
                      state.employers.isNotEmpty)
                    Icon(Icons.expand_more, color: kTextHint),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 4,
          child: Material(
            key: const ValueKey('stats-year-selector'),
            color: tappable ? kSurface : kSurfaceAlt,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: tappable ? () => _pickScope(years, netByYear) : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: kDivider),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(Icons.event_outlined, size: 18, color: kTextSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: kTextPrimary)),
                  ),
                  if (tappable) Icon(Icons.expand_more, color: kTextHint),
                ]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickEmployer(AppState state) async {
    final selectedId = state.currentEmployerId;
    final picked = await showDialog<int>(
      context: context,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * .62;
        return AlertDialog(
          title: const Text('选择雇主'),
          contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          content: SizedBox(
            width: 360,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: state.employers.length,
                separatorBuilder: (_, __) => Divider(color: kDivider),
                itemBuilder: (context, index) {
                  final employer = state.employers[index];
                  final selected = employer.id == selectedId;
                  return Material(
                    color: selected ? kSeed : kSurface,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: employer.id == null
                          ? null
                          : () => Navigator.pop(sheetContext, employer.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        child: Row(children: [
                          Icon(Icons.business_outlined,
                              size: 18,
                              color: selected ? Colors.white : kTextSecondary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(employer.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected ? Colors.white : kTextPrimary,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                )),
                          ),
                          if (selected)
                            const Icon(Icons.check,
                                size: 18, color: Colors.white),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
    if (picked != null && picked != selectedId) {
      await state.switchEmployer(picked);
      if (!mounted) return;
      final availableYears =
          state.scopedRecords.map((record) => record.periodYear).toSet();
      setState(() {
        // Keep the current view and year when the new employer has matching
        // records. If it does not, show all years instead of silently jumping
        // to a different year or dimension.
        if (_year != null && !availableYears.contains(_year)) _year = null;
      });
    }
  }

  Future<void> _pickScope(List<int> years, Map<int, int> netByYear) async {
    final pick = await showYearPicker(
      context,
      years: years,
      initial: _year,
      allowAll: true,
      netByYear: netByYear,
      title: '统计范围',
      showTitle: false,
    );
    // pick 为 null 是取消；pick.year 为 null 是选了「全部年份」，要区分开
    if (pick != null && mounted) setState(() => _year = pick.year);
  }

  /// 每年实发合计（分），给年份弹窗做副标题
  Map<int, int> _yearNetByYear(List<PayRecord> records) {
    final out = <int, int>{};
    for (final r in records) {
      out[r.periodYear] = (out[r.periodYear] ?? 0) + r.netCents;
    }
    return out;
  }

  // ------------------------------------------------------------ 维度切换

  Widget _dimensionSwitch() {
    return SegmentedButton<StatsDimension>(
      showSelectedIcon: false,
      style: themedSegmentedButtonStyle(context),
      segments: [
        for (final dimension in StatsDimension.values)
          ButtonSegment(value: dimension, label: Text(dimension.label)),
      ],
      selected: {_dim},
      onSelectionChanged: (selection) {
        final dimension = selection.first;
        setState(() {
          _dim = dimension;
          final scopedYears = context
              .read<AppState>()
              .scopedRecords
              .map((record) => record.periodYear)
              .toSet();
          // 雇主维度汇总所有公司。切回其他维度时，如果当前年份只属于
          // 另一家公司，就回到全部年份，避免出现空白统计页。
          if (dimension != StatsDimension.employer &&
              _year != null &&
              !scopedYears.contains(_year)) {
            _year = null;
          }
        });
      },
    );
  }

  List<Widget> _content(AppState state, RangeSummary sum) {
    if (sum.isEmpty && _dim != StatsDimension.employer) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 60),
          child: Column(
            children: [
              Icon(Icons.insights_outlined, size: 40, color: kTextFaint),
              SizedBox(height: 12),
              Text('这个范围还没有数据',
                  style: TextStyle(fontSize: 13.5, color: kTextSecondary)),
            ],
          ),
        ),
      ];
    }

    switch (_dim) {
      case StatsDimension.year:
        return [
          _yearCard(sum),
          if (_year != null) ...[const SizedBox(height: 16), _monthCard(sum)],
          if (sum.extraByLabel.isNotEmpty) ...[
            const SizedBox(height: 14),
            _extraCard(sum),
          ]
        ];
      case StatsDimension.month:
        return [_monthCard(sum)];
      case StatsDimension.item:
        return [
          _pairedCards(_itemCard(sum, kCategoryIncome),
              _itemCard(sum, kCategoryDeduction)),
          if (sum.extraByLabel.isNotEmpty) ...[
            const SizedBox(height: 14),
            _extraCard(sum),
          ],
        ];
      case StatsDimension.employer:
        return [_employerCard(state, sum)];
    }
  }

  // ------------------------------------------------------------ 年度

  Widget _yearCard(RangeSummary s) {
    final years = s.byYear;
    final maxNet = years.fold<int>(1, (m, y) => y.net > m ? y.net : m);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              const Text('按年份',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          for (final y in years) ...[
            InkWell(
              onTap: () => setState(() {
                _year = y.year;
                _dim = StatsDimension.month;
              }),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text('${y.year}',
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w500)),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value:
                                  (y.net / maxNet).clamp(0.0, 1.0).toDouble(),
                              minHeight: 8,
                              backgroundColor: kBorder,
                              valueColor: AlwaysStoppedAnimation<Color>(kSeed),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                displayCents(y.net),
                                textAlign: TextAlign.right,
                                style: _amount(),
                              )),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 52, top: 3),
                      child: Text(
                        '${y.months} 个月 · 月均 ${displayCents(y.avgNet)}'
                        '${y.extraNet > 0 ? ' · 含奖金 ${displayCents(y.extraNet)}' : ''}',
                        style: TextStyle(fontSize: 10.5, color: kTextHint),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 2),
          Text('点某一年可切到它的月度明细',
              style: TextStyle(fontSize: 10.5, color: kTextHint)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 月度

  Widget _monthCard(RangeSummary s) => MonthlyBreakdown(
      records: context.read<AppState>().scopedRecords, year: _year);

  // ------------------------------------------------------------ 项目

  Widget _itemCard(RangeSummary s, String category) => StatsItemCard(
        key: ValueKey(category),
        onSelect: (name) => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ProjectHistoryPage(
                    project: name,
                    category: category,
                    valueType: kValueAmount))),
        title: category == kCategoryIncome ? '收入项目' : '扣款项目',
        entries:
            category == kCategoryIncome ? s.incomeByItem : s.deductionByItem,
        color: category == kCategoryIncome ? kIncomeFg : kDeductionFg,
      );

  Widget _pairedCards(Widget left, Widget right) =>
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 680) {
          return Column(children: [left, const SizedBox(height: 16), right]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: left),
          const SizedBox(width: 16),
          Expanded(child: right),
        ]);
      });

  // ------------------------------------------------------------ 雇主

  Widget _employerCard(AppState state, RangeSummary sum) {
    final rows = sum.netByEmployer;
    if (rows.isEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        decoration: cardDecoration(),
        child: Text('这个范围还没有记录',
            style: TextStyle(fontSize: 13, color: kTextSecondary)),
      );
    }
    final total = rows.fold<int>(0, (s, e) => s + e.value);
    final maxNet = rows.fold<int>(1, (m, e) => e.value > m ? e.value : m);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              const Text('按雇主',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(displayCents(total),
                  style: moneyStyle(size: 13, color: kTextBody)),
            ],
          ),
          const SizedBox(height: 10),
          for (final row in rows)
            InkWell(
              onTap: row.key <= 0
                  ? null
                  : () async {
                      await state.switchEmployer(row.key);
                      if (!mounted) return;
                      final years = state.scopedRecords
                          .map((record) => record.periodYear)
                          .toSet();
                      setState(() {
                        _dim = StatsDimension.year;
                        if (_year != null && !years.contains(_year)) {
                          _year = null;
                        }
                      });
                    },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _colorBar(row.key == state.currentEmployerId
                            ? kSeed
                            : kBorder),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _employerName(state, row.key) +
                                (row.key == state.currentEmployerId
                                    ? '（当前）'
                                    : ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: kTextBody),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                            child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child:
                              Text(displayCents(row.value), style: _amount()),
                        )),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 11),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value:
                              (row.value / maxNet).clamp(0.0, 1.0).toDouble(),
                          minHeight: 6,
                          backgroundColor: kBorder,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            row.key == state.currentEmployerId
                                ? kSeed
                                : kTextFaint,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 2),
          Text('点某一家可切换过去查看它的明细',
              style: TextStyle(fontSize: 10.5, color: kTextHint)),
        ],
      ),
    );
  }

  String _employerName(AppState state, int id) {
    if (id <= 0) return '未归属雇主';
    final Employer? e = state.employerById(id);
    return e?.name ?? '已删除的雇主';
  }

  // ------------------------------------------------------------ 奖金

  Widget _extraCard(RangeSummary s) {
    final groups = s.extraByYear;
    final total = groups.fold<int>(0, (sum, g) => sum + g.total);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              const Text('奖金 / 额外收入',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(displayCents(total), style: _amount(color: kIncomeFg)),
            ],
          ),
          const SizedBox(height: 8),
          // 年份为主轴：2026 → 2025 → 2024，每年一个小节。
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 年份行：年份 + 该年奖金合计，宽度/对齐与项目卡一致。
                  Row(
                    children: [
                      Text('${g.year} 年',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: kTextPrimary)),
                      const Spacer(),
                      Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              displayCents(g.total),
                              textAlign: TextAlign.right,
                              style: _amount(color: kIncomeFg),
                            )),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  // 名目副行：该年拿到的各奖金名目，缩进对齐、小字弱化。
                  for (final l in g.labels)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, left: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(fontSize: 11.5, color: kTextHint),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  displayCents(l.net),
                                  textAlign: TextAlign.right,
                                  style: moneyStyle(
                                    size: 11.5,
                                    weight: FontWeight.w400,
                                    color: kTextSecondary,
                                  ),
                                )),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 统一样式

  /// 金额样式：等宽数字（逐位对齐，这是"金额列对不齐"的根因），
  /// 全页金额统一走这里，字号只有 13（常规）/ 15（强调）两档。
  TextStyle _amount({Color? color, bool strong = false}) => moneyStyle(
        size: strong ? 15 : 13,
        weight: strong ? FontWeight.w600 : FontWeight.w500,
        color: color,
      );

  /// 统一的小色条（项目 / 雇主卡左侧）。
  Widget _colorBar(Color color) => Container(
        width: 3,
        height: 14,
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(1.5)),
      );
}

/// 月度折线图（自绘，不引入图表库）。
///
/// 只画 12 个点，不做缩放/滑动：工资条一年就 12 个月，
/// 一屏看得完，比任何可交互图表都直观。
