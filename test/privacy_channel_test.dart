import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xinji/core/privacy_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('xinji/privacy');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('同步开关不会提前发送遮罩就绪通知', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    await PrivacyChannel.setEnabled(true);
    await PrivacyChannel.setEnabled(false);
    expect(calls.map((call) => call.method), ['setEnabled', 'setEnabled']);
    expect(calls.map((call) => call.arguments), [
      {'enabled': true},
      {'enabled': false},
    ]);
  });

  test('恢复上一版携带遮罩轮次的 maskReady 协议', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    await PrivacyChannel.markMaskReady(42);
    expect(calls.single.method, 'maskReady');
    expect(calls.single.arguments, {'seq': 42});
  });

  test('通道异常不会使启动或遮罩通知抛出异常', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    await expectLater(PrivacyChannel.setEnabled(true), completes);
    await expectLater(PrivacyChannel.markMaskReady(43), completes);
  });
}
