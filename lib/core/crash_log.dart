import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 崩溃与异常日志。
///
/// 为什么需要：本地离线 App 出问题时，用户只能描述"闪退了"，
/// 开发者拿不到任何堆栈。把最近的异常落到文件里，至少能在设置页
/// 翻出来看一眼，或者导出给开发者定位。
///
/// 局限要说明白：**原生层的崩溃（例如内存不足被系统 kill）拦不住**，
/// 这里只能抓 Dart 层的异常。
class CrashLog {
  static final _fileUri = RegExp(r'file://[^\s"<>]+', caseSensitive: false);
  static final _windowsPath = RegExp(
      r'(?<![A-Za-z0-9_])(?:[A-Za-z]:[\\/])(?:[^\\/\s"<>:]+[\\/])*[^\\/\s"<>:]*');
  static final _unixPath = RegExp(r'(?<![:/])/(?:[^/\s"<>]+/)+[^/\s"<>]*');
  static final _urlCredentials =
      RegExp(r'((?:https?|ftp)://)[^/@\s]+:[^/@\s]+@', caseSensitive: false);
  static final _sensitiveValue = RegExp(
    r'\b(password|passwd|token|authorization|api[_-]?key|secret)\b(\s*[:=]\s*)("[^"]*"|[^\s&,;]+)',
    caseSensitive: false,
  );
  static final _email = RegExp(r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
      caseSensitive: false);
  static final _phone = RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)');

  static File? _file;

  /// 最近一次异常摘要，设置页直接展示
  static String? lastError;

  /// Hide machine-specific paths before persisting or showing diagnostics.
  static String sanitize(String text) => text
      .replaceAllMapped(_urlCredentials, (match) => '${match[1]}[认证信息已隐藏]@')
      .replaceAllMapped(
          _sensitiveValue, (match) => '${match[1]}${match[2]}[已隐藏]')
      .replaceAll(_email, '[邮箱已隐藏]')
      .replaceAll(_phone, '[手机号已隐藏]')
      .replaceAll(_fileUri, '[本地路径已隐藏]')
      .replaceAll(_windowsPath, '[本地路径已隐藏]')
      .replaceAll(_unixPath, '[本地路径已隐藏]');

  static Future<void> init() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File(p.join(dir.path, 'crash.log'));
      await _trimIfTooBig();
    } catch (_) {
      _file = null;
    }

    FlutterError.onError = (details) {
      _write(
          'FlutterError: ${details.exceptionAsString()}\n${details.stack ?? ''}');
      FlutterError.presentError(details);
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      _write('Uncaught: $error\n$stack');
      return true;
    };
  }

  /// 记一条"面包屑"：不是异常，但出问题时要能看到走到哪一步了。
  ///
  /// 用法：识别大图这类容易被动崩溃的流程，在关键节点各记一条。
  /// 如果 App 被系统 kill，日志里最后一条就是崩溃前的位置。
  static void note(String text) => _write('[note] $text');

  static void _write(String text) {
    final safeText = sanitize(text);
    lastError = safeText;
    final f = _file;
    if (f == null) return;
    try {
      final stamp = DateTime.now().toString().substring(0, 19);
      f.writeAsStringSync('\n===== $stamp =====\n$safeText\n',
          mode: FileMode.append, flush: true);
    } catch (_) {
      // 日志写不进去也不能影响主流程
    }
  }

  /// 日志超过 200KB 就清空，避免无限增长
  static Future<void> _trimIfTooBig() async {
    final f = _file;
    if (f == null || !await f.exists()) return;
    final len = await f.length();
    if (len > 200 * 1024) await f.delete();
  }

  static Future<String> read() async {
    final f = _file;
    if (f == null || !await f.exists()) return '';
    return sanitize(await f.readAsString());
  }

  static Future<void> clear() async {
    final f = _file;
    if (f != null && await f.exists()) await f.delete();
    lastError = null;
  }
}
