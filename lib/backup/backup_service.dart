import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'file_crypto.dart';

/// 备份/恢复过程中的可读错误
class BackupException implements Exception {
  final String message;
  BackupException(this.message);
  @override
  String toString() => message;
}

class BackupImportResult {
  final int recordCount;
  final int itemCount;
  final int imageCount;
  final bool wasEncrypted;
  BackupImportResult({
    required this.recordCount,
    required this.itemCount,
    required this.imageCount,
    required this.wasEncrypted,
  });
}

/// 备份与恢复。
///
/// 明文备份：一个 ZIP，里面是 data.json + images/ + 两个 CSV。
/// 加密备份：把 ZIP 整包用 AES-256-CBC 加密，存成 `.xbk`。
///
/// 为什么不用「ZIP 自带密码」：Flutter 的 archive 包不支持 AES ZIP 加密，
/// 硬做只能上老式 ZipCrypto（很弱且兼容性差）。整包加密更简单也更安全。
/// 传给后台 isolate 的打包参数。Archive 里全是纯字节数据，可安全跨 isolate。
class BackupService {
  final Database db;
  BackupService(this.db);

  static const _magic = 'XBK1';

  /// 随备份带走的用户偏好（bool/int）。刻意不含应用锁 PIN、生物识别、
  /// 上次检查更新/跳过版本/上次备份时间——这些是安全凭证或临时状态。
  static const _prefBoolKeys = [
    'perf_auto',
    'compress_images',
    'de_watermark',
    'privacy_mask',
    'hide_amounts',
    'floating_lock',
    'cloud_auto_backup',
  ];
  static const _prefIntKeys = [
    'color_up',
    'color_down',
    'theme_seed_index',
    // 0 means "use the preset". Including the keys in every new backup
    // prevents a custom color on the destination device from leaking into a
    // restore where the source device used a preset.
    'theme_custom_seed',
    'theme_custom_accent',
    'theme_mode',
    'lock_delay_seconds',
    'floating_lock_size',
    'floating_lock_edge',
    'current_employer_id',
    'cloud_auto_backup_day',
    'cloud_auto_backup_last_at',
    'cloud_auto_backup_last_try',
  ];

  // ------------------------------------------------------------ 导出

  /// 生成备份文件，返回文件绝对路径
  Future<String> export({
    required bool encrypted,
    String? password,
  }) async {
    if (encrypted && (password == null || password.length < 4)) {
      throw BackupException('加密备份的密码至少 4 位');
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'backups'));
    if (!await backupDir.exists()) await backupDir.create(recursive: true);

    final now = DateTime.now();
    final stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}';

    final outBytes = await buildBytes(encrypted: encrypted, password: password);
    final outPath = p.join(
      backupDir.path,
      encrypted ? 'xinji_$stamp.xbk' : 'xinji_$stamp.zip',
    );
    await File(outPath).writeAsBytes(outBytes);
    return outPath;
  }

  static const MethodChannel _channel = MethodChannel('xinji/app');

  /// 导出到公共 Download 目录（用户能在文件管理器里直接看到、删掉）。
  ///
  /// 流程：生成字节 → 写 cache 临时文件 → 原生用 MediaStore 复制到公共 Download。
  /// cache 副本留着供「发送到别处」分享用（cache 会被系统自动清理，不算私有备份堆积）；
  /// 私有 backups/ 目录不再新增文件。
  Future<DownloadExportResult> exportToDownloads({
    required bool encrypted,
    String? password,
  }) async {
    final generated = await buildFile(encrypted: encrypted, password: password);
    final stamp = _stamp(DateTime.now());
    final name = encrypted ? 'xinji_$stamp.xbk' : 'xinji_$stamp.zip';

    final tmpDir = await getTemporaryDirectory();
    final cacheFile = File(p.join(tmpDir.path, name));
    await File(generated).rename(cacheFile.path);
    final size = await cacheFile.length();

    try {
      final shown = await _channel.invokeMethod<String>('saveToDownloads', {
        'srcPath': cacheFile.path,
        'displayName': name,
      });
      return DownloadExportResult(
        shownPath: shown ?? 'Download/$name',
        sharePath: cacheFile.path,
        size: size,
      );
    } on PlatformException catch (e) {
      if (await cacheFile.exists()) {
        try {
          await cacheFile.delete();
        } catch (_) {}
      }
      throw BackupException('保存到下载目录失败：${e.message ?? e.code}');
    }
  }

  String _stamp(DateTime now) => '${now.year}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}_'
      '${now.hour.toString().padLeft(2, '0')}'
      '${now.minute.toString().padLeft(2, '0')}';

  /// 生成备份字节（不落地），供本地导出和云盘上传共用。
  Future<List<int>> buildBytes({
    required bool encrypted,
    String? password,
  }) async {
    if (encrypted && (password == null || password.length < 4)) {
      throw BackupException('加密备份的密码至少 4 位');
    }

    final path = await buildFile(encrypted: encrypted, password: password);
    try {
      return await File(path).readAsBytes();
    } finally {
      await File(path).delete();
    }
  }

  Future<String> buildFile(
      {required bool encrypted,
      String? password,
      void Function(String)? onStage}) async {
    if (encrypted && (password == null || password.length < 4))
      throw BackupException('加密备份的密码至少 4 位');
    onStage?.call('正在收集记录与附件');
    final data = await _collectData();
    final temporary = await getTemporaryDirectory();
    final output = p.join(temporary.path,
        'backup_${DateTime.now().microsecondsSinceEpoch}${encrypted ? '.xbk' : '.zip'}');
    onStage?.call('正在逐张打包图片与加密');
    await compute(_packFile, <String, dynamic>{
      'data': data,
      'itemsCsv': _buildItemsCsv(data),
      'summaryCsv': _buildSummaryCsv(data),
      'path': output,
      'password': encrypted ? password : null
    });
    onStage?.call('备份文件已准备');
    return output;
  }

  static Future<void> _packFile(Map<String, dynamic> args) async {
    final data = args['data'] as Map<String, dynamic>;
    final output = args['path'] as String;
    final password = args['password'] as String?;
    final zipPath = password == null ? output : '$output.zip';
    final encoder = ZipFileEncoder()..create(zipPath);
    try {
      void addText(String name, String text) {
        final bytes = utf8.encode(text);
        encoder.addArchiveFile(ArchiveFile(name, bytes.length, bytes));
      }

      addText('data.json', jsonEncode(data));
      addText('明细.csv', args['itemsCsv'] as String);
      addText('月度汇总.csv', args['summaryCsv'] as String);
      for (final image in data['images'] as List) {
        final file = File(image['_abs_path'] as String);
        if (!await file.exists()) throw BackupException('附件缺失，请检查记录图片后重试');
        await encoder.addFile(
            file, image['file_path'] as String, ZipFileEncoder.STORE);
      }
    } finally {
      await encoder.close();
    }
    if (password != null) {
      try {
        await BackupFileCrypto.transform(zipPath, output, password,
            encrypt: true);
      } finally {
        if (await File(zipPath).exists()) await File(zipPath).delete();
      }
    }
  }

  // ------------------------------------------------------------ 导入

  /// 文件是否是加密备份（读前 4 个字节的魔数）
  Future<bool> isEncryptedFile(String path) async {
    final f = File(path);
    if (!await f.exists()) return false;
    final raf = await f.open();
    try {
      final head = await raf.read(4);
      return utf8.decode(head, allowMalformed: true) == _magic;
    } finally {
      await raf.close();
    }
  }

  /// 从文件恢复备份。会**清空现有数据**，调用方必须先跟用户确认。
  Future<BackupImportResult> importFromFile(String path,
      {String? password}) async {
    final f = File(path);
    if (!await f.exists()) throw BackupException('找不到备份文件');
    final encrypted = await isEncryptedFile(path);
    String unpackPath = path;
    InputFileStream? input;
    try {
      if (encrypted) {
        if (password == null || password.isEmpty)
          throw BackupException('这是加密备份，需要输入密码');
        unpackPath = p.join((await getTemporaryDirectory()).path,
            'restore_${DateTime.now().microsecondsSinceEpoch}.zip');
        try {
          await compute(_decryptFile, [path, unpackPath, password]);
        } catch (_) {
          throw BackupException('密码不对，或文件已损坏');
        }
      }
      input = InputFileStream(unpackPath);
      final archive = ZipDecoder().decodeBuffer(input);
      // Validate one file at a time before replacing the database, releasing bytes.
      for (final file in archive.files.where((f) => f.isFile)) {
        final content = _archiveBytes(file.content);
        if (file.crc32 != null && getCrc32(content) != file.crc32)
          throw BackupException('备份校验失败，当前数据未修改');
        file.clear();
      }
      await input.close();
      input = InputFileStream(unpackPath);
      return await _restoreArchive(ZipDecoder().decodeBuffer(input), encrypted);
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException('备份恢复失败：$e');
    } finally {
      await input?.close();
      if (encrypted && unpackPath != path && await File(unpackPath).exists())
        await File(unpackPath).delete();
    }
  }

  static Future<void> _decryptFile(List<String> paths) =>
      BackupFileCrypto.transform(paths[0], paths[1], paths[2], encrypt: false);

  Future<BackupImportResult> restoreBytes(List<int> rawBytes,
      {String? password}) async {
    final temp = File(p.join((await getTemporaryDirectory()).path,
        'restore_${DateTime.now().microsecondsSinceEpoch}.xbk'));
    try {
      await temp.writeAsBytes(rawBytes);
      return await importFromFile(temp.path, password: password);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<BackupImportResult> _restoreArchive(
      Archive archive, bool wasEncrypted) async {
    final dataFile = archive.findFile('data.json');
    if (dataFile == null) throw BackupException('备份里缺少 data.json，可能不是薪迹的备份');

    final List<int> jsonBytes = _archiveBytes(dataFile.content);
    final Map<String, dynamic> data =
        jsonDecode(utf8.decode(jsonBytes)) as Map<String, dynamic>;

    if (data['app'] != 'xinji' ||
        data['records'] is! List ||
        data['items'] is! List ||
        data['images'] is! List) {
      throw BackupException('备份数据结构不完整，当前数据未修改');
    }
    for (final image in data['images'] as List) {
      if (image is! Map ||
          image['file_path'] is! String ||
          archive.findFile(image['file_path'] as String) == null) {
        throw BackupException('备份缺少附件，当前数据未修改');
      }
    }

    // 图片先解压到私有目录，再回填绝对路径
    final docsDir = await getApplicationDocumentsDirectory();
    final slipDir = Directory(p.join(docsDir.path, 'slips'));
    if (!await slipDir.exists()) await slipDir.create(recursive: true);

    final restamp = DateTime.now().microsecondsSinceEpoch;
    final pathMap = <String, String>{};
    final createdImagePaths = <String>[];
    final oldImagePaths = (await db.query('pay_image', columns: ['file_path']))
        .map((row) => row['file_path'] as String?)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toSet();

    final records =
        (data['records'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final items = (data['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final images =
        (data['images'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final templates =
        (data['templates'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    // v2 备份才有这两块，老备份读出来是 null，走空列表即可
    final infos = (data['infos'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final salaryTemplates =
        (data['salary_templates'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final templateFields =
        (data['template_fields'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    // v3 备份才有雇主；老备份读出来是 null
    final employers =
        (data['employers'] as List?)?.cast<Map<String, dynamic>>() ?? [];

    try {
      for (final file in archive.files) {
        if (!file.isFile) continue;
        if (!file.name.startsWith('images/')) continue;
        final imgBytes = _archiveBytes(file.content);
        final baseName = p.basename(file.name);
        final newAbs = p.join(slipDir.path, 'r${restamp}_$baseName');
        await File(newAbs).writeAsBytes(imgBytes);
        createdImagePaths.add(newAbs);
        pathMap[file.name] = newAbs;
        file.clear();
      }

      await db.transaction((txn) async {
        // 全量替换：先清空，再按原 id 插回，保证外键关系不变
        await txn.delete('record_info');
        await txn.delete('pay_item');
        await txn.delete('pay_image');
        await txn.delete('pay_record');
        await txn.delete('item_template');
        await txn.delete('employer');

        for (final e in employers) {
          await txn.insert(
              'employer',
              _sanitize(e, const {
                'id',
                'name',
                'start_year',
                'start_month',
                'end_year',
                'end_month',
                'sort_order',
                'created_at',
              }));
        }

        // 老备份没有雇主信息：补一家并把记录全挂上去，
        // 否则恢复完所有记录都会因为没有 employer_id 而在首页"消失"
        int? fallbackEmployerId;
        if (employers.isEmpty) {
          fallbackEmployerId = await txn.insert('employer', {
            'name': '我的公司',
            'sort_order': 0,
            'created_at': DateTime.now().millisecondsSinceEpoch,
          });
        }
        final employerRows = await txn.query('employer',
            columns: ['id'], orderBy: 'id ASC', limit: 1);
        final int? anyEmployerId =
            employerRows.isEmpty ? null : employerRows.first['id'] as int;

        for (final r in records) {
          final m = _sanitize(r, const {
            'id',
            'employer_id',
            'period_year',
            'period_month',
            'record_type',
            'record_label',
            'gross_cents',
            'deduction_cents',
            'net_cents',
            'extra',
            'created_at',
            'updated_at',
            'imported_at',
            'source',
          });
          if (m['employer_id'] == null) {
            m['employer_id'] = fallbackEmployerId ?? anyEmployerId;
          }
          await txn.insert('pay_record', m);
        }

        for (final it in items) {
          await txn.insert(
              'pay_item',
              _sanitize(it, const {
                'id',
                'record_id',
                'name',
                'category',
                'value_type',
                'amount_cents',
                'coefficient',
                'sort_order',
                'source_image_id',
              }));
        }

        for (final im in images) {
          final rel = im['file_path'] as String? ?? '';
          final newPath = pathMap[rel] ?? '';
          final m = _sanitize(im, const {
            'id',
            'record_id',
            'file_path',
            'sort_order',
            'ocr_text',
            'created_at',
          });
          m['file_path'] = newPath;
          await txn.insert('pay_image', m);
        }

        for (final t in templates) {
          await txn.insert(
              'item_template',
              _sanitize(t, const {
                'id',
                'name',
                'category',
                'aliases',
                'value_type',
                'sort_order',
                'enabled',
              }));
        }

        for (final info in infos) {
          await txn.insert(
              'record_info',
              _sanitize(info, const {
                'id',
                'record_id',
                'name',
                'value',
                'sort_order',
              }));
        }

        // 发薪模板：只有新备份才带，老备份不覆盖用户现有模板
        if (salaryTemplates.isNotEmpty) {
          await txn.delete('template_field');
          await txn.delete('salary_template');
          for (final st in salaryTemplates) {
            await txn.insert(
                'salary_template',
                _sanitize(st, const {
                  'id',
                  'employer_id',
                  'name',
                  'applies_to',
                  'is_active',
                  'created_at',
                  'updated_at',
                }));
          }
          for (final tf in templateFields) {
            await txn.insert(
                'template_field',
                _sanitize(tf, const {
                  'id',
                  'template_id',
                  'name',
                  'category',
                  'value_type',
                  'sort_order',
                }));
          }

          // 老备份里的模板：employer_id 为 NULL，或指向已被重建的旧雇主 id
          // （恢复时 employer 表按备份重建/补了"我的公司"，旧 id 已不存在），
          // 都要挂到第一家，否则按雇主取模板全部落空，录入页突然不预填。
          final firstEmp = await txn.query('employer',
              columns: ['id'], orderBy: 'id ASC', limit: 1);
          if (firstEmp.isNotEmpty) {
            final firstId = firstEmp.first['id'];
            await txn.update(
              'salary_template',
              {'employer_id': firstId},
              where:
                  'employer_id IS NULL OR employer_id NOT IN (SELECT id FROM employer)',
            );
          }
        }
      });
    } catch (_) {
      // The database transaction rolls back, so remove the staged files too.
      // Otherwise a failed restore would leave unreferenced salary images in
      // the private archive directory.
      for (final path in createdImagePaths) {
        final file = File(path);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
      rethrow;
    }

    await _removeSupersededImages(oldImagePaths);

    // 恢复用户偏好（老备份没有 prefs 节点，跳过即可）
    await _restorePrefs(data['prefs']);

    return BackupImportResult(
      recordCount: records.length,
      itemCount: items.length,
      imageCount: images.length,
      wasEncrypted: wasEncrypted,
    );
  }

  /// 把备份里的偏好写回 SharedPreferences。只认白名单 key 且类型匹配，
  /// 避免坏备份把设置写成乱七八糟的值。
  Future<void> _restorePrefs(dynamic raw) async {
    if (raw is! Map) return;
    final sp = await SharedPreferences.getInstance();
    for (final k in _prefBoolKeys) {
      final v = raw[k];
      if (v is bool) await sp.setBool(k, v);
    }
    for (final k in _prefIntKeys) {
      final v = raw[k];
      if (v is! int) continue;
      if ((k == 'theme_custom_seed' || k == 'theme_custom_accent') && v == 0) {
        await sp.remove(k);
      } else {
        await sp.setInt(k, v);
      }
    }
  }

  /// Remove only attachments that were referenced by the pre-restore database
  /// and are no longer referenced after a successful restore. Other files in
  /// the private directory may be useful imports, so leave them untouched.
  Future<void> _removeSupersededImages(Set<String> oldImagePaths) async {
    if (oldImagePaths.isEmpty) return;
    try {
      final rows = await db.query('pay_image', columns: ['file_path']);
      final referenced = rows
          .map((row) => row['file_path'] as String?)
          .whereType<String>()
          .map((path) => p.normalize(path))
          .toSet();
      for (final path in oldImagePaths) {
        final normalized = p.normalize(path);
        if (referenced.contains(normalized)) continue;
        final file = File(path);
        if (!await file.exists()) continue;
        try {
          await file.delete();
        } catch (_) {}
      }
    } catch (_) {
      // Cleanup is best effort and must not make a successful restore fail.
    }
  }

  /// 只保留白名单里的字段，避免备份文件里多了列导致插入失败
  Map<String, Object?> _sanitize(
      Map<String, dynamic> raw, Set<String> allowed) {
    final out = <String, Object?>{};
    raw.forEach((k, v) {
      if (!allowed.contains(k)) return;
      out[k] = v is num ? v : (v is String || v == null ? v : v.toString());
    });
    return out;
  }

  // ------------------------------------------------------------ 数据收集

  Future<Map<String, dynamic>> _collectData() async {
    return db.transaction((txn) async {
      // Keep every database section in one consistent read snapshot.
      final records = await txn.query('pay_record');
      final items = await txn.query('pay_item');
      final imageRows = await txn.query('pay_image');
      final templates = await txn.query('item_template');
      final infos = await txn.query('record_info');
      final salaryTemplates = await txn.query('salary_template');
      final templateFields = await txn.query('template_field');
      final employers = await txn.query('employer');
      final prefs = await _collectPrefs();

      final images = <Map<String, dynamic>>[];
      for (final row in imageRows) {
        final abs = row['file_path'] as String? ?? '';
        if (abs.isEmpty) continue;
        final baseName = p.basename(abs);
        final imageId = row['id'] ?? images.length;
        final m = Map<String, dynamic>.from(row);
        m['_abs_path'] = abs;
        // Include a stable database id so equal source filenames remain unique.
        m['file_path'] = 'images/i${imageId}_$baseName';
        images.add(m);
      }

      return {
        'app': 'xinji',
        'version': 4,
        'exported_at': DateTime.now().toIso8601String(),
        'records': records.map((e) => Map<String, dynamic>.from(e)).toList(),
        'items': items.map((e) => Map<String, dynamic>.from(e)).toList(),
        'images': images,
        'templates':
            templates.map((e) => Map<String, dynamic>.from(e)).toList(),
        'infos': infos.map((e) => Map<String, dynamic>.from(e)).toList(),
        'salary_templates':
            salaryTemplates.map((e) => Map<String, dynamic>.from(e)).toList(),
        'template_fields':
            templateFields.map((e) => Map<String, dynamic>.from(e)).toList(),
        'employers':
            employers.map((e) => Map<String, dynamic>.from(e)).toList(),
        'prefs': prefs,
      };
    });
  }

  /// 读取要随备份带走的偏好。没设过的 key 不写，恢复时保持默认值。
  Future<Map<String, dynamic>> _collectPrefs() async {
    final sp = await SharedPreferences.getInstance();
    final out = <String, dynamic>{};
    for (final k in _prefBoolKeys) {
      final v = sp.getBool(k);
      if (v != null) out[k] = v;
    }
    for (final k in _prefIntKeys) {
      final v = sp.getInt(k);
      if (v != null) {
        out[k] = v;
      } else if (k == 'theme_custom_seed' || k == 'theme_custom_accent') {
        // Explicitly record the absence of a custom color. Otherwise restoring
        // a preset backup onto a device that had custom colors would retain the
        // destination's old overrides.
        out[k] = 0;
      }
    }
    return out;
  }

  // ------------------------------------------------------------ CSV

  /// 明细表：一行一个明细项，Excel 里可以直接透视
  String _buildItemsCsv(Map<String, dynamic> data) {
    final records = (data['records'] as List).cast<Map<String, dynamic>>();
    final items = (data['items'] as List).cast<Map<String, dynamic>>();

    final recordInfo = <int, Map<String, dynamic>>{};
    for (final r in records) {
      recordInfo[r['id'] as int] = r;
    }

    final buf = StringBuffer();
    // BOM：不加这 3 个字节，Excel 打开中文会乱码
    buf.write('\uFEFF');
    final employerName = <int, String>{};
    for (final e in ((data['employers'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()) {
      employerName[e['id'] as int] = (e['name'] as String?) ?? '';
    }

    buf.writeln('年份,月份,雇主,记录类型,记录说明,项目,分类,金额,系数');

    for (final it in items) {
      final rec = recordInfo[it['record_id'] as int?];
      if (rec == null) continue;
      final type = rec['record_type'] == 'monthly' ? '月度工资' : '其他收入';
      final label = (rec['record_label'] as String?) ?? '';
      final cents = (it['amount_cents'] as int?) ?? 0;
      final coef = it['coefficient'];
      final value = coef != null ? '' : _plain(cents);
      buf.writeln([
        rec['period_year'],
        rec['period_month'],
        _csv(employerName[rec['employer_id'] as int?] ?? ''),
        type,
        _csv(label),
        _csv((it['name'] as String?) ?? ''),
        it['category'] == 'income' ? '收入' : '扣款',
        value,
        coef ?? '',
      ].join(','));
    }
    return buf.toString();
  }

  /// 月度汇总表：一月一行（同月多笔已合并）
  String _buildSummaryCsv(Map<String, dynamic> data) {
    final records = (data['records'] as List).cast<Map<String, dynamic>>();

    final buf = StringBuffer();
    buf.write('\uFEFF');
    final employerName = <int, String>{};
    for (final e in ((data['employers'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()) {
      employerName[e['id'] as int] = (e['name'] as String?) ?? '';
    }

    buf.writeln('年份,月份,雇主,记录类型,记录说明,应发合计,代扣合计,实发,录入笔数');

    // 分组键必须带上雇主：两家公司在同一个月各发一次工资，
    // 不带雇主就会被合并成一行，金额凭空翻倍
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final r in records) {
      final key = '${r['employer_id']}-${r['period_year']}-'
          '${r['period_month']}-${r['record_type']}';
      grouped.putIfAbsent(key, () => []).add(r);
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        final pa = a.split('-');
        final pb = b.split('-');
        // key = 雇主-年-月-类型
        final y = int.parse(pb[pb.length - 3]) - int.parse(pa[pa.length - 3]);
        if (y != 0) return y;
        return int.parse(pb[pb.length - 2]) - int.parse(pa[pa.length - 2]);
      });

    for (final k in keys) {
      final list = grouped[k]!;
      final first = list.first;
      final gross =
          list.fold<int>(0, (s, e) => s + ((e['gross_cents'] as int?) ?? 0));
      final ded = list.fold<int>(
          0, (s, e) => s + ((e['deduction_cents'] as int?) ?? 0));
      final net =
          list.fold<int>(0, (s, e) => s + ((e['net_cents'] as int?) ?? 0));
      buf.writeln([
        first['period_year'],
        first['period_month'],
        _csv(employerName[first['employer_id'] as int?] ?? ''),
        first['record_type'] == 'monthly' ? '月度工资' : '其他收入',
        _csv((first['record_label'] as String?) ?? ''),
        _plain(gross),
        _plain(ded),
        _plain(net),
        list.length,
      ].join(','));
    }
    return buf.toString();
  }

  String _plain(int cents) {
    final neg = cents < 0;
    final a = cents.abs();
    return '${neg ? '-' : ''}${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
  }

  String _csv(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }
}

/// 导出到 Download 的结果
class DownloadExportResult {
  /// 展示给用户看的路径，如 "Download/xinji_20261119_0930.xbk"
  final String shownPath;

  /// cache 里的绝对路径，供「发送到别处」分享用
  final String sharePath;
  final int size;
  DownloadExportResult({
    required this.shownPath,
    required this.sharePath,
    required this.size,
  });
}

/// 把 `ArchiveFile.content` 统一转成字节数组。
///
/// 为什么需要这个函数：archive 3.x 的 `content` 是 dynamic 类型——
/// 我们自己 new 出来的文件是 List<int>，而从 ZIP 里解出来的文件是
/// `InputStream`（懒加载，读到哪算哪）。
///
/// 注意：`InputStream` 提供的转换方法是 `toUint8List()`，
/// 不是 `toUint8Array()`——后者在这个版本里根本不存在，写了会编译失败。
List<int> _archiveBytes(dynamic content) {
  if (content is List<int>) return content;
  if (content is InputStream) return content.toUint8List();
  throw BackupException('备份文件内容无法解析');
}
