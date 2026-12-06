import 'package:flutter/material.dart';

/// 一套可选配色：只定义一个种子色，整套配色由 ColorScheme.fromSeed 派生。
class SeedScheme {
  final String name;
  final Color seed;
  final Color accent;
  const SeedScheme(this.name, this.seed, this.accent);
}

class PaletteColor {
  final String name;
  final Color color;
  const PaletteColor(this.name, this.color);
}

/// Direct-pick colors for the four independent palette roles.
const kPaletteColors = <PaletteColor>[
  PaletteColor('玫红', Color(0xFFB4434C)),
  PaletteColor('莓果', Color(0xFFC2185B)),
  PaletteColor('珊瑚', Color(0xFFE45B5B)),
  PaletteColor('橘红', Color(0xFFE65C32)),
  PaletteColor('橙色', Color(0xFFE67822)),
  PaletteColor('琥珀', Color(0xFFB98000)),
  PaletteColor('橄榄', Color(0xFF718A28)),
  PaletteColor('绿色', Color(0xFF2E7D32)),
  PaletteColor('翡翠', Color(0xFF16846A)),
  PaletteColor('青绿', Color(0xFF00796B)),
  PaletteColor('青蓝', Color(0xFF008A9A)),
  PaletteColor('天蓝', Color(0xFF1685C0)),
  PaletteColor('蓝色', Color(0xFF1565C0)),
  PaletteColor('靛蓝', Color(0xFF3F51B5)),
  PaletteColor('紫罗兰', Color(0xFF673AB7)),
  PaletteColor('紫色', Color(0xFF7B1FA2)),
  PaletteColor('梅紫', Color(0xFF8E4B78)),
  PaletteColor('棕色', Color(0xFF795548)),
  PaletteColor('石墨', Color(0xFF54606A)),
  PaletteColor('灰色', Color(0xFF757575)),
];

/// 5 套预设主色。顺序即设置页里的顺序，index 存进 SharedPreferences，别随意调整。
const kSeedSchemes = <SeedScheme>[
  SeedScheme('靛蓝', Color(0xFF3F6FB5), Color(0xFFB4671E)),
  SeedScheme('墨绿', Color(0xFF2E7D6B), Color(0xFFB44374)),
  SeedScheme('紫罗兰', Color(0xFF7B5EA7), Color(0xFF39836B)),
  SeedScheme('暖橙', Color(0xFFB4671E), Color(0xFF4B70AF)),
  SeedScheme('玫红', Color(0xFFB4434C), Color(0xFF347E78)),
];

/// 从主色自动搭配相邻色相的奖金辅色。
Color pairedAccent(Color seed) {
  final hsv = HSVColor.fromColor(seed);
  return HSVColor.fromAHSV(
    1,
    (hsv.hue + 145) % 360,
    hsv.saturation.clamp(.48, .78).toDouble(),
    hsv.value.clamp(.48, .74).toDouble(),
  ).toColor();
}

/// 涨跌色、收入/扣款色是语义色，不随主色方案变，避免"收入突然变紫"这种困惑。
/// 收入/扣款按中国习惯：收入红、扣款绿（涨红跌绿），全 App 统一走这两个常量。
const Color kUp = Color(0xFFC62828);
const Color kDown = Color(0xFF2E7D32);
const Color kIncome = Color(0xFFC0392B); // 收入=红
const Color kDeduction = Color(0xFF27834C); // 扣款=绿

/// 调色板：把散落在各页面的硬编码颜色收敛成一组语义色。
///
/// 浅色/深色各一套。所有 getter（kSurface/kTextPrimary...）都从 [appPalette] 读，
/// 切换主题时只要替换 appPalette，整棵树 rebuild 后自然取到新颜色。
class AppPalette {
  final bool dark;
  final Color seed;
  final Color accent;
  final ColorScheme scheme;

  late final Color scaffold = dark
      ? const Color(0xFF121417)
      : Color.alphaBlend(seed.withValues(alpha: .045), const Color(0xFFF7F8FA));
  late final Color surface = dark
      ? const Color(0xFF1E2225)
      : Color.alphaBlend(seed.withValues(alpha: .025), Colors.white);
  late final Color surfaceAlt = dark
      ? const Color(0xFF292E32)
      : Color.alphaBlend(seed.withValues(alpha: .07), const Color(0xFFF4F5F8));
  late final Color dialogSurface = dark
      ? const Color(0xFF24292D)
      : Color.alphaBlend(seed.withValues(alpha: .07), const Color(0xFFF7F8FC));
  late final Color border = dark
      ? const Color(0xFF34393D)
      : Color.alphaBlend(seed.withValues(alpha: .08), const Color(0xFFEDEFED));
  late final Color divider = dark
      ? const Color(0xFF2C3134)
      : Color.alphaBlend(seed.withValues(alpha: .06), const Color(0xFFE6E8E6));

  late final Color textPrimary =
      dark ? const Color(0xFFECEFEC) : const Color(0xFF1B1C1B);
  late final Color textBody =
      dark ? const Color(0xFFD5DAD5) : const Color(0xFF3A3F3A);
  late final Color textMedium =
      dark ? const Color(0xFFA8AEA8) : const Color(0xFF6B6F6B);
  late final Color textSecondary =
      dark ? const Color(0xFF9AA09A) : const Color(0xFF8A8F8A);
  late final Color textHint =
      dark ? const Color(0xFF7E857E) : const Color(0xFFB0B5B0);
  late final Color textFaint =
      dark ? const Color(0xFF6B726B) : const Color(0xFFC4C9C4);

  late final Color warnBg =
      dark ? const Color(0xFF3A2E12) : const Color(0xFFFFF6E5);
  late final Color warnBorder =
      dark ? const Color(0xFF7A5E1E) : const Color(0xFFE9B949);
  late final Color warnIcon =
      dark ? const Color(0xFFD9A93A) : const Color(0xFF9A6B00);
  late final Color warnText =
      dark ? const Color(0xFFF0D18A) : const Color(0xFF6B4E00);
  late final Color warnLink =
      dark ? const Color(0xFFE8B95C) : const Color(0xFF8A6A1F);

  late final Color infoBg =
      dark ? const Color(0xFF12302C) : const Color(0xFFEAF3F1);
  late final Color infoText =
      dark ? const Color(0xFF9FD8CC) : const Color(0xFF3D5A54);

  late final Color income =
      dark ? const Color(0xFFF0715F) : kIncome; // 收入=红，深色用亮红
  late final Color deduction =
      dark ? const Color(0xFF5FCB8A) : kDeduction; // 扣款=绿，深色用亮绿
  late final Color extra = accent;
  late final Color extraBg = Color.alphaBlend(
    accent.withValues(alpha: dark ? .22 : .09),
    surfaceAlt,
  );

  AppPalette({required this.dark, required this.seed, Color? accent})
      : accent = accent ?? pairedAccent(seed),
        scheme = ColorScheme.fromSeed(
            seedColor: seed,
            brightness: dark ? Brightness.dark : Brightness.light);
}

AppPalette _current = AppPalette(
  dark: false,
  seed: kSeedSchemes.first.seed,
  accent: kSeedSchemes.first.accent,
);
AppPalette get appPalette => _current;

/// 由 AppSettings.load()/setter 调用，切换配色与深浅模式。
void applyAppTheme(
    {required int seedIndex,
    Color? customSeed,
    Color? customAccent,
    required ThemeMode mode,
    required Brightness platformBrightness}) {
  final i = seedIndex < 0 || seedIndex >= kSeedSchemes.length ? 0 : seedIndex;
  final dark = mode == ThemeMode.dark ||
      (mode == ThemeMode.system && platformBrightness == Brightness.dark);
  final seed = customSeed ?? kSeedSchemes[i].seed;
  _current = AppPalette(
    dark: dark,
    seed: seed,
    accent: customAccent ??
        (customSeed == null ? kSeedSchemes[i].accent : pairedAccent(seed)),
  );
}

/// 按主色调生成 ThemeData。
ThemeData buildTheme(
    {Brightness brightness = Brightness.light,
    int seedIndex = 0,
    Color? customSeed}) {
  final i = seedIndex < 0 || seedIndex >= kSeedSchemes.length ? 0 : seedIndex;
  final seed = customSeed ?? kSeedSchemes[i].seed;
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final dark = brightness == Brightness.dark;
  final scaffold = dark
      ? const Color(0xFF121417)
      : Color.alphaBlend(seed.withValues(alpha: .045), const Color(0xFFF7F8FA));
  final onBg = dark ? const Color(0xFFECEFEC) : const Color(0xFF1B1C1B);
  final dialogSurface = dark
      ? const Color(0xFF24292D)
      : Color.alphaBlend(seed.withValues(alpha: .07), const Color(0xFFF7F8FC));
  final fieldBorder = dark
      ? const Color(0xFF41484D)
      : Color.alphaBlend(seed.withValues(alpha: .08), const Color(0xFFDDE1DD));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffold,
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: _segmentedButtonStyle(scheme, brightness),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      fillColor: Colors.transparent,
      hintStyle: TextStyle(
        color: dark ? const Color(0xFF7E857E) : const Color(0xFFB0B5B0),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: fieldBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: fieldBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dialogSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: TextStyle(
          fontSize: 17, fontWeight: FontWeight.w600, color: onBg, height: 1.3),
      contentTextStyle: TextStyle(fontSize: 14, height: 1.65, color: onBg),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      backgroundColor: scaffold,
      foregroundColor: onBg,
      titleTextStyle:
          TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: onBg),
    ),
    dividerTheme: DividerThemeData(
      color: dark ? const Color(0xFF2C3134) : const Color(0xFFE6E8E6),
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// 下面这组 getter 供各页面使用：不再写 const Color(0xFF...)，统一走语义色。
Color get kSeed => appPalette.seed;
Color get kSurface => appPalette.surface;
Color get kSurfaceAlt => appPalette.surfaceAlt;
Color get kBorder => appPalette.border;
Color get kDivider => appPalette.divider;
Color get kScaffold => appPalette.scaffold;
Color get kTextPrimary => appPalette.textPrimary;
Color get kTextBody => appPalette.textBody;
Color get kTextMedium => appPalette.textMedium;
Color get kTextSecondary => appPalette.textSecondary;
Color get kTextHint => appPalette.textHint;
Color get kTextFaint => appPalette.textFaint;
Color get kWarnBg => appPalette.warnBg;
Color get kWarnBorder => appPalette.warnBorder;
Color get kWarnIcon => appPalette.warnIcon;
Color get kWarnText => appPalette.warnText;
Color get kWarnLink => appPalette.warnLink;
Color get kInfoBg => appPalette.infoBg;
Color get kInfoText => appPalette.infoText;
Color get kIncomeFg => appPalette.income;
Color get kDeductionFg => appPalette.deduction;
Color get kExtra => appPalette.extra;
Color get kExtraBg => appPalette.extraBg;

/// 卡片统一外观。跟随主题，深色下是深灰卡片而非白块。
BoxDecoration cardDecoration({double radius = 16}) => BoxDecoration(
      color: kSurface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: kBorder),
      boxShadow: const [
        BoxShadow(
            color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 2)),
      ],
    );

/// Clean, compact styling for the filter segments used across list pages.
ButtonStyle themedSegmentedButtonStyle(BuildContext context) {
  return _segmentedButtonStyle(
      Theme.of(context).colorScheme, Theme.of(context).brightness);
}

ButtonStyle _segmentedButtonStyle(ColorScheme scheme, Brightness brightness) {
  final selectedFill = scheme.primary;
  final unselectedFill =
      brightness == Brightness.dark ? const Color(0xFF292E32) : Colors.white;
  return ButtonStyle(
    visualDensity: VisualDensity.compact,
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? selectedFill : unselectedFill),
    foregroundColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : kTextSecondary),
    side: WidgetStateProperty.resolveWith((states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? scheme.primary.withValues(alpha: .38)
              : kBorder,
        )),
  );
}

/// 金额文本样式（等宽数字，对齐好看）。默认色跟随主题前景。
TextStyle moneyStyle({
  double size = 20,
  FontWeight weight = FontWeight.w600,
  Color? color,
}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? kTextPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
