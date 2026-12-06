import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../backup/backup_service.dart';
import '../backup/cloud_backup.dart';
import '../core/app_settings.dart';
import '../data/db.dart';
import '../state/app_state.dart';
import 'widgets/app_tip.dart';
import 'theme.dart';

class CloudHistoryPage extends StatefulWidget {
  final WebDavClient client;
  const CloudHistoryPage({super.key, required this.client});
  @override
  State<CloudHistoryPage> createState() => _CloudHistoryPageState();
}

class _CloudHistoryPageState extends State<CloudHistoryPage> {
  List<RemoteBackup> _backups = [];
  bool _busy = false;
  String _status = '';
  int _keep = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await widget.client.listBackups();
      if (!mounted) return;
      setState(() {
        _backups = list;
        _keep = prefs.getInt('cloud_keep_versions') ?? 0;
        _status = list.isEmpty ? '暂无完整备份' : '${list.length} 份备份';
      });
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _action(RemoteBackup backup, String action) async {
    if (_busy) return;
    String? password;
    if (action == 'restore') {
      final ctrl = TextEditingController();
      password = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('恢复这份历史备份？'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                        '会替换本机全部记录。建议先导出当前数据。请输入这份备份实际使用的密码，旧版本的密码可能不同。'),
                    TextField(
                        controller: ctrl,
                        obscureText: true,
                        decoration:
                            const InputDecoration(labelText: '此版本的备份密码'))
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, ctrl.text),
                        child: const Text('检查并恢复'))
                  ]));
      // The route may still be animating; release the controller after disposal.
      Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
      if (password == null || !mounted) return;
    }
    if (action == 'delete') {
      final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('删除云端备份？'),
                  content: Text('${backup.summary}\n只删除这份云端文件，不影响当前手机数据。'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('删除'))
                  ]));
      if (go != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _status = action == 'delete' ? '正在删除' : '正在下载';
    });
    File? file;
    try {
      if (action == 'delete') {
        await widget.client.delete(backup.name);
        if (backup.name != kCloudBackupName) {
          try {
            await widget.client.delete('${backup.name}.complete');
          } catch (_) {}
        }
      } else {
        final temp = await getTemporaryDirectory();
        file = File(
            '${temp.path}/download_${DateTime.now().microsecondsSinceEpoch}.xbk');
        await widget.client.downloadFile(backup.name, file,
            onProgress: (n, total) {
          if (mounted)
            setState(() => _status = total > 0
                ? '下载 ${(n / total * 100).floor()}%'
                : '已下载 ${(n / 1024 / 1024).toStringAsFixed(1)} MB');
        });
        await widget.client.verifyDownload(backup.name, file);
        if (action == 'restore') {
          if (mounted) setState(() => _status = '正在校验密码、文件及附件，完成后恢复');
          final db = await AppDb.instance;
          await BackupService(db).importFromFile(file.path, password: password);
          if (!mounted) return;
          await context.read<AppSettings>().load();
          if (!mounted) return;
          await context.read<AppState>().reload(rereadCurrentEmployer: true);
        } else {
          await const MethodChannel('xinji/app').invokeMethod<String>(
              'saveToDownloads',
              {'srcPath': file.path, 'displayName': backup.name});
        }
      }
      if (!mounted) return;
      showTip(
          context,
          action == 'restore'
              ? '恢复完成'
              : action == 'delete'
                  ? '已删除云端备份'
                  : '已保存到下载目录');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _status = '操作失败，可重试：$e');
    } finally {
      if (file != null && await file.exists()) await file.delete();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('云端备份管理'), actions: [
        IconButton(
            tooltip: '刷新',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<int>(
            value: _keep,
            decoration: const InputDecoration(labelText: '新备份成功后的自动保留数量'),
            items: [
              for (final n in [0, 3, 5, 10, 20])
                DropdownMenuItem(
                    value: n, child: Text(n == 0 ? '不自动删除（默认）' : '保留最近 $n 份'))
            ],
            onChanged: _busy
                ? null
                : (v) async {
                    if (v == null) return;
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setInt('cloud_keep_versions', v);
                    if (mounted) setState(() => _keep = v);
                  }),
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text('只管理当前配置目录。上传未完成的文件不会列为可恢复备份；旧版备份保留兼容。')),
        if (_busy) const LinearProgressIndicator(),
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_status, style: TextStyle(color: kTextSecondary))),
        for (final backup in _backups)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(backup.summary,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                            '${backup.modified?.toLocal().toString().split('.').first ?? '时间未知'} · ${(backup.size / 1024 / 1024).toStringAsFixed(1)} MB'),
                        Wrap(spacing: 4, children: [
                          for (final action in [
                            'download',
                            'restore',
                            'delete'
                          ])
                            TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _action(backup, action),
                                child: Text(action == 'download'
                                    ? '下载'
                                    : action == 'restore'
                                        ? '恢复'
                                        : '删除'))
                        ]),
                      ]))),
      ]));
}
