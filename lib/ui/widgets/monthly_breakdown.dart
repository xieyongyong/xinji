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
      Text('$year 年 · 月度工资',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      SegmentedButton<String>(
          showSelectedIcon: false,
          style: themedSegmentedButtonStyle(context),
          segments: [
            for (final s in ['实发', '应发', '扣款'])
              ButtonSegment(value: s, label: Text(s))
          ],
          selected: {_metric},
          onSelectionChanged: (s) => setState(() => _metric = s.first)),
      if (count >= 3) ...[
        const SizedBox(height: 14),
        Text('月度趋势 · 点击或拖动查看金额', style: TextStyle(color: kTextSecondary)),
        LayoutBuilder(
            builder: (_, c) => GestureDetector(
                onTapDown: (d) => setState(() => _selected =
                    (d.localPosition.dx / c.maxWidth * 12).floor().clamp(0, 11) +
                        1),
                onHorizontalDragUpdate: (d) => setState(() => _selected =
                    (d.localPosition.dx / c.maxWidth * 12).floor().clamp(0, 11) +
                        1),
                child: SizedBox(
                    height: 110,
                    width: double.infinity,
                    child:
                        CustomPaint(painter: _Trend(values, months.map((m) => m.isNotEmpty).toList(), kSeed, _selected, kMaskAmounts))))),
        if (_selected != null)
          Padding(
              padding: const EdgeInsets.all(10),
              child: Text(months[_selected! - 1].isEmpty
                  ? '$_selected 月未录入'
                  : '$_selected 月 · 应发 ${displayCents(_sum(months[_selected! - 1], (r) => r.grossCents))}\n扣款 ${displayCents(_sum(months[_selected! - 1], (r) => r.deductionCents))} · 实发 ${displayCents(_sum(months[_selected! - 1], (r) => r.netCents))}\n${_selected! > 1 && months[_selected! - 2].isNotEmpty ? '较上月 ${displayCents(values[_selected! - 1] - values[_selected! - 2], withSign: true)}' : '上月未录入，暂无环比'}')),
      ] else
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('有记录月份不足 3 个，先查看下方金额与横条。',
                style: TextStyle(color: kTextSecondary))),
      for (var m = 1; m <= 12; m++)
        Card(
            color: _selected == m ? kSurfaceAlt : kSurface,
            child: months[m - 1].isEmpty
                ? ListTile(title: Text('$m 月'), trailing: const Text('未录入 · —'))
                : ExpansionTile(
                    key: ValueKey('$year-$m-$_metric'),
                    title: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        children: [
                          Text('$m 月',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          Text('$_metric ${displayCents(values[m - 1])}',
                              style: moneyStyle(size: 17))
                        ]),
                    subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SignedAmountBar(
                                  value: values[m - 1],
                                  maximum: largest,
                                  hasNegative: values.any((v) => v < 0)),
                              const SizedBox(height: 8),
                              Text(
                                  '应发 ${displayCents(_sum(months[m - 1], (r) => r.grossCents))}\n扣款 ${displayCents(_sum(months[m - 1], (r) => r.deductionCents))} · 实发 ${displayCents(_sum(months[m - 1], (r) => r.netCents))}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      height: 1.5,
                                      color: kTextSecondary))
                            ])),
                    children: [
                      for (final r in months[m - 1])
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(children: [
                              ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(r.displayTitle),
                                  subtitle: const Text('查看记录详情'),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              DetailPage(recordId: r.id!)))),
                              for (final i
                                  in r.items.where((i) => i.countsInTotal))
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
                                            color: i.isIncome
                                                ? kIncomeFg
                                                : kDeductionFg)))
                            ]))
                    ],
                  )),
      const SizedBox(height: 14),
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
