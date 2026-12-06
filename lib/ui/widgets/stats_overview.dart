import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../stats/range_stats.dart';
import '../theme.dart';
import 'info_hint.dart';

class StatsOverview extends StatelessWidget {
  final RangeSummary summary;
  const StatsOverview({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 380;
      final padding = compact ? 14.0 : 20.0;
      final smallGap = compact ? 10.0 : 20.0;
      return Container(
        key: const ValueKey('stats-overview-card'),
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: kSeed,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('累计实发',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white))),
            const InfoHint(
              title: '统计口径',
              size: 17,
              tapTargetSize: 44,
              color: Colors.white,
              text: '累计实发包含工资和奖金 / 额外收入。\n\n'
                  '月均工资只计算有月度工资记录的月份，不包含奖金，未录入月份不按零计算。\n\n'
                  '应发、代扣与实发率使用相同范围的记录。雇主维度汇总全部雇主，其他维度只看当前雇主。',
            ),
          ]),
          FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(displayCents(s.totalNet),
                  key: const ValueKey('stats-total-net'),
                  style: moneyStyle(
                      size: compact ? 30 : 36, color: Colors.white))),
          SizedBox(height: compact ? 5 : 8),
          Text(
              s.isEmpty
                  ? '当前范围暂无记录'
                  : '${s.periodLabel} · ${s.recordCount} 笔记录',
              style: TextStyle(
                  fontSize: 12, color: Colors.white.withValues(alpha: .78))),
          SizedBox(height: smallGap),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 600 ? 4 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            Widget metric(String label, String value) => SizedBox(
                  width: width,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: compact ? 10 : 12,
                        vertical: compact ? 8 : 12),
                    decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label,
                              style: TextStyle(
                                  fontSize: compact ? 11 : 11.5,
                                  color: Colors.white.withValues(alpha: .8))),
                          SizedBox(height: compact ? 4 : 6),
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(value,
                                  style: moneyStyle(
                                      size: compact ? 15 : 17,
                                      color: Colors.white))),
                        ]),
                  ),
                );
            return Wrap(spacing: 10, runSpacing: compact ? 8 : 10, children: [
              metric('工资实发', displayCents(s.monthlyNet)),
              metric('奖金 / 额外', displayCents(s.extraNet)),
              metric('月均工资', s.monthCount == 0 ? '—' : displayCents(s.avgNet)),
              metric('工资记录月份', '${s.monthCount} 个月'),
            ]);
          }),
          SizedBox(height: compact ? 10 : 16),
          Divider(height: 1, color: Colors.white.withValues(alpha: .25)),
          SizedBox(height: compact ? 8 : 12),
          Wrap(spacing: compact ? 10 : 16, runSpacing: 8, children: [
            Text('应发 ${displayCents(s.totalGross)}',
                style: TextStyle(
                    fontSize: 12, color: Colors.white.withValues(alpha: .82))),
            Text('代扣 ${displayCents(s.totalDeduction)}',
                style: TextStyle(
                    fontSize: 12, color: Colors.white.withValues(alpha: .82))),
            Text(
                '实发率 ${s.netRate == null || kMaskAmounts ? '—' : '${(s.netRate! * 100).toStringAsFixed(1)}%'}',
                style: TextStyle(
                    fontSize: 12, color: Colors.white.withValues(alpha: .82))),
          ]),
        ]),
      );
    });
  }
}
