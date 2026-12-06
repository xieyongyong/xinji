import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/backup/cloud_backup.dart';
import 'package:xinji/backup/file_crypto.dart';
import 'package:xinji/data/models.dart';
import 'package:xinji/ui/compare_page.dart';
import 'package:xinji/ui/home_page.dart';
import 'package:xinji/ui/history_page.dart';
import 'package:xinji/ui/review_page.dart';
import 'package:xinji/ui/widgets/app_tip.dart';
import 'package:xinji/ui/widgets/monthly_breakdown.dart';
import 'ui_refresh_test.dart' as fixture;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('WebDAV解析命名空间、转义路径，屏蔽未完成上传并兼容旧备份', () {
    const body = '''<d:multistatus xmlns:d="DAV:">
      <d:response><d:href>/dav/xinji_backup.xbk</d:href><d:getcontentlength>55</d:getcontentlength></d:response>
      <d:response><d:href>/dav/xinji_22_manual_r3_i2.xbk</d:href><d:getcontentlength>200</d:getcontentlength></d:response>
      <d:response><d:href>/dav/xinji_22_manual_r3_i2.xbk.complete</d:href></d:response>
      <d:response><d:href>/dav/xinji_33_auto_r3_i2.xbk</d:href></d:response>
      <d:response><d:href>/dav/other.xbk</d:href></d:response>
    </d:multistatus>''';
    final list = parseBackupListing(body);
    expect(list.length, 2);
    expect(list.map((e) => e.name), contains(kCloudBackupName));
    expect(
        list.firstWhere((e) => e.size == 200).summary, contains('3 笔 · 2 张图'));
  });

  test('分块加密与旧XBK1互通，覆盖空文件、块边界、64KB边界', () async {
    final dir = await Directory.systemTemp.createTemp('xinji_crypto_');
    try {
      for (final size in [0, 1, 15, 16, 65535, 65536, 65537, 131072]) {
        final plain = Uint8List.fromList(List.generate(size, (i) => i % 251));
        final input = File('${dir.path}/input');
        await input.writeAsBytes(plain);
        final encrypted = '${dir.path}/encrypted',
            output = '${dir.path}/output';
        await BackupFileCrypto.transform(input.path, encrypted, 'old-password',
            encrypt: true);
        final raw = await File(encrypted).readAsBytes();
        final salt = raw.sublist(4, 20), iv = raw.sublist(20, 36);
        var key =
            sha256.convert([...salt, ...utf8.encode('old-password')]).bytes;
        for (var i = 0; i < 10000; i++) {
          key = sha256.convert([...key, ...salt]).bytes;
        }
        final legacy = enc.Encrypter(enc.AES(enc.Key(Uint8List.fromList(key)),
            mode: enc.AESMode.cbc, padding: 'PKCS7'));
        expect(
            legacy.decryptBytes(enc.Encrypted(raw.sublist(36)), iv: enc.IV(iv)),
            plain);
        await BackupFileCrypto.transform(encrypted, output, 'old-password',
            encrypt: false);
        expect(await File(output).readAsBytes(), plain);
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });

  testWidgets('普通通知在无障碍导航下也自动关闭，后来的提示替换旧提示', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(accessibleNavigation: true),
            child: Scaffold(body: Builder(builder: (c) {
              ctx = c;
              return const SizedBox();
            })))));
    showTip(ctx, '旧提示');
    await tester.pump();
    showTip(ctx, '新提示');
    await tester.pumpAndSettle();
    expect(find.text('旧提示'), findsNothing);
    expect(find.byIcon(Icons.close), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('新提示'), findsNothing);
  });

  testWidgets('未录入提醒每日一次，仅有奖金仍提醒，已有工资则不提醒', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'lock_prompt_shown': true,
      'update_last_check': now.millisecondsSinceEpoch
    });
    final state = fixture.MemoryState(
        [fixture.pay(now.year, now.month, 100, extra: true)]);
    await tester.pumpWidget(fixture.app(const HomePage(), state: state));
    await tester.pumpAndSettle();
    expect(find.text('本月工资尚未录入，记得保存工资条'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('本月工资尚未录入，记得保存工资条'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(fixture.app(const HomePage(), state: state));
    await tester.pumpAndSettle();
    expect(find.text('本月工资尚未录入，记得保存工资条'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('salary_reminder_1');
    state.records.add(fixture.pay(now.year, now.month, 100));
    await tester.pumpWidget(fixture.app(const HomePage(), state: state));
    await tester.pumpAndSettle();
    expect(find.text('本月工资尚未录入，记得保存工资条'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('工资记录不足仍能切换奖金模式', (tester) async {
    await tester.pumpWidget(
        fixture.app(const ComparePage(), state: fixture.MemoryState([])));
    await tester.pumpAndSettle();
    expect(find.text('工资对比'), findsOneWidget);
    await tester.tap(find.text('奖金'));
    await tester.pumpAndSettle();
    expect(find.text('还没有奖金 / 额外收入记录'), findsOneWidget);
  });

  testWidgets('扣款明细与代扣不一致时给出差额，并在保存前确认', (tester) async {
    final record = fixture
        .pay(2026, 1, 100000)
        .copyWith(deductionCents: 20000, netCents: 90000);
    await tester.pumpWidget(fixture.app(ReviewPage.edit(record: record),
        state: fixture.MemoryState([record])));
    await tester.pumpAndSettle();
    expect(find.text('有 1 处待核对'), findsOneWidget);
    expect(find.textContaining('扣款明细'), findsWidgets);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('仍有待核对的金额'), findsOneWidget);
    await tester.tap(find.text('返回修改'));
    await tester.pumpAndSettle();
  });

  for (final width in [320.0, 800.0]) {
    testWidgets('月度数字、负数、未录入与项目历史趋势宽 $width 布局', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final records = [
        fixture.pay(2026, 1, 100000),
        fixture.pay(2026, 2, 0),
        fixture.pay(2026, 3, -30000)
      ];
      await tester.pumpWidget(fixture.app(
          Scaffold(
              body: SingleChildScrollView(
                  child: MonthlyBreakdown(records: records, year: 2026))),
          scale: 1.4));
      await tester.pumpAndSettle();
      expect(find.text('未录入 · —'), findsWidgets);
      await tester.tap(find.text('扣款').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(fixture.app(
          const ProjectHistoryPage(
              project: '基本工资与很长的项目名称',
              category: kCategoryIncome,
              valueType: kValueAmount),
          state: fixture.MemoryState(records),
          scale: 1.4));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 笔记录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
