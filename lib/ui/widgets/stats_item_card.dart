import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../theme.dart';

class StatsItemCard extends StatefulWidget {
  final String title;
  final ValueChanged<String>? onSelect;
  final List<MapEntry<String, int>> entries;
  final Color color;
  const StatsItemCard(
      {super.key,
      required this.title,
      this.onSelect,
      required this.entries,
      required this.color});

  @override
  State<StatsItemCard> createState() => _StatsItemCardState();
}

class _StatsItemCardState extends State<StatsItemCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final list = widget.entries;
    final total = list.fold<int>(0, (sum, entry) => sum + entry.value);
    final shown = _expanded ? list : list.take(8).toList();
    final canShowShare = total > 0 && list.every((e) => e.value >= 0);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: cardDecoration(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(widget.title,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: kTextPrimary)),
              Text(displayCents(total),
                  style: moneyStyle(size: 16, color: widget.color)),
            ]),
        const SizedBox(height: 6),
        Text('明细金额汇总 · ${list.length} 个项目',
            style: TextStyle(fontSize: 11.5, color: kTextSecondary)),
        if (list.isEmpty)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('这个范围没有相关记录',
                  style: TextStyle(fontSize: 13, color: kTextHint))),
        for (final entry in shown)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    flex: 3,
                    child: InkWell(
                        onTap: widget.onSelect == null
                            ? null
                            : () => widget.onSelect!(entry.key),
                        child: Text(entry.key,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: kTextBody)))),
                const SizedBox(width: 12),
                Expanded(
                    flex: 2,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(displayCents(entry.value),
                            style: moneyStyle(size: 14, color: widget.color)))),
              ]),
              if (canShowShare) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                              value: entry.value / total,
                              minHeight: 5,
                              backgroundColor: kSurfaceAlt,
                              valueColor:
                                  AlwaysStoppedAnimation(widget.color)))),
                  const SizedBox(width: 12),
                  SizedBox(
                      width: 44,
                      child: Text(
                          kMaskAmounts
                              ? '—'
                              : '${(entry.value / total * 100).toStringAsFixed(1)}%',
                          textAlign: TextAlign.right,
                          style:
                              TextStyle(fontSize: 11, color: kTextSecondary))),
                ]),
              ],
            ]),
          ),
        if (list.length > 8)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? '收起' : '查看全部 ${list.length} 项'),
              )),
      ]),
    );
  }
}
