import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/backup/cloud_backup.dart';
import 'package:xinji/core/app_settings.dart';
import 'package:xinji/security/lock_service.dart';
import 'package:xinji/state/app_state.dart';
import 'package:xinji/ui/settings_page.dart';

void main() {
  const channel = MethodChannel('xinji/app');
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => '2.7.10');
  });

  testWidgets('设置显示配置状态与本地、云盘最近成功时间', (tester) async {
    final stamp = DateTime(2026, 11, 28, 9, 30).millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      'last_backup_at': stamp,
      kCloudBackupLastUploadedAt: stamp,
    });
    await const WebDavConfig(
            url: 'https://example.invalid', user: 'test', password: 'test')
        .save();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
        ChangeNotifierProvider(create: (_) => AppSettings()),
        ChangeNotifierProvider(create: (_) => LockService()),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('云盘备份（WebDAV）'), 400);
    await tester.pumpAndSettle();
    expect(find.textContaining('已配置 · 自动备份未开启'), findsOneWidget);
    expect(find.textContaining('2026.11.28 09:30'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('调色盘可直接为主辅色和涨跌色分别选色', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
        ChangeNotifierProvider<AppSettings>.value(value: settings),
        ChangeNotifierProvider(create: (_) => LockService()),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('调色盘'));
    await tester.pumpAndSettle();

    expect(find.text('选择工资主色'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '奖金辅色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('莓果'));
    await tester.tap(find.widgetWithText(ChoiceChip, '上涨'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('靛蓝').last);
    await tester.tap(find.widgetWithText(ChoiceChip, '下跌'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('紫色'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(settings.themeAccent, const Color(0xFFC2185B));
    expect(settings.upColor, const Color(0xFF3F51B5));
    expect(settings.downColor, const Color(0xFF7B1FA2));
    expect(tester.takeException(), isNull);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  for (final width in [320.0, 360.0, 800.0]) {
    testWidgets('宽 $width 的设置说明仅在点击薪迹信息入口后显示', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppState()),
          ChangeNotifierProvider(create: (_) => AppSettings()),
          ChangeNotifierProvider(create: (_) => LockService()),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('薪迹'), 400);
      await tester.pumpAndSettle();
      expect(find.text('薪迹 · 本地存档'), findsNothing);
      expect(find.textContaining('工资记录与图片默认保存在本机'), findsNothing);
      expect(find.textContaining('版本 2.7.10'), findsOneWidget);

      final row = find.widgetWithText(ListTile, '薪迹');
      await tester.tap(find.descendant(
        of: row,
        matching: find.byIcon(Icons.info_outline),
      ));
      await tester.pumpAndSettle();
      expect(find.text('关于薪迹'), findsOneWidget);
      expect(find.textContaining('工资记录与图片默认保存在本机'), findsOneWidget);
      expect(find.textContaining('备份文件会加密上传至你配置的云盘'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(find.text('关于薪迹'), findsNothing);
      await tester.tap(find.text('薪迹'));
      await tester.pumpAndSettle();
      expect(find.text('关于薪迹'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
