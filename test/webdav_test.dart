import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xinji/backup/cloud_backup.dart';

void main() {
  group('WebDAV 连接检测', () {
    late HttpServer server;
    late Map<String, List<int>> files;
    late List<String> operations;
    var statusOverride = 0;
    var corruptDownload = false;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      files = {kCloudBackupName: utf8.encode('existing encrypted backup')};
      operations = [];
      statusOverride = 0;
      corruptDownload = false;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        operations.add('${request.method} $name');
        if (statusOverride != 0) {
          request.response.statusCode = statusOverride;
        } else {
          switch (request.method) {
            case 'MKCOL':
              request.response.statusCode = 405;
              break;
            case 'PUT':
              files[name] = await request.expand((chunk) => chunk).toList();
              request.response.statusCode = 201;
              break;
            case 'GET':
              if (files.containsKey(name)) {
                request.response.add(corruptDownload ? [0] : files[name]!);
              } else {
                request.response.statusCode = 404;
              }
              break;
            case 'DELETE':
              files.remove(name);
              request.response.statusCode = 204;
              break;
            case 'PROPFIND':
              if (name == 'backup' || name.isEmpty) {
                request.response.statusCode = 207;
                request.response.write(
                    '<d:multistatus xmlns:d="DAV:">${files.entries.map((e) => '<d:response><d:href>/backup/${e.key}</d:href><d:getcontentlength>${e.value.length}</d:getcontentlength></d:response>').join()}</d:multistatus>');
              } else {
                request.response.statusCode =
                    files.containsKey(name) ? 207 : 404;
              }
              break;
            default:
              request.response.statusCode = 405;
          }
        }
        await request.response.close();
      });
    });

    tearDown(() async => server.close(force: true));

    WebDavClient client() => WebDavClient(
          WebDavConfig(
            url: 'http://127.0.0.1:${server.port}/backup',
            user: 'test',
            password: 'test-password',
          ),
        );

    test('实际验证读写删除，且保留已有正式备份', () async {
      await client().testConnection();
      expect(files.keys, [kCloudBackupName]);
      expect(
        utf8.decode(files[kCloudBackupName]!),
        'existing encrypted backup',
      );
      expect(operations.any((value) => value.startsWith('PUT ')), isTrue);
      expect(operations.any((value) => value.startsWith('GET ')), isTrue);
      expect(operations.any((value) => value.startsWith('DELETE ')), isTrue);
    });

    test('多版本文件传输和完整性校验，保留策略默认不删除旧备份', () async {
      final directory = await Directory.systemTemp.createTemp('xinji_webdav_');
      try {
        final input = File('${directory.path}/in.xbk');
        await input.writeAsBytes(List.generate(150000, (i) => i % 255));
        final first = await client()
            .uploadVersion(input, automatic: false, records: 3, images: 2);
        final second = await client()
            .uploadVersion(input, automatic: true, records: 4, images: 2);
        files['xinji_999_partial.xbk'] = [1];
        final list = await client().listBackups();
        expect(list.map((e) => e.name),
            containsAll([first, second, kCloudBackupName]));
        expect(list.length, 3);
        final output = File('${directory.path}/out.xbk');
        await client().downloadFile(first, output);
        await client().verifyDownload(first, output);
        expect(await output.readAsBytes(), await input.readAsBytes());
        await output.writeAsBytes([0]);
        await expectLater(client().verifyDownload(first, output),
            throwsA(isA<WebDavException>()));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('cloud_keep_versions', 1);
        final third = await client()
            .uploadVersion(input, automatic: false, records: 5, images: 2);
        expect((await client().listBackups()).map((e) => e.name),
            containsAll([third, kCloudBackupName]));
        expect(files.containsKey(first), isFalse);
        expect(files.containsKey(second), isFalse);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('账号错误不能当作不存在或测试成功', () async {
      statusOverride = 401;
      final failure = isA<WebDavException>().having(
        (error) => error.message,
        'message',
        contains('账号或密码错误'),
      );
      await expectLater(client().exists(kCloudBackupName), throwsA(failure));
      await expectLater(client().testConnection(), throwsA(failure));
    });

    test('只有404代表没有备份，403必须显示权限错误', () async {
      expect(await client().exists('missing.xbk'), isFalse);
      statusOverride = 403;
      await expectLater(
        client().exists(kCloudBackupName),
        throwsA(
          isA<WebDavException>().having(
            (error) => error.message,
            'message',
            contains('权限'),
          ),
        ),
      );
    });

    test('读取内容错误时失败并清理测试文件', () async {
      corruptDownload = true;
      await expectLater(
        client().testConnection(),
        throwsA(isA<WebDavException>()),
      );
      expect(files.keys, [kCloudBackupName]);
    });

    test('网络不可达时不能返回不存在', () async {
      final closedPort = server.port;
      await server.close(force: true);
      final unavailable = WebDavClient(
        WebDavConfig(
          url: 'http://127.0.0.1:$closedPort/backup',
          user: 'test',
          password: 'test',
        ),
      );
      await expectLater(
        unavailable.exists(kCloudBackupName),
        throwsA(isA<WebDavException>()),
      );
    });
  });
}
