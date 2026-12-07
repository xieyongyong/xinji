import 'package:flutter/material.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme.dart';

class SignedAmountBar extends StatelessWidget {
  final int value, maximum;
  final bool hasNegative;
  const SignedAmountBar(
      {super.key,
      required this.value,
      required this.maximum,
      this.hasNegative = false});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
        final origin = hasNegative ? c.maxWidth / 2 : 0.0;
        final width = (hasNegative ? c.maxWidth / 2 : c.maxWidth) *
            (value.abs() / (maximum < 1 ? 1 : maximum)).clamp(0.0, 1.0);
        return SizedBox(
            height: 8,
            child: Stack(children: [
              Positioned.fill(
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: kSurfaceAlt,
                          borderRadius: BorderRadius.circular(4)))),
              if (!kMaskAmounts && hasNegative)
                Positioned(
                    left: origin,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 1, color: kTextHint)),
              if (!kMaskAmounts)
                Positioned(
                    left: value < 0 ? origin - width : origin,
                    width: width,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: value < 0 ? kDeductionFg : kSeed,
                            borderRadius: BorderRadius.circular(4)))),
            ]));
      });
}

class CrossYearMonthCard extends StatelessWidget {
  final List<PayRecord> records;
  final String metric;
  final bool average;
  final ValueChanged<bool> onAverageChanged;
  const CrossYearMonthCard(
      {super.key,
      required this.records,
      required this.metric,
      required this.average,
      required this.onAverageChanged});
  int _value(PayRecord r) => metric == '应发'
      ? r.grossCents
      : metric == '扣款'
          ? r.deductionCents
          : r.netCents;

  @override
  Widget build(BuildContext context) {
    final groups = List.generate(12, (_) => <int, int>{});
    for (final r in records.where(
        (r) => r.isMonthly && r.periodMonth >= 1 && r.periodMonth <= 12)) {
      final group = groups[r.periodMonth - 1];
      group[r.periodYear] = (group[r.periodYear] ?? 0) + _value(r);
    }
    final values = [
      for (final group in groups)
        group.isEmpty
            ? 0
            : (group.values.fold<int>(0, (s, v) => s + v) /
                    (average ? group.length : 1))
                .round()
    ];
    final maximum = values.fold<int>(1, (s, v) => v.abs() > s ? v.abs() : s);
    return Container(
        key: const ValueKey('cross-year-card'),
        clipBehavior: Clip.antiAlias,
        decoration: cardDecoration(),
        // 全局 dividerTheme 会给展开态画上下横线，这里显式关掉；
        // shape/collapsedShape 同时清空，避免 M3 默认描边。
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            backgroundColor: Colors.transparent,
            collapsedBackgroundColor: Colors.transparent,
            tilePadding: const EdgeInsets.only(left: 14, right: 10),
            childrenPadding: const EdgeInsets.only(bottom: 6),
            // 标题与月度趋势卡同款：3px 主题色条 + 14/w600，
            // 不再用 16 号大字和 leading 图标，两张卡才像同一套组件。
            title: Row(children: [
              Container(
                  width: 3,
                  height: 14,
                  decoration: BoxDecoration(
                      color: kSeed, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('更多分析 · 跨年同月',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ]),
            subtitle: Padding(
                padding: const EdgeInsets.only(left: 11, top: 4),
                child: Text(
                    '$metric · ${average ? '有记录年份平均' : '各年份累计'}',
                    style:
                        TextStyle(color: kTextSecondary, fontSize: 11.5))),
            children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<bool>(
                            showSelectedIcon: false,
                            style: themedSegmentedButtonStyle(context),
                            segments: const [
                              ButtonSegment(value: true, label: Text('同月平均')),
                              ButtonSegment(value: false, label: Text('同月累计'))
                            ],
                            selected: {average},
                            onSelectionChanged: (v) =>
                                onAverageChanged(v.first)),
                        const SizedBox(height: 10),
                        Text('仅统计月度工资；缺失年份不按零计算，点击月份查看各年金额。',
                            style: TextStyle(
                                color: kTextSecondary,
                                fontSize: 11.5,
                                height: 1.5)),
                        const SizedBox(height: 10),
                        for (var m = 1; m <= 12; m++)
                          _month(context, m, groups[m - 1], values[m - 1],
                              maximum, values.any((v) => v < 0)),
                      ]))
            ],
          ),
        ));
  }

  Widget _month(BuildContext context, int month, Map<int, int> group, int value,
      int maximum, bool negative) {
    final empty = group.isEmpty;
    return Container(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        // 与月度明细卡同一套外壳：主题色浅底 + 淡描边；空月份保持中性灰。
        // 之前是裸 Border.all(kDivider)，和上面的月份卡完全两种观感。
        decoration: BoxDecoration(
            color: empty ? kSurface : kSeed.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: empty ? kBorder : kSeed.withValues(alpha: .35))),
        child: empty
            ? Material(
                color: Colors.transparent,
                child: ListTile(
                  title: Row(children: [
                    Text('$month 月',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    // 320 宽 + 1.4 倍字体下「未录入 · —」会把这一行挤溢出
                    // 1.6px，交给 Expanded 收缩省略，右对齐观感不变。
                    Expanded(
                      child: Text('未录入 · —',
                          maxLines: 1,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 12.5, color: kTextHint)),
                    ),
                  ]),
                ),
              )
            : Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  backgroundColor: Colors.transparent,
                  collapsedBackgroundColor: Colors.transparent,
                  tilePadding: const EdgeInsets.only(left: 14, right: 8),
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  title: Row(children: [
                    Text('$month 月',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    // FittedBox 保证大金额、放大字体、窄屏下仍单行显示。
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(displayCents(value),
                              maxLines: 1,
                              style: moneyStyle(size: 16, color: kSeed)),
                        ),
                      ),
                    ),
                  ]),
                  subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SignedAmountBar(
                                value: value,
                                maximum: maximum,
                                hasNegative: negative),
                            const SizedBox(height: 8),
                            Text(
                                '${group.length} 年 · $metric${average ? '平均' : '累计'}',
                                style: TextStyle(
                                    fontSize: 11.5, color: kTextSecondary)),
                          ])),
                  children: [_years(group)],
                )),
      );
  }

  Widget _years(Map<int, int> group) {
    final years = group.keys.toList()..sort((a, b) => b.compareTo(a));
    final maximum =
        group.values.fold<int>(1, (s, v) => v.abs() > s ? v.abs() : s);
    return Column(children: [
      for (final year in years)
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(children: [
              Row(children: [
                Text('$year 年',
                    style: TextStyle(fontSize: 11.5, color: kTextHint)),
                const SizedBox(width: 12),
                Expanded(
                    child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(displayCents(group[year]!),
                            style: moneyStyle(
                                size: 13, color: kTextPrimary))))
              ]),
              const SizedBox(height: 7),
              SignedAmountBar(
                  value: group[year]!,
                  maximum: maximum,
                  hasNegative: group.values.any((v) => v < 0)),
            ]))
    ]);
  }
}

class SalaryAnnualCard extends StatelessWidget {
  final int year, gross, deduction, net, months;
  const SalaryAnnualCard(
      {super.key,
      required this.year,
      required this.gross,
      required this.deduction,
      required this.net,
      required this.months});
  @override
  Widget build(BuildContext context) => Container(
      key: const ValueKey('salary-annual-card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kSeed.withValues(alpha: .25))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.account_balance_wallet_outlined, color: kSeed),
          const SizedBox(width: 10),
          const Expanded(
              child: Text('工资全年合计',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          Text('$year', style: TextStyle(color: kTextSecondary))
        ]),
        const SizedBox(height: 20),
        Text('全年实发', style: TextStyle(color: kTextSecondary, fontSize: 12)),
        const SizedBox(height: 6),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(displayCents(net),
                style: moneyStyle(size: 30, color: kSeed))),
        const SizedBox(height: 16),
        _totals(),
        const SizedBox(height: 16),
        Wrap(spacing: 16, runSpacing: 6, children: [
          Text('已录入 $months 个月',
              style: TextStyle(color: kTextSecondary, fontSize: 12)),
          Text('月均 ${months == 0 ? '—' : displayCents((net / months).round())}',
              style: TextStyle(color: kTextSecondary, fontSize: 12))
        ]),
        const SizedBox(height: 8),
        Text('仅统计月度工资，奖金 / 额外收入单列',
            style: TextStyle(color: kTextHint, fontSize: 11)),
      ]));

  Widget _totals() => LayoutBuilder(builder: (_, c) {
        final width = c.maxWidth < 420 ? c.maxWidth : (c.maxWidth - 12) / 2;
        Widget tile(String label, int value, Color color, IconData icon) =>
            Container(
                width: width,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(12)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(icon, color: color, size: 16),
                        const SizedBox(width: 6),
                        Text(label,
                            style:
                                TextStyle(color: kTextSecondary, fontSize: 12))
                      ]),
                      const SizedBox(height: 7),
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(displayCents(value),
                              style: moneyStyle(size: 19, color: color)))
                    ]));
        return Wrap(spacing: 12, runSpacing: 10, children: [
          tile('全年应发', gross, kIncomeFg, Icons.add_circle_outline),
          tile('全年扣款', deduction, kDeductionFg, Icons.remove_circle_outline)
        ]);
      });
}
