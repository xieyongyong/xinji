import 'package:flutter_test/flutter_test.dart';
import 'package:xinji/core/crash_log.dart';

void main() {
  test('diagnostics redact local paths and common account identifiers', () {
    final sanitized = CrashLog.sanitize(
      'file:///D:/Users/Alice/Pictures/payslip.jpg '
      r'D:\Users\Alice\AppData\Local\cache\slip.png '
      'https://alice:secret@example.com/backup?token=abc123 '
      'alice@example.com 13800138000',
    );

    expect(sanitized, isNot(contains('Alice')));
    expect(sanitized, isNot(contains('payslip.jpg')));
    expect(sanitized, isNot(contains('secret')));
    expect(sanitized, isNot(contains('abc123')));
    expect(sanitized, isNot(contains('alice@example.com')));
    expect(sanitized, isNot(contains('13800138000')));
    expect(sanitized, contains('[本地路径已隐藏]'));
    expect(sanitized, contains('[认证信息已隐藏]'));
    expect(sanitized, contains('token=[已隐藏]'));
    expect(sanitized, contains('[邮箱已隐藏]'));
    expect(sanitized, contains('[手机号已隐藏]'));
  });
}
