import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:xinji/backup/backup_service.dart';

class MemoryExecutor implements DatabaseExecutor {
  Map<String, List<Map<String, Object?>>> tables = {};
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final table = invocation.positionalArguments.first as String;
    if (invocation.memberName == #query)
      return Future<List<Map<String, Object?>>>.value(
          List.from(tables[table] ?? []));
    if (invocation.memberName == #delete) {
      tables[table] = [];
      return Future<int>.value(1);
    }
    if (invocation.memberName == #update) return Future<int>.value(1);
    if (invocation.memberName == #insert) {
      final row =
          Map<String, Object?>.from(invocation.positionalArguments[1] as Map);
      final rows = tables.putIfAbsent(table, () => []);
      row['id'] ??= rows.length + 1;
      rows.add(row);
      return Future<int>.value(row['id'] as int);
    }
    return super.noSuchMethod(invocation);
  }
}

class MemoryTransaction extends MemoryExecutor implements Transaction {}

class MemoryDatabase extends MemoryExecutor implements Database {
  int transactions = 0;
  @override
  Future<T> transaction<T>(Future<T> Function(Transaction) action,
      {bool? exclusive}) async {
    final txn = MemoryTransaction()
      ..tables = {
        for (final entry in tables.entries)
          entry.key: [for (final row in entry.value) Map.from(row)]
      };
    final result = await action(txn);
    tables = txn.tables;
    transactions++;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('xinji_backup_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path);
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await dir.delete(recursive: true);
  });
  test('文件备份往返保留附件、明细与来源，错误密码不触碰当前数据', () async {
    final image = File('${dir.path}/original.jpg');
    await image.writeAsBytes([1, 2, 3, 4]);
    final db = MemoryDatabase()
      ..tables = {
        'employer': [
          {'id': 1, 'name': '公司'}
        ],
        'pay_record': [
          {
            'id': 1,
            'employer_id': 1,
            'period_year': 2026,
            'period_month': 12,
            'record_type': 'monthly',
            'gross_cents': 100,
            'deduction_cents': 0,
            'net_cents': 100,
            'extra': jsonEncode({
              'item_sources': [
                {
                  'image': 0,
                  'box': [.1, .2, .3, .4]
                }
              ],
              'field_sources': {
                '应发合计': {'image': 0}
              }
            })
          }
        ],
        'pay_item': [
          {
            'id': 1,
            'record_id': 1,
            'name': '工资',
            'category': 'income',
            'value_type': 'amount',
            'amount_cents': 100
          }
        ],
        'pay_image': [
          {'id': 1, 'record_id': 1, 'file_path': image.path, 'sort_order': 0}
        ],
      };
    final backup = await BackupService(db)
        .buildFile(encrypted: true, password: 'test-password');
    final target = MemoryDatabase()
      ..tables = {
        'pay_record': [
          {'id': 99}
        ]
      };
    await expectLater(
        BackupService(target).importFromFile(backup, password: 'wrong'),
        throwsA(isA<BackupException>()));
    expect(target.transactions, 0);
    expect(target.tables['pay_record']!.single['id'], 99);
    final result = await BackupService(target)
        .importFromFile(backup, password: 'test-password');
    expect(result.imageCount, 1);
    expect(result.recordCount, 1);
    final sources =
        jsonDecode(target.tables['pay_record']!.single['extra'] as String);
    expect(sources['item_sources'][0]['image'], 0);
    expect(sources['field_sources']['应发合计']['image'], 0);
    expect(
        await File(target.tables['pay_image']!.single['file_path'] as String)
            .readAsBytes(),
        [1, 2, 3, 4]);
  });
  test('缺少图片的旧备份在替换数据之前被拒绝', () async {
    final archive = Archive();
    final data = utf8.encode(jsonEncode({
      'app': 'xinji',
      'records': [],
      'items': [],
      'images': [
        {'file_path': 'images/missing.jpg'}
      ]
    }));
    archive.addFile(ArchiveFile('data.json', data.length, data));
    final path = '${dir.path}/bad.zip';
    await File(path).writeAsBytes(ZipEncoder().encode(archive)!);
    final target = MemoryDatabase()
      ..tables = {
        'pay_record': [
          {'id': 99}
        ]
      };
    await expectLater(BackupService(target).importFromFile(path),
        throwsA(isA<BackupException>()));
    expect(target.transactions, 0);
  });
}
