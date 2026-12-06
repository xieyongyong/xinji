import '../data/models.dart';

/// 一个月的聚合。
///
/// 同一个月可能有多笔（正常发放 + 补发 + 绩效二次发放），
/// 这里把该月所有「月度工资」记录合成一个视图，奖金单独一栏，
/// 避免把年终奖混进月度趋势里让图表失真。
class MonthSummary {
  final int year;
  final int month;
  final List<PayRecord> monthly;
  final List<PayRecord> extras;

  MonthSummary({
    required this.year,
    required this.month,
    this.monthly = const [],
    this.extras = const [],
  });

  bool get isEmpty => monthly.isEmpty && extras.isEmpty;
  bool get hasMultiple => monthly.length > 1;

  int get monthlyGross => monthly.fold(0, (s, r) => s + r.grossCents);
  int get monthlyDeduction => monthly.fold(0, (s, r) => s + r.deductionCents);
  int get monthlyNet => monthly.fold(0, (s, r) => s + r.netCents);
  int get extraNet => extras.fold(0, (s, r) => s + r.netCents);
  int get totalNet => monthlyNet + extraNet;

  /// 该月收入明细（按项目名累加，同名多笔合并）
  Map<String, int> get incomeItems => _itemMap(kCategoryIncome);

  /// 该月扣款明细
  Map<String, int> get deductionItems => _itemMap(kCategoryDeduction);

  Map<String, int> _itemMap(String category) {
    final map = <String, int>{};
    for (final r in monthly) {
      for (final it in r.items) {
        if (it.category != category) continue;
        if (!it.countsInTotal) continue; // 系数、推算值都不是钱
        map[it.name] = (map[it.name] ?? 0) + it.amountCents;
      }
    }
    return map;
  }

  /// 系数型项目（绩效系数 1.10…）。
  ///
  /// 它不是钱、不参与合计，但恰恰是"这个月绩效为什么少了"最直接的线索。
  /// 以前对比页把它过滤掉了，用户只能看到绩效工资变了却不知道系数变没变。
  Map<String, double> get coefficientItems {
    final map = <String, double>{};
    for (final r in monthly) {
      for (final it in r.items) {
        if (!it.isCoefficient || it.coefficient == null) continue;
        map.putIfAbsent(it.name, () => it.coefficient!);
      }
    }
    return map;
  }

  /// 推算型项目（基本绩效 = 实发绩效 ÷ 系数）。同样不是钱，但基数变了要看得见。
  Map<String, int> get derivedItems {
    final map = <String, int>{};
    for (final r in monthly) {
      for (final it in r.items) {
        if (!it.isDerived) continue;
        map[it.name] = it.amountCents;
      }
    }
    return map;
  }

  /// 信息项（部门、薪级、应出勤天数…）。同月多笔时后一条非空值覆盖。
  Map<String, String> get infoValues {
    final map = <String, String>{};
    for (final r in monthly) {
      for (final i in r.infos) {
        final v = i.value.trim();
        if (v.isNotEmpty) map[i.name] = v;
      }
    }
    return map;
  }
}

/// 一年的汇总
class YearSummary {
  final int year;

  /// 长度固定 12，下标 0 = 1 月
  final List<MonthSummary> months;

  YearSummary({required this.year, required this.months});

  int get totalMonthlyNet => months.fold(0, (s, m) => s + m.monthlyNet);
  int get totalMonthlyGross => months.fold(0, (s, m) => s + m.monthlyGross);
  int get totalMonthlyDeduction =>
      months.fold(0, (s, m) => s + m.monthlyDeduction);
  int get totalExtraNet => months.fold(0, (s, m) => s + m.extraNet);
  int get totalNet => totalMonthlyNet + totalExtraNet;

  /// 有记录的月份数（用于算月均，未录入的月份不拉低平均值）
  int get recordedMonths => months.where((m) => !m.isEmpty).length;

  int get avgMonthlyNet =>
      recordedMonths == 0 ? 0 : (totalMonthlyNet / recordedMonths).round();

  MonthSummary? get maxMonth {
    MonthSummary? best;
    for (final m in months) {
      if (m.monthly.isEmpty) continue;
      if (best == null || m.monthlyNet > best.monthlyNet) best = m;
    }
    return best;
  }

  MonthSummary? get minMonth {
    MonthSummary? worst;
    for (final m in months) {
      if (m.monthly.isEmpty) continue;
      if (worst == null || m.monthlyNet < worst.monthlyNet) worst = m;
    }
    return worst;
  }

  /// 项目年度累计：这一年每个项目一共拿了多少 / 扣了多少
  List<MapEntry<String, int>> get itemTotals {
    final map = <String, int>{};
    for (final m in months) {
      m.incomeItems.forEach((k, v) => map[k] = (map[k] ?? 0) + v);
      m.deductionItems.forEach((k, v) => map[k] = (map[k] ?? 0) + v);
    }
    final list = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }

  /// 奖金按名目汇总（年终奖、项目奖金……）
  List<MapEntry<String, int>> get extraByLabel {
    final map = <String, int>{};
    for (final m in months) {
      for (final r in m.extras) {
        final label = (r.recordLabel ?? '其他收入').trim();
        map[label] = (map[label] ?? 0) + r.netCents;
      }
    }
    final list = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }
}

/// 单项对比结果
class ItemDiff {
  final String name;
  final int aCents;
  final int bCents;
  final bool inA;
  final bool inB;

  ItemDiff({
    required this.name,
    required this.aCents,
    required this.bCents,
    required this.inA,
    required this.inB,
  });

  int get diff => bCents - aCents;

  /// 变化率（A 为 0 时无意义）
  double? get changeRate => aCents == 0 ? null : diff / aCents;

  /// 只在 B 月有 → 新增
  bool get isNew => !inA && inB;

  /// 只在 A 月有 → 消失
  bool get isGone => inA && !inB;

  /// 是否值得高亮：变动超过 50 元，或超过 5%
  bool get isNotable {
    if (isNew || isGone) return true;
    if (diff.abs() >= 5000) return true;
    final rate = changeRate;
    return rate != null && rate.abs() >= 0.05;
  }
}

/// 系数项对比（绩效系数 1.10 → 1.16）
class CoefDiff {
  final String name;
  final double? a;
  final double? b;

  CoefDiff({required this.name, this.a, this.b});

  bool get inA => a != null;
  bool get inB => b != null;
  bool get isNew => !inA && inB;
  bool get isGone => inA && !inB;

  double get diff => (b ?? 0) - (a ?? 0);
  bool get changed => isNew || isGone || diff.abs() > 0.0001;
}

/// 信息项对比（部门 "研发一中心" → "研发二中心"）
class InfoDiff {
  final String name;
  final String aValue;
  final String bValue;

  InfoDiff({required this.name, required this.aValue, required this.bValue});

  bool get inA => aValue.trim().isNotEmpty;
  bool get inB => bValue.trim().isNotEmpty;
  bool get isNew => !inA && inB;
  bool get isGone => inA && !inB;
  bool get changed => aValue.trim() != bValue.trim();
}

/// 两个月对比
class MonthComparison {
  final MonthSummary a;
  final MonthSummary b;
  final List<ItemDiff> incomeDiffs;
  final List<ItemDiff> deductionDiffs;

  /// 系数（绩效系数等）
  final List<CoefDiff> coefDiffs;

  /// 推算值（基本绩效等），金额型展示
  final List<ItemDiff> derivedDiffs;

  /// 信息项
  final List<InfoDiff> infoDiffs;

  MonthComparison({
    required this.a,
    required this.b,
    required this.incomeDiffs,
    required this.deductionDiffs,
    this.coefDiffs = const [],
    this.derivedDiffs = const [],
    this.infoDiffs = const [],
  });

  int get grossDiff => b.monthlyGross - a.monthlyGross;
  int get deductionDiff => b.monthlyDeduction - a.monthlyDeduction;
  int get netDiff => b.monthlyNet - a.monthlyNet;

  /// 变化最大的一项，用于生成一句话结论
  ItemDiff? get biggestChange {
    final all = [...incomeDiffs, ...deductionDiffs];
    if (all.isEmpty) return null;
    all.sort((x, y) => y.diff.abs().compareTo(x.diff.abs()));
    return all.first;
  }

  /// 一句话结论，例如："实发 +¥800，主要来自绩效工资 +¥800"
  String get headline {
    if (netDiff == 0) return '两月实发持平';
    final sign = netDiff > 0 ? '多' : '少';
    final base =
        '实发${netDiff > 0 ? '+' : '-'}¥${(netDiff.abs() / 100).toStringAsFixed(2)}（$sign拿）';
    final big = biggestChange;
    if (big == null || big.diff == 0) return base;
    final dir = big.diff > 0 ? '增加' : '减少';
    return '$base，其中「${big.name}」${dir} ¥${(big.diff.abs() / 100).toStringAsFixed(2)}';
  }
}

/// 统计构建器
class StatsBuilder {
  /// 把某年的记录聚合成年度视图。
  ///
  /// 原来每月都 `where` 全表扫一遍（12 次 × N 条），首页年份弹窗又按年调用
  /// N 次，等于 12×年数×记录数。这里改成一次遍历按月份分桶，O(记录数 + 12)。
  static YearSummary buildYear(List<PayRecord> allRecords, int year) {
    final byMonth = <int, List<PayRecord>>{};
    for (final r in allRecords) {
      if (r.periodYear != year) continue;
      byMonth.putIfAbsent(r.periodMonth, () => []).add(r);
    }
    final months = <MonthSummary>[];
    for (var m = 1; m <= 12; m++) {
      final inMonth = byMonth[m] ?? const <PayRecord>[];
      months.add(MonthSummary(
        year: year,
        month: m,
        monthly: inMonth.where((r) => r.recordType == kTypeMonthly).toList(),
        extras: inMonth.where((r) => r.recordType == kTypeExtra).toList(),
      ));
    }
    return YearSummary(year: year, months: months);
  }

  /// 把所有记录按「年-月」聚成可比较的期列表（跨年，从早到晚）。
  ///
  /// 对比页原来只能在一年内比，跨年（2025-12 ↔ 2026-01）根本选不出来。
  /// 这里不再经过 [YearSummary]，直接按期间聚合。
  static List<MonthSummary> buildPeriods(List<PayRecord> allRecords) {
    final groups = <int, List<PayRecord>>{};
    for (final r in allRecords) {
      groups.putIfAbsent(r.periodYear * 100 + r.periodMonth, () => []).add(r);
    }
    final keys = groups.keys.toList()..sort();
    return [
      for (final k in keys)
        MonthSummary(
          year: k ~/ 100,
          month: k % 100,
          monthly:
              groups[k]!.where((r) => r.recordType == kTypeMonthly).toList(),
          extras: groups[k]!.where((r) => r.recordType == kTypeExtra).toList(),
        ),
    ];
  }

  /// 两个月逐项对比（只比月度工资，奖金不掺进来）
  static MonthComparison compare(MonthSummary a, MonthSummary b) {
    return MonthComparison(
      a: a,
      b: b,
      incomeDiffs: _diffMap(a.incomeItems, b.incomeItems),
      deductionDiffs: _diffMap(a.deductionItems, b.deductionItems),
      coefDiffs: _diffCoef(a.coefficientItems, b.coefficientItems),
      derivedDiffs: _diffMap(a.derivedItems, b.derivedItems),
      infoDiffs: _diffInfo(a.infoValues, b.infoValues),
    );
  }

  /// Compare two selected payments, including irregular bonuses, without changing their type.
  static MonthComparison compareRecords(PayRecord a, PayRecord b) => compare(
        MonthSummary(year: a.periodYear, month: a.periodMonth, monthly: [a]),
        MonthSummary(year: b.periodYear, month: b.periodMonth, monthly: [b]),
      );

  static List<CoefDiff> _diffCoef(
      Map<String, double> a, Map<String, double> b) {
    final keys = <String>{...a.keys, ...b.keys};
    final list = keys.map((k) => CoefDiff(name: k, a: a[k], b: b[k])).toList();
    // 有变化的排前面，变化大的更靠前
    list.sort((x, y) {
      if (x.changed != y.changed) return x.changed ? -1 : 1;
      return y.diff.abs().compareTo(x.diff.abs());
    });
    return list;
  }

  static List<InfoDiff> _diffInfo(
      Map<String, String> a, Map<String, String> b) {
    final keys = <String>{...a.keys, ...b.keys};
    final list = keys
        .map((k) => InfoDiff(name: k, aValue: a[k] ?? '', bValue: b[k] ?? ''))
        .toList();
    list.sort((x, y) {
      if (x.changed != y.changed) return x.changed ? -1 : 1;
      return x.name.compareTo(y.name);
    });
    return list;
  }

  static List<ItemDiff> _diffMap(Map<String, int> a, Map<String, int> b) {
    final keys = <String>{...a.keys, ...b.keys};
    final list = keys.map((k) {
      final av = a[k];
      final bv = b[k];
      return ItemDiff(
        name: k,
        aCents: av ?? 0,
        bCents: bv ?? 0,
        inA: av != null,
        inB: bv != null,
      );
    }).toList();

    // 变动大的排前面，方便一眼看到"哪里变了"
    list.sort((x, y) => y.diff.abs().compareTo(x.diff.abs()));
    return list;
  }
}
