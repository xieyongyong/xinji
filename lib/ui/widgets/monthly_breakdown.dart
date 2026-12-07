import 'package:flutter/material.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../detail_page.dart';
import '../theme.dart';
import 'salary_summary_cards.dart';

class MonthlyBreakdown extends StatefulWidget {
  final List<PayRecord> records;
  final int? year;
  const MonthlyBreakdown({super.key, required this.records, this.year});
  @override
  State<MonthlyBreakdown> createState() => _MonthlyBreakdownState();
}

class _MonthlyBreakdownState extends State<MonthlyBreakdown> {
  String _metric = '实发';
  int? _selected;
  bool _average = true;
  int _value(PayRecord r) => _metric == '应发'
      ? r.grossCents
      : _metric == '扣款'
          ? r.deductionCents
          : r.netCents;
  int _sum(List<PayRecord> rs, int Function(PayRecord) f) =>
      rs.fold(0, (s, r) => s + f(r));

  @override
  Widget build(BuildContext context) {
    final years = widget.records.map((r) => r.periodYear).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    final year =
        widget.year ?? (years.isEmpty ? DateTime.now().year : years.first);
    final rs = widget.records
        .where((r) => r.isMonthly && r.periodYear == year)
        .toList();
    final months = [
      for (var m = 1; m <= 12; m++) rs.where((r) => r.periodMonth == m).toList()
    ];
    final values = [for (final list in months) _sum(list, _value)];
    final largest = values.fold<int>(1, (s, v) => v.abs() > s ? v.abs() : s);
    final count = months.where((m) => m.isNotEmpty).length;
    final extras = widget.records
        .where((r) => !r.isMonthly && r.periodYear == year)
        .toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 趋势、指标切换和选中信息收进同一张卡，与年度/项目维度的卡片同壳。
      Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: cardDecoration(),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                _colorBar(kSeed),
                const SizedBox(width: 8),
                // 标题必须可收缩：1.4 倍字体 + 320 宽时定宽 Text 会把 Row 撑爆。
                Expanded(
                  child: Text('$year 年 · 月度工资',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ]),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: themedSegmentedButtonStyle(context),
                  segments: [
                    for (final s in ['实发', '应发', '扣款'])
                      ButtonSegment(value: s, label: Text(s))
                  ],
                  selected: {_metric},
                  onSelectionChanged: (s) => setState(() {
                        _metric = s.first;
                      })),
              if (count >= 3) ...[
                const SizedBox(height: 12),
                Text('月度趋势 · 点按查看，再点一次取消',
                    style: TextStyle(fontSize: 11.5, color: kTextHint)),
                const SizedBox(height: 2),
                LayoutBuilder(
                    builder: (_, c) => GestureDetector(
                        onTapDown: (d) => _toggleMonth(
                            _monthAt(d.localPosition.dx, c.maxWidth),
                            toggle: true),
                        onHorizontalDragUpdate: (d) => _toggleMonth(
                            _monthAt(d.localPosition.dx, c.maxWidth),
                            toggle: false),
                        child: SizedBox(
                            height: 110,
                            width: double.infinity,
                            child: CustomPaint(
                                painter: _Trend(
                                    values,
                                    months.map((m) => m.isNotEmpty).toList(),
                                    kSeed,
                                    _selected,
                                    kMaskAmounts))))),
                if (_selected != null) _selectedInfo(months, values),
              ] else ...[
                const SizedBox(height: 10),
                Text('有记录月份不足 3 个，先查看下方金额与横条。',
                    style: TextStyle(fontSize: 11.5, color: kTextHint)),
              ],
            ]),
      ),
      const SizedBox(height: 14),
      for (var m = 1; m <= 12; m++)
        _monthCard(
            year: year,
            month: m,
            records: months[m - 1],
            value: values[m - 1],
            largest: largest,
            hasNegative: values.any((v) => v < 0)),
      if (extras.isNotEmpty) const SizedBox(height: 6),
      for (final r in extras)
        ListTile(
            title: Text(r.displayTitle),
            subtitle: Text('${r.periodMonth} 月 · 奖金 / 额外收入'),
            trailing: Text(displayCents(r.netCents)),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => DetailPage(recordId: r.id!)))),
      if (years.length > 1)
        CrossYearMonthCard(
            records: widget.records,
            metric: _metric,
            average: _average,
            onAverageChanged: (v) => setState(() => _average = v)),
    ]);
  }

  int _monthAt(double dx, double width) =>
      (dx / width * 12).floor().clamp(0, 11) + 1;

  /// [toggle] 为 true 时，再点同一月份会取消选中。
  void _toggleMonth(int month, {required bool toggle}) {
    setState(() {
      if (toggle && _selected == month) {
        _selected = null;
      } else {
        _selected = month;
      }
    });
  }

  /// 趋势下方的选中信息：主题色浅底小卡，金额用等宽数字，环比走涨跌色。
  Widget _selectedInfo(List<List<PayRecord>> months, List<int> values) {
    final index = _selected!;
    final list = months[index - 1];
    final empty = list.isEmpty;
    final hasPrev = index > 1 && months[index - 2].isNotEmpty;
    final diff = hasPrev ? values[index - 1] - values[index - 2] : null;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kSeed.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kSeed.withValues(alpha: .22)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('$index 月',
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: kSeed)),
          const Spacer(),
          Text('再点一次取消',
              style: TextStyle(fontSize: 10, color: kTextHint)),
        ]),
        const SizedBox(height: 6),
        if (empty)
          Text('本月未录入',
              style: TextStyle(fontSize: 12, color: kTextHint))
        else ...[
          Text(
            '应发 ${displayCents(_sum(list, (r) => r.grossCents))}'
            ' · 扣款 ${displayCents(_sum(list, (r) => r.deductionCents))}',
            style: TextStyle(fontSize: 11.5, color: kTextBody),
          ),
          const SizedBox(height: 4),
          // 用 Wrap 而不是定宽 Row：1.4 倍字体或窄屏时金额+环比会换行，
          // 不会触发 RenderFlex overflow。
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 2,
            children: [
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: '实发 ',
                    style:
                        TextStyle(fontSize: 11.5, color: kTextBody)),
                TextSpan(
                    text: displayCents(_sum(list, (r) => r.netCents)),
                    style: moneyStyle(size: 15, color: kSeed)),
              ])),
              if (diff != null)
                Text('较上月 ${displayCents(diff, withSign: true)}',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: diff == 0
                            ? kTextHint
                            : (diff > 0 ? kIncomeFg : kDeductionFg))),
            ],
          ),
        ],
      ]),
    );
  }

  // ------------------------------------------------------------ 月份卡

  /// 每个月一张卡。选中时用主题色浅底 + 描边，比原来的灰底明显。
  Widget _monthCard({
    required int year,
    required int month,
    required List<PayRecord> records,
    required int value,
    required int largest,
    required bool hasNegative,
  }) {
    final selected = _selected == month;
    final empty = records.isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: selected ? kSeed.withValues(alpha: .08) : kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: selected ? kSeed : kBorder, width: selected ? 1.3 : 1),
      ),
      child: empty
          ? Material(
              color: Colors.transparent,
              child: ListTile(
                title: Row(children: [
                  Text('$month 月',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  // 与跨年卡同款加固：窄屏 + 放大字体时这一行会溢宽。
                  Expanded(
                    child: Text('未录入 · —',
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: kTextHint)),
                  ),
                ]),
              ),
            )
          : _monthTile(
              year: year,
              month: month,
              records: records,
              value: value,
              largest: largest,
              hasNegative: hasNegative,
              selected: selected,
            ),
    );
  }

  Widget _monthTile({
    required int year,
    required int month,
    required List<PayRecord> records,
    required int value,
    required int largest,
    required bool hasNegative,
    required bool selected,
  }) {
    // 全局 dividerTheme 会给展开态画上下横线，这里显式关掉；
    // shape/collapsedShape 同时设为无边框，避免 M3 默认描边。
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: ValueKey('$year-$month-$_metric'),
        shape: const Border(),
        collapsedShape: const Border(),
        backgroundColor: Colors.transparent,
        collapsedBackgroundColor: Colors.transparent,
        tilePadding: const EdgeInsets.only(left: 14, right: 8),
        childrenPadding: const EdgeInsets.only(bottom: 4),
        title: Row(children: [
          Text('$month 月',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: selected ? kSeed : kTextPrimary)),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              // FittedBox 保证大金额、放大字体、窄屏下都单行显示，
              // 不把标题行撑成两行。
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text('$_metric ${displayCents(value)}',
                    maxLines: 1,
                    style: moneyStyle(
                        size: 16, color: selected ? kSeed : kTextPrimary)),
              ),
            ),
          ),
          const SizedBox(width: 4),
          _detailButton(records.first),
        ]),
        subtitle: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SignedAmountBar(
                      value: value, maximum: largest, hasNegative: hasNegative),
                  const SizedBox(height: 8),
                  Text(
                      '应发 ${displayCents(_sum(records, (r) => r.grossCents))}\n'
                      '扣款 ${displayCents(_sum(records, (r) => r.deductionCents))}'
                      ' · 实发 ${displayCents(_sum(records, (r) => r.netCents))}',
                      style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: kTextSecondary))
                ])),
        children: [
          for (final r in records)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 同月多笔时靠这条标题区分；详情入口已经在折叠态的右侧按钮。
                      Text(r.displayTitle,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: kTextSecondary)),
                      for (final i in r.items.where((i) => i.countsInTotal))
                        ListTile(
                            dense: true,
                            title: Text(i.name),
                            trailing: Text(
                                displayCents(
                                    i.isDeduction
                                        ? -i.amountCents
                                        : i.amountCents,
                                    withSign: i.amountCents != 0),
                                style: TextStyle(
                                    color:
                                        i.isIncome ? kIncomeFg : kDeductionFg)))
                    ]))
        ],
      ),
    );
  }

  /// 「详情」胶囊：折叠状态直接进记录详情。
  ///
  /// 原来只有一个 chevron 图标，谁也不知道点它是干什么的；带上文字后
  /// 入口自解释，也不必先展开卡片才能看到。
  Widget _detailButton(PayRecord record) => Material(
        color: kSeed.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => DetailPage(recordId: record.id!))),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.article_outlined, size: 13, color: kSeed),
                const SizedBox(width: 3),
                Text('详情',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: kSeed)),
              ],
            ),
          ),
        ),
      );

  Widget _colorBar(Color color) => Container(
        width: 3,
        height: 14,
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(2)),
      );
}

class _Trend extends CustomPainter {
  final List<int> values;
  final List<bool> has;
  final Color color;
  final int? selected;
  final bool masked;
  _Trend(this.values, this.has, this.color, this.selected, this.masked);
  @override
  void paint(Canvas canvas, Size size) {
    if (masked) return;
    final max = values.fold<int>(1, (s, v) => v.abs() > s ? v.abs() : s);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    Offset point(int i) => Offset((i + .5) * size.width / 12,
        size.height / 2 - values[i] / max * (size.height / 2 - 8));
    canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        Paint()..color = color.withValues(alpha: .15));
    for (var i = 0; i < 12; i++) {
      if (!has[i]) continue;
      if (i > 0 && has[i - 1]) canvas.drawLine(point(i - 1), point(i), paint);
      canvas.drawCircle(point(i), selected == i + 1 ? 5 : 3, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Trend old) => true;
}
