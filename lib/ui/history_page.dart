import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/money.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'detail_page.dart';
import 'theme.dart';

/// A focused history view opened from a pay item in Statistics or Details.
class ProjectHistoryPage extends StatefulWidget {
  final String project;
  final String category;
  final String valueType;

  const ProjectHistoryPage({
    super.key,
    required this.project,
    required this.category,
    required this.valueType,
  });

  @override
  State<ProjectHistoryPage> createState() => _ProjectHistoryPageState();
}

class _ProjectHistoryPageState extends State<ProjectHistoryPage> {
  late int? _employer = context.read<AppState>().currentEmployerId;
  String _type = kTypeMonthly;

  List<PayItem> _matching(AppState state, PayRecord record) {
    final templates =
        state.templates.where((template) => template.matches(widget.project));
    return record.items
        .where((item) =>
            item.category == widget.category &&
            item.valueType == widget.valueType &&
            (normalizeName(item.name) == normalizeName(widget.project) ||
                templates.any((template) => template.matches(item.name))))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    int value(PayRecord record) => _matching(state, record)
        .fold<int>(0, (sum, item) => sum + item.amountCents);

    final records = state.records
        .where((record) =>
            (_employer == null || record.employerId == _employer) &&
            record.recordType == _type &&
            _matching(state, record).isNotEmpty)
        .toList()
      ..sort((a, b) => (b.periodYear * 100 + b.periodMonth)
          .compareTo(a.periodYear * 100 + a.periodMonth));

    final largest = records.fold<int>(1,
        (max, record) => value(record).abs() > max ? value(record).abs() : max);

    return Scaffold(
      appBar: AppBar(title: Text('${widget.project} · 历史趋势')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<int>(
            value: _employer ?? -1,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '雇主'),
            items: [
              const DropdownMenuItem(value: -1, child: Text('全部雇主（跨雇主查看）')),
              for (final employer in state.employers)
                DropdownMenuItem(
                    value: employer.id,
                    child: Text(employer.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (id) => setState(() => _employer = id == -1 ? null : id),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            showSelectedIcon: false,
            style: themedSegmentedButtonStyle(context),
            segments: const [
              ButtonSegment(value: kTypeMonthly, label: Text('月度工资')),
              ButtonSegment(value: kTypeExtra, label: Text('奖金 / 额外')),
            ],
            selected: {_type},
            onSelectionChanged: (selection) =>
                setState(() => _type = selection.first),
          ),
          const SizedBox(height: 12),
          Text(
            '${records.length} 笔记录 · 未出现的月份为未录入，不按零计算',
            style: TextStyle(color: kTextSecondary),
          ),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 56),
              child: Text(
                '这个项目还没有历史记录',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextHint),
              ),
            ),
          if (records.length >= 2 && widget.valueType != kValueCoefficient)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '最近两期变化 ${displayCents(value(records[0]) - value(records[1]), withSign: true)}',
                style: moneyStyle(size: 22),
              ),
            ),
          for (final record in records)
            _recordCard(
              context,
              state,
              record,
              _matching(state, record),
              value(record),
              largest,
            ),
        ],
      ),
    );
  }

  Widget _recordCard(
    BuildContext context,
    AppState state,
    PayRecord record,
    List<PayItem> items,
    int amount,
    int largest,
  ) {
    final coefficient = widget.valueType == kValueCoefficient;
    final amountLabel = coefficient
        ? (kMaskAmounts
            ? '••••'
            : items
                .map((item) =>
                    '× ${item.coefficient?.toStringAsFixed(2) ?? '—'}')
                .join(' / '))
        : displayCents(amount);

    return Card(
      color: kSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(top: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: kBorder),
      ),
      child: InkWell(
        onTap: record.id == null
            ? null
            : () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DetailPage(recordId: record.id!),
                  ),
                ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: kSeed.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${record.periodYear}年${record.periodMonth}月',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    state.employerById(record.employerId)?.name ?? '未指定雇主',
                    style: TextStyle(color: kTextSecondary, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                amountLabel,
                style: moneyStyle(
                    size: 20, color: Theme.of(context).colorScheme.primary),
              ),
              if (!coefficient && !kMaskAmounts) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: amount.abs() / largest,
                  color: amount < 0 ? kDeductionFg : kSeed,
                ),
              ],
              Text(
                '${widget.valueType == kValueDerived ? '推算值 · 不计入合计 · ' : ''}${items.map((item) => item.name).join('、')}',
                style: TextStyle(color: kTextSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
