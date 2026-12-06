import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用锁。
///
/// 设计取舍（和需求确认时一致）：
/// - **生物识别为主**：指纹/面容优先，日常几乎不用输 PIN
/// - **PIN 兜底**：生物识别不可用（湿手、传感器脏、没录入）时用
/// - **恢复答案找回**：答案不显示，只保存加盐哈希；旧版明文在加载时迁移并删除。
/// - PIN / 恢复答案共用失败限流，避免切换入口绕过等待时间。
class LockService extends ChangeNotifier {
  static const _kEnabled = 'lock_enabled';
  static const _kPinHash = 'lock_pin_hash';
  static const _kPinSalt = 'lock_pin_salt';
  static const _kHint = 'lock_hint';
  static const _kRecoveryHash = 'lock_recovery_hash';
  static const _kRecoverySalt = 'lock_recovery_salt';
  static const _kFailedAttempts = 'lock_failed_attempts';
  static const _kRetryAfter = 'lock_retry_after';
  static const _kBioEnabled = 'lock_bio_enabled';

  final LocalAuthentication _auth = LocalAuthentication();

  /// 内存里的锁状态。冷启动、以及后台超过设定时长都会置为 true
  bool locked = false;

  /// 后台隐私遮罩是否可见。
  ///
  /// 由 `main.dart` 的 lifecycle 驱动：`inactive` / `paused` 置 true，
  /// `resumed` 置 false。之所以放在 Service 里而不是页面内，
  /// 是因为遮罩挂在 `MaterialApp.builder` 的最外层，要盖住所有页面。
  bool masked = false;

  bool _enabled = false;
  String? _pinHash;
  String? _pinSalt;
  String? _recoveryHash;
  String? _recoverySalt;
  int _failedAttempts = 0;
  int _retryAfter = 0;
  bool _bioEnabled = true;

  bool get enabled => _enabled;
  bool get bioEnabled => _bioEnabled;
  int get retryAfterSeconds {
    final remaining = _retryAfter - DateTime.now().millisecondsSinceEpoch;
    return remaining <= 0 ? 0 : (remaining / 1000).ceil();
  }

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    _enabled = sp.getBool(_kEnabled) ?? false;
    _pinHash = sp.getString(_kPinHash);
    _pinSalt = sp.getString(_kPinSalt);
    _recoveryHash = sp.getString(_kRecoveryHash);
    _recoverySalt = sp.getString(_kRecoverySalt);
    _failedAttempts = sp.getInt(_kFailedAttempts) ?? 0;
    _retryAfter = sp.getInt(_kRetryAfter) ?? 0;
    // 保留旧用户的恢复答案，但不再向界面暴露明文。
    final legacyAnswer = sp.getString(_kHint);
    if ((_recoveryHash == null || _recoverySalt == null) &&
        legacyAnswer != null && legacyAnswer.trim().isNotEmpty) {
      await _saveRecoveryAnswer(sp, legacyAnswer);
    }
    await sp.remove(_kHint);
    _bioEnabled = sp.getBool(_kBioEnabled) ?? true;
    locked = _enabled;
  }

  /// 是否为「首次设置」：还没走过设置引导
  bool get needsSetup => _pinHash == null;

  // ------------------------------------------------------------ 设置

  Future<void> setupPin({
    required String pin,
    required String hintText,
    required bool enableBiometric,
  }) async {
    final salt = _randomSalt();
    final hash = _hash(pin, salt);

    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPinSalt, salt);
    await sp.setString(_kPinHash, hash);
    await _saveRecoveryAnswer(sp, hintText);
    await sp.setBool(_kBioEnabled, enableBiometric);
    await sp.setBool(_kEnabled, true);

    _pinSalt = salt;
    _pinHash = hash;
    _bioEnabled = enableBiometric;
    _enabled = true;
    locked = false;
    await _clearAttempts(sp);
  }

  /// 服务层再次验证答案，不能只依靠页面上的“已验证”状态重设 PIN。
  Future<bool> resetPinWithRecovery({
    required String answer,
    required String newPin,
    required String newAnswer,
  }) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(newPin) || newAnswer.trim().isEmpty) {
      throw ArgumentError('PIN 或恢复答案格式不正确');
    }
    if (!await verifyRecoveryAnswer(answer)) return false;
    final salt = _randomSalt();
    final hash = _hash(newPin, salt);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPinSalt, salt);
    await sp.setString(_kPinHash, hash);
    await _saveRecoveryAnswer(sp, newAnswer);
    _pinSalt = salt;
    _pinHash = hash;
    locked = false;
    // 找回 PIN 成功后必须通知，否则全局锁层不会撤掉。
    notifyListeners();
    return true;
  }

  /// 校验恢复答案（兼容旧版忽略大小写与首尾空格的规则）。
  Future<bool> verifyRecoveryAnswer(String answer) async {
    if (retryAfterSeconds > 0) return false;
    final hash = _recoveryHash;
    final salt = _recoverySalt;
    final ok = hash != null && salt != null &&
        _constantTimeEquals(_hash(answer.trim().toLowerCase(), salt), hash);
    await _recordAttempt(ok);
    return ok;
  }

  Future<void> disable() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kEnabled, false);
    await sp.remove(_kPinHash);
    await sp.remove(_kPinSalt);
    await sp.remove(_kHint);
    await sp.remove(_kRecoveryHash);
    await sp.remove(_kRecoverySalt);
    await _clearAttempts(sp);
    _enabled = false;
    _pinHash = null;
    _pinSalt = null;
    _recoveryHash = null;
    _recoverySalt = null;
    locked = false;
  }

  /// 是否改过 PIN（设置页用）
  Future<bool> changePin({required String oldPin, required String newPin}) async {
    if (!await verifyPin(oldPin)) return false;
    final salt = _randomSalt();
    final hash = _hash(newPin, salt);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPinSalt, salt);
    await sp.setString(_kPinHash, hash);
    _pinSalt = salt;
    _pinHash = hash;
    return true;
  }

  // ------------------------------------------------------------ 验证

  Future<bool> verifyPin(String pin) async {
    if (retryAfterSeconds > 0) return false;
    final hash = _pinHash;
    final salt = _pinSalt;
    final ok = hash != null && salt != null &&
        _constantTimeEquals(_hash(pin, salt), hash);
    await _recordAttempt(ok);
    return ok;
  }

  Future<void> _saveRecoveryAnswer(SharedPreferences sp, String answer) async {
    final salt = _randomSalt();
    final hash = _hash(answer.trim().toLowerCase(), salt);
    await sp.setString(_kRecoverySalt, salt);
    await sp.setString(_kRecoveryHash, hash);
    await sp.remove(_kHint);
    _recoverySalt = salt;
    _recoveryHash = hash;
  }

  Future<void> _clearAttempts(SharedPreferences sp) async {
    _failedAttempts = 0;
    _retryAfter = 0;
    await sp.remove(_kFailedAttempts);
    await sp.remove(_kRetryAfter);
  }

  Future<void> _recordAttempt(bool success) async {
    final sp = await SharedPreferences.getInstance();
    if (success) {
      await _clearAttempts(sp);
      return;
    }
    _failedAttempts++;
    if (_failedAttempts >= 5) {
      _failedAttempts = 0;
      _retryAfter = DateTime.now().add(const Duration(seconds: 30))
          .millisecondsSinceEpoch;
    }
    await sp.setInt(_kFailedAttempts, _failedAttempts);
    await sp.setInt(_kRetryAfter, _retryAfter);
  }

  /// 设备是否支持并已录入生物识别
  Future<bool> canUseBiometric() async {
    if (!_bioEnabled) return false;
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return false;
      final canCheck = await _auth.canCheckBiometrics;
      if (!canCheck) return false;
      final available = await _auth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 弹出指纹/面容验证
  Future<bool> authenticateBiometric() async {
    try {
      return await _auth.authenticate(
        localizedReason: '验证身份以查看工资数据',
        options: const AuthenticationOptions(
          biometricOnly: false, // 允许回退到系统密码
          // stickyAuth 关闭：切后台/来电打断验证后，系统会在回前台时自动重弹，
          // 和 LockPage 自己的一次弹框叠加，表现为「指纹框一直弹个不停」。
          // 关掉后被打断就当作本次取消，用户回锁屏页手动点指纹即可。
          stickyAuth: false,
          useErrorDialogs: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  void unlock() {
    if (!locked) return;
    locked = false;
    notifyListeners();
  }

  void lockNow() {
    if (!_enabled) return;
    locked = true;
    notifyListeners();
  }

  // ------------------------------------------------------------ 后台遮罩

  /// 盖上后台隐私遮罩。幂等，lifecycle 里可以放心重复调用。
  void mask() {
    if (masked) return;
    masked = true;
    notifyListeners();
  }

  /// 撤掉遮罩。回到前台时调用（该上锁时 `_RootGate` / 锁层会挡）。
  void unmask() {
    if (!masked) return;
    masked = false;
    notifyListeners();
  }

  // ------------------------------------------------------------ 内部

  String _randomSalt() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    return base64Encode(bytes);
  }

  /// 加盐 + 12000 轮 SHA-256。手机上约 100~300ms，肉眼几乎无感，
  /// 但让暴力猜 PIN 的成本提高几个数量级。
  String _hash(String pin, String salt) {
    var digest = sha256.convert(utf8.encode('$salt|$pin')).bytes;
    final saltBytes = utf8.encode(salt);
    for (var i = 0; i < 12000; i++) {
      digest = sha256.convert([...digest, ...saltBytes]).bytes;
    }
    return base64Encode(digest);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return result == 0;
  }
}
