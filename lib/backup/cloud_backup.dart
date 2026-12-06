import 'dart:convert';
import 'dart:io';
import 'package:xml/xml.dart';
import 'package:crypto/crypto.dart';

import 'package:shared_preferences/shared_preferences.dart';

// 简单的可逆混淆：不是强加密，只是避免明文躺在 SharedPreferences 里被一眼看到。
// 真正的加密在 .xbk 本身（AES-256），这里保护的是网盘/备份密码。
String obfuscateText(String s) => base64.encode(
      utf8.encode(s).map((b) => (b ^ 0x5A) & 0xFF).toList(),
    );

String deobfuscateText(String s) => utf8.decode(
      base64.decode(s).map((b) => (b ^ 0x5A) & 0xFF).toList(),
    );

/// 云盘备份的「备份加密密码」。
///
/// 这个密码通常是网盘随机生成的，记不住也不该记 —— 存在本机、
/// 下次进页面自动带出即可（本机已经有应用锁保护）。
/// 换手机时仍然要用同一个密码才能解开云端的 .xbk。
class CloudBackupSecrets {
  static const _kCrypt = 'cloud_backup_crypt_obf';

  static Future<String> loadCryptPassword() async {
    final sp = await SharedPreferences.getInstance();
    final obf = sp.getString(_kCrypt) ?? '';
    if (obf.isEmpty) return '';
    try {
      return deobfuscateText(obf);
    } catch (_) {
      return '';
    }
  }

  static Future<void> saveCryptPassword(String password) async {
    final sp = await SharedPreferences.getInstance();
    if (password.isEmpty) {
      await sp.remove(_kCrypt);
      return;
    }
    await sp.setString(_kCrypt, obfuscateText(password));
  }

  static Future<void> clearCryptPassword() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kCrypt);
  }
}

/// 云盘备份提供方。当前只有 WebDAV 实现；接口留着以后接百度/坚果云 SDK。
abstract class CloudBackupProvider {
  Future<void> upload(String remoteName, List<int> bytes);
  Future<List<int>> download(String remoteName);
  Future<bool> exists(String remoteName);
  Future<void> delete(String remoteName);
}

/// WebDAV 配置（用户填的服务器/账号/密码）。密码只存本地，且做混淆，不明文落盘。
class WebDavConfig {
  static const _kUrl = 'webdav_url';
  static const _kUser = 'webdav_user';
  static const _kPass = 'webdav_pass_obf';

  final String url;
  final String user;
  final String password;

  const WebDavConfig(
      {required this.url, required this.user, required this.password});

  bool get isValid =>
      url.trim().isNotEmpty && user.trim().isNotEmpty && password.isNotEmpty;

  static Future<WebDavConfig?> load() async {
    final sp = await SharedPreferences.getInstance();
    final url = sp.getString(_kUrl) ?? '';
    final user = sp.getString(_kUser) ?? '';
    final obf = sp.getString(_kPass) ?? '';
    var pass = '';
    if (obf.isNotEmpty) {
      try {
        pass = deobfuscateText(obf);
      } catch (_) {
        pass = '';
      }
    }
    if (url.isEmpty) return null;
    return WebDavConfig(url: url, user: user, password: pass);
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kUrl, url.trim());
    await sp.setString(_kUser, user.trim());
    await sp.setString(_kPass, obfuscateText(password));
  }

  /// 只忘掉密码，保留服务器地址和账号（下次进页面仍是配好的状态）
  static Future<void> forgetPassword() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kPass);
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kUrl);
    await sp.remove(_kUser);
    await sp.remove(_kPass);
  }
}

class WebDavException implements Exception {
  final String message;
  WebDavException(this.message);
  @override
  String toString() => message;
}

/// 标准 WebDAV 客户端：MKCOL/PROPFIND/PUT/GET/DELETE，Basic Auth。
/// 坚果云 / 群晖 / Nextcloud 都吃这一套。
class WebDavClient implements CloudBackupProvider {
  final WebDavConfig config;
  WebDavClient(this.config) {
    if (!config.isValid) throw WebDavException('WebDAV 配置不完整');
  }

  String get _auth =>
      'Basic ${base64.encode(utf8.encode('${config.user}:${config.password}'))}';

  /// 验证备份真正需要的写入、读取、删除能力，不触碰正式备份。
  Future<void> testConnection() async {
    final probeName =
        '.xinji_probe_${DateTime.now().microsecondsSinceEpoch}.tmp';
    final probe = utf8.encode('xinji-webdav-connection-test');
    var uploaded = false;
    try {
      await upload(probeName, probe);
      uploaded = true;
      final downloaded = await download(probeName);
      if (base64.encode(downloaded) != base64.encode(probe)) {
        throw WebDavException('测试文件读取内容不一致，请检查服务器配置');
      }
      await delete(probeName);
      uploaded = false;
    } finally {
      if (uploaded) {
        // 尽力清理测试文件；清理失败不能覆盖真正的测试错误。
        try {
          await delete(probeName);
        } catch (_) {}
      }
    }
  }

  WebDavException _statusError(String action, int status) {
    if (status == 401) return WebDavException('云盘账号或密码错误（HTTP 401）');
    if (status == 403) return WebDavException('云盘拒绝访问，请检查目录和读写权限（HTTP 403）');
    if (status == 404 || status == 409) {
      return WebDavException('云盘目录不存在或地址不正确（HTTP $status）');
    }
    return WebDavException('$action失败（HTTP $status）');
  }

  /// 把用户填的根地址和远程文件名拼成完整 URL，并规范化斜杠。
  Uri _uri(String remoteName) {
    var base = config.url.trim();
    while (base.endsWith('/')) base = base.substring(0, base.length - 1);
    final name =
        remoteName.startsWith('/') ? remoteName.substring(1) : remoteName;
    return Uri.parse('$base/').resolveUri(Uri(pathSegments: [name]));
  }

  Future<void> _ensureRoot() async {
    final base = config.url.trim();
    final uri = Uri.parse(base.endsWith('/') ? base : '$base/');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .openUrl('MKCOL', uri)
          .timeout(const Duration(seconds: 12));
      req.headers.set('Authorization', _auth);
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      // 200/201=建好，405=已存在，都算成功
      if (resp.statusCode != 200 &&
          resp.statusCode != 201 &&
          resp.statusCode != 405) {
        throw _statusError('创建云盘目录', resp.statusCode);
      }
    } on WebDavException {
      rethrow;
    } on SocketException {
      throw WebDavException('连不上 WebDAV 服务器，检查地址和网络');
    } catch (e) {
      throw WebDavException('WebDAV 连接失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 上传阶段的硬上限。三年数据加密后可能十几 MB，慢网/移动网络下 30s 远远不够 ——
  /// 这是原来"三年数据必超时"的直接原因。放宽到 5 分钟；真正断网由
  /// [HttpClient.connectionTimeout] 和 [SocketException] 兜底，不会无限等。
  static const _uploadTimeout = Duration(minutes: 5);

  /// 全量上传：直接 PUT 覆盖云端正式文件。
  ///
  /// 曾经用「先 PUT 到 .tmp，再 MOVE + Overwrite=T 覆盖」做原子替换，
  /// 但 MOVE 是 WebDAV **可选**方法，坚果云/群晖等对「目标已存在」的 MOVE
  /// 常回 409 Conflict —— 表现就是每次重新备份都报「替换失败 HTTP 409」。
  /// 云端只留一份、每次全量覆盖本就是预期语义，直接用 PUT（幂等、所有
  /// WebDAV 服务器都支持）最简单可靠，也顺带少了两次请求、更快。
  ///
  /// 代价：极端情况下传一半断网，云端那份会不完整；但本地数据不受影响，
  /// 恢复时 decrypt/unzip 会明确报「文件损坏」，不会静默用坏数据。
  @override
  Future<void> upload(String remoteName, List<int> bytes) async {
    await _ensureRoot();
    final target = _uri(remoteName);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final put = await client
          .openUrl('PUT', target)
          .timeout(const Duration(seconds: 30));
      put.headers.set('Authorization', _auth);
      put.headers.set('Content-Type', 'application/octet-stream');
      put.contentLength = bytes.length;
      // 分块写入 + flush：让 socket 持续有数据流动，既给底层发送留出时间，
      // 也避免一次性把整包压进 buffer。每块 256KB，失败由外层统一转成 WebDavException。
      const chunk = 256 * 1024;
      for (var i = 0; i < bytes.length; i += chunk) {
        final end = (i + chunk < bytes.length) ? i + chunk : bytes.length;
        put.add(bytes.sublist(i, end));
        await put.flush();
      }
      final putResp = await put.close().timeout(_uploadTimeout);
      await putResp.drain<void>();
      // 覆盖已存在资源：200=OK / 201=Created / 204=No Content，都算成功
      if (putResp.statusCode != 200 &&
          putResp.statusCode != 201 &&
          putResp.statusCode != 204) {
        throw _statusError('上传', putResp.statusCode);
      }
    } on WebDavException {
      rethrow;
    } on SocketException {
      throw WebDavException('连不上 WebDAV 服务器');
    } catch (e) {
      throw WebDavException('上传失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<List<int>> download(String remoteName) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client
          .getUrl(_uri(remoteName))
          .timeout(const Duration(seconds: 20));
      req.headers.set('Authorization', _auth);
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode == 404) throw WebDavException('云端还没有备份');
      if (resp.statusCode != 200) throw _statusError('下载', resp.statusCode);
      return await resp.expand((chunk) => chunk).toList();
    } on WebDavException {
      rethrow;
    } on SocketException {
      throw WebDavException('连不上 WebDAV 服务器');
    } catch (e) {
      throw WebDavException('下载失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<bool> exists(String remoteName) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .openUrl('PROPFIND', _uri(remoteName))
          .timeout(const Duration(seconds: 12));
      req.headers.set('Authorization', _auth);
      req.headers.set('Depth', '0');
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      if (resp.statusCode == 404) return false;
      if (resp.statusCode == 207 || resp.statusCode == 200) return true;
      throw _statusError('查询备份', resp.statusCode);
    } on WebDavException {
      rethrow;
    } on SocketException {
      throw WebDavException('连不上 WebDAV 服务器，检查地址和网络');
    } catch (e) {
      throw WebDavException('查询备份失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  Future<List<RemoteBackup>> listBackups() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client
          .openUrl('PROPFIND', _uri(''))
          .timeout(const Duration(seconds: 20));
      req.headers.set('Authorization', _auth);
      req.headers.set('Depth', '1');
      req.headers.contentType =
          ContentType('application', 'xml', charset: 'utf-8');
      req.write(
          '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/><d:getlastmodified/><d:resourcetype/></d:prop></d:propfind>');
      final response = await req.close().timeout(const Duration(seconds: 30));
      if (response.statusCode == 404) {
        await response.drain<void>();
        return [];
      }
      if (response.statusCode != 207) {
        await response.drain<void>();
        throw _statusError('列出备份', response.statusCode);
      }
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 30));
      return parseBackupListing(text);
    } on WebDavException {
      rethrow;
    } catch (e) {
      throw WebDavException('读取备份列表失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> uploadFile(String name, File file,
      {void Function(int, int)? onProgress}) async {
    await _ensureRoot();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client
          .openUrl('PUT', _uri(name))
          .timeout(const Duration(seconds: 30));
      request.headers.set('Authorization', _auth);
      request.headers.contentType = ContentType.binary;
      final total = await file.length();
      request.contentLength = total;
      var sent = 0;
      await request
          .addStream(file.openRead().map((chunk) {
            sent += chunk.length;
            onProgress?.call(sent, total);
            return chunk;
          }))
          .timeout(_uploadTimeout);
      final response = await request.close().timeout(_uploadTimeout);
      await response.drain<void>();
      if (response.statusCode < 200 || response.statusCode >= 300)
        throw _statusError('上传备份', response.statusCode);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> downloadFile(String name, File file,
      {void Function(int, int)? onProgress}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    IOSink? sink;
    try {
      final request =
          await client.getUrl(_uri(name)).timeout(const Duration(seconds: 30));
      request.headers.set('Authorization', _auth);
      final response = await request.close().timeout(_uploadTimeout);
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw _statusError('下载备份', response.statusCode);
      }
      sink = file.openWrite();
      var received = 0;
      await sink
          .addStream(response.timeout(const Duration(seconds: 60)).map((chunk) {
        received += chunk.length;
        onProgress?.call(received, response.contentLength);
        return chunk;
      }));
      await sink.flush();
      if (response.contentLength >= 0 && received != response.contentLength)
        throw WebDavException('备份下载不完整，请重试');
    } finally {
      await sink?.close();
      client.close(force: true);
    }
  }

  // Only completed versions have a checksum marker. Partial uploads stay hidden.
  Future<String> uploadVersion(File file,
      {required bool automatic,
      required int records,
      required int images,
      void Function(int, int)? onProgress}) async {
    final name =
        'xinji_${DateTime.now().toUtc().microsecondsSinceEpoch}_${automatic ? 'auto' : 'manual'}_r${records}_i$images.xbk';
    final digest = (await sha256.bind(file.openRead()).first).toString();
    await uploadFile(name, file, onProgress: onProgress);
    await upload('$name.complete', utf8.encode(digest));
    // Cleanup is opt-in, follows a successful commit, and never removes legacy data.
    try {
      final prefs = await SharedPreferences.getInstance();
      final keep = prefs.getInt('cloud_keep_versions') ?? 0;
      if (keep > 0) {
        final backups = (await listBackups())
            .where((e) => e.name != kCloudBackupName)
            .toList();
        for (final old in backups.skip(keep)) {
          await delete(old.name);
          await delete('${old.name}.complete');
        }
      }
    } catch (_) {/* A retention failure must not invalidate the new backup. */}
    return name;
  }

  Future<void> verifyDownload(String name, File file) async {
    if (name == kCloudBackupName) return;
    final expected = utf8.decode(await download('$name.complete')).trim();
    if (expected != (await sha256.bind(file.openRead()).first).toString())
      throw WebDavException('备份完整性检查失败，请重新下载');
  }

  @override
  Future<void> delete(String remoteName) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .openUrl('DELETE', _uri(remoteName))
          .timeout(const Duration(seconds: 12));
      req.headers.set('Authorization', _auth);
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      if (resp.statusCode != 200 && resp.statusCode != 204) {
        throw _statusError('删除', resp.statusCode);
      }
    } on WebDavException {
      rethrow;
    } catch (e) {
      throw WebDavException('删除失败：$e');
    } finally {
      client.close(force: true);
    }
  }
}

/// 云端固定文件名：永远只留最新一份（每次 PUT 同名直接覆盖）。
const String kCloudBackupName = 'xinji_backup.xbk';
const String kCloudBackupLastUploadedAt = 'cloud_backup_last_uploaded_at';

class RemoteBackup {
  final String name;
  final int size;
  final DateTime? modified;
  const RemoteBackup(this.name, this.size, this.modified);
  String get summary {
    final match = RegExp(r'_r(\d+)_i(\d+)').firstMatch(name);
    return name == kCloudBackupName
        ? '旧版备份'
        : '${name.contains('_auto_') ? '自动' : '手动'}备份${match == null ? '' : ' · ${match[1]} 笔 · ${match[2]} 张图'}';
  }
}

List<RemoteBackup> parseBackupListing(String text) {
  final xml = XmlDocument.parse(text);
  final entries = <String, RemoteBackup>{};
  for (final response in xml.descendants
      .whereType<XmlElement>()
      .where((e) => e.name.local == 'response')) {
    String? field(String key) => response.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == key)
        .firstOrNull
        ?.innerText;
    final href = field('href');
    if (href == null) continue;
    final uri = Uri.tryParse(href);
    if (uri == null || uri.pathSegments.isEmpty || uri.path.endsWith('/'))
      continue;
    final name = uri.pathSegments.last;
    if (name.contains('/') || name.contains('\\') || !name.startsWith('xinji_'))
      continue;
    if (response.descendants
        .whereType<XmlElement>()
        .any((e) => e.name.local == 'collection')) continue;
    DateTime? modified;
    try {
      final value = field('getlastmodified');
      if (value != null) modified = HttpDate.parse(value);
    } catch (_) {}
    entries[name] = RemoteBackup(
        name, int.tryParse(field('getcontentlength') ?? '') ?? 0, modified);
  }
  final backups = entries.values
      .where((e) =>
          e.name.endsWith('.xbk') &&
          (e.name == kCloudBackupName ||
              entries.containsKey('${e.name}.complete')))
      .toList();
  backups.sort((a, b) => b.name.compareTo(a.name));
  return backups;
}
