import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/core/home_swipe.dart';
import 'package:xinji/data/models.dart';
import 'package:xinji/security/lock_service.dart';
import 'package:xinji/stats/range_stats.dart';
import 'package:xinji/ui/lock_page.dart';
import 'package:xinji/ui/widgets/recovery_answer_field.dart';

PayRecord record({
  required String type,
  required int gross,
  required int net,
}) =>
    PayRecord(
      periodYear: 2026,
      periodMonth: 11,
      recordType: type,
      grossCents: gross,
      deductionCents: gross - net,
      netCents: net,
      createdAt: 1,
      updatedAt: 1,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('实发率口径', () {
    test('工资和奖金都进入分子、分母', () {
      final summary = RangeSummary([
        record(type: kTypeMonthly, gross: 1000000, net: 900000),
        record(type: kTypeExtra, gross: 1000000, net: 900000),
      ]);
      expect(summary.netRate, closeTo(0.9, 0.000001));
      expect(summary.avgNet, 900000);
    });

    test('只有奖金时实发率仍有意义，没有应发时不显示', () {
      expect(
        RangeSummary([
          record(type: kTypeExtra, gross: 100000, net: 80000),
        ]).netRate,
        0.8,
      );
      expect(RangeSummary([]).netRate, isNull);
      expect(
        RangeSummary([record(type: kTypeMonthly, gross: 0, net: 0)]).netRate,
        isNull,
      );
    });
  });

  group('首页横滑区域', () {
    bool allowed(
      double x, {
      double leftInset = 0,
      double y = 200,
      bool employers = false,
      double width = 360,
    }) =>
        homeSwipeStartAllowed(
          start: Offset(x, y),
          size: Size(width, 800),
          systemGestureInsets: EdgeInsets.only(left: leftInset),
          topInset: 24,
          hasEmployerBar: employers,
        );

    test('左侧原先被排除的位置现在可以滑动，仅预留24dp', () {
      expect(allowed(23), isFalse);
      expect(allowed(24), isTrue);
      expect(allowed(48), isTrue);
      expect(allowed(100, width: 600), isTrue);
      expect(allowed(337), isFalse);
    });

    test('尊重更宽的系统返回区和雇主横滑栏', () {
      expect(allowed(35, leftInset: 40), isFalse);
      expect(allowed(40, leftInset: 40), isTrue);
      expect(allowed(48, y: 79), isFalse);
      expect(allowed(48, y: 90), isTrue);
      expect(allowed(48, y: 90, employers: true), isFalse);
      expect(allowed(48, y: 121, employers: true), isTrue);
    });
  });

  group('应用锁恢复', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('恢复答案只存哈希，错误答案不能重置PIN', () async {
      final lock = LockService();
      await lock.setupPin(
        pin: '1234',
        hintText: 'Private Answer',
        enableBiometric: false,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('lock_hint'), isNull);
      expect(prefs.getString('lock_recovery_hash'), isNot('Private Answer'));
      expect(
        await lock.resetPinWithRecovery(
          answer: 'wrong',
          newPin: '5678',
          newAnswer: 'new secret',
        ),
        isFalse,
      );
      expect(await lock.verifyPin('1234'), isTrue);
      expect(
        await lock.resetPinWithRecovery(
          answer: ' private ANSWER ',
          newPin: '5678',
          newAnswer: 'new secret',
        ),
        isTrue,
      );
      expect(await lock.verifyPin('5678'), isTrue);
      expect(await lock.verifyRecoveryAnswer('new secret'), isTrue);
      expect(await lock.verifyRecoveryAnswer('Private Answer'), isFalse);
    });

    test('旧版明文答案迁移后删除，重新加载仍能找回', () async {
      SharedPreferences.setMockInitialValues({
        'lock_enabled': true,
        'lock_hint': 'Legacy Answer',
      });
      final lock = LockService();
      await lock.load();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('lock_hint'), isFalse);
      expect(prefs.getString('lock_recovery_hash'), isNotEmpty);
      final reloaded = LockService();
      await reloaded.load();
      expect(await reloaded.verifyRecoveryAnswer('legacy answer'), isTrue);
    });

    test('PIN与找回入口共用限流，重启应用后仍等待', () async {
      final lock = LockService();
      await lock.setupPin(
        pin: '1234',
        hintText: 'secret',
        enableBiometric: false,
      );
      for (var i = 0; i < 4; i++) {
        expect(await lock.verifyPin('0000'), isFalse);
      }
      expect(await lock.verifyRecoveryAnswer('wrong'), isFalse);
      expect(lock.retryAfterSeconds, greaterThan(0));
      final reloaded = LockService();
      await reloaded.load();
      expect(await reloaded.verifyPin('1234'), isFalse);
      expect(await reloaded.verifyRecoveryAnswer('secret'), isFalse);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('lock_retry_after', 0);
      await reloaded.load();
      expect(await reloaded.verifyPin('1234'), isTrue);
    });

    testWidgets('找回页面不会显示旧版明文恢复答案', (tester) async {
      SharedPreferences.setMockInitialValues({
        'lock_hint': 'Never display this answer',
      });
      final lock = LockService();
      await lock.load();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: lock,
          child: const MaterialApp(home: ForgotPinPage()),
        ),
      );
      expect(find.text('Never display this answer'), findsNothing);
      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields.every((field) => field.obscureText), isTrue);
    });

    testWidgets('输错答案后手动清空再输入，不拼接旧值且不污染新PIN', (tester) async {
      final lock = LockService();
      var resetDone = false;
      await lock.setupPin(
        pin: '1234',
        hintText: '正确答案',
        enableBiometric: false,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: lock,
          child:
              MaterialApp(home: ForgotPinPage(onDone: () => resetDone = true)),
        ),
      );
      final answer = find.byKey(const ValueKey('verify-recovery-answer'));
      await tester.enterText(answer, '上一次输入');
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(find.text('答案不对'), findsOneWidget);

      // 模拟输入法全选删除，再以中文组合输入写入新答案。
      await tester.enterText(answer, '');
      await tester.pump();
      var field = tester.widget<TextField>(
        find.descendant(of: answer, matching: find.byType(TextField)),
      );
      expect(field.controller!.text, isEmpty);
      expect(field.controller!.value.composing, TextRange.empty);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '正确答案',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      await tester.pump();
      field = tester.widget<TextField>(
        find.descendant(of: answer, matching: find.byType(TextField)),
      );
      expect(field.controller!.text, '正确答案');
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(find.text('设置新 PIN'), findsOneWidget);
      final pin = tester.widget<TextField>(
        find.byKey(const ValueKey('recovered-new-pin')),
      );
      expect(pin.controller!.text, isEmpty);
      final newAnswer = tester.widget<RecoveryAnswerField>(
        find.byKey(const ValueKey('new-recovery-answer')),
      );
      expect(newAnswer.controller.text, isEmpty);
      await tester.enterText(
          find.byKey(const ValueKey('recovered-new-pin')), '5678');
      await tester.enterText(
          find.byKey(const ValueKey('new-recovery-answer')), '新的恢复答案');
      await tester.ensureVisible(find.text('保存并解锁'));
      await tester.tap(find.text('保存并解锁'));
      await tester.pumpAndSettle();
      expect(resetDone, isTrue);
      expect(await lock.verifyPin('5678'), isTrue);
      expect(await lock.verifyRecoveryAnswer('新的恢复答案'), isTrue);
    });

    testWidgets('清空按钮同时清除文本、光标旧位置和输入法组合区', (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecoveryAnswerField(controller: controller, label: '恢复答案'),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '旧内容');
      tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: '旧内容',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ));
      await tester.pump();
      await tester.tap(find.byTooltip('清空恢复答案'));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(controller.selection, const TextSelection.collapsed(offset: 0));
      expect(controller.value.composing, TextRange.empty);
      await tester.enterText(find.byType(TextField), '新答案');
      expect(controller.text, '新答案');
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  });
}
