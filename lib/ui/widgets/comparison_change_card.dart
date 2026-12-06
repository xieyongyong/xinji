import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_settings.dart';
import '../../core/money.dart';
import '../theme.dart';

/// Shared by salary and bonus comparisons, including zero and custom colors.
class ComparisonChangeCard extends StatelessWidget {
  final int difference;
  const ComparisonChangeCard({super.key, required this.difference});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = difference == 0
        ? theme.colorScheme.onSurfaceVariant
        : context.watch<AppSettings>().diffColor(difference);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('comparison-change-card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: dark ? .18 : .10),
            theme.colorScheme.surface),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: .35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(
              difference == 0
                  ? Icons.drag_handle
                  : difference > 0
                      ? Icons.trending_up
                      : Icons.trending_down,
              color: color),
          const SizedBox(width: 8),
          Expanded(
              child: Text(
                  difference == 0
                      ? '两期实发持平'
                      : '对比期实发${difference > 0 ? '增加' : '减少'}',
                  style: TextStyle(fontSize: 14, color: color))),
        ]),
        const SizedBox(height: 10),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(displayCents(difference, withSign: difference != 0),
                style: moneyStyle(size: 30, color: color))),
        const SizedBox(height: 8),
        Text('变化金额 = 对比期 − 基准期',
            style: TextStyle(
                fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}
