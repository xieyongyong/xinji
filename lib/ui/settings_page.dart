import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_service.dart';
import '../backup/cloud_backup.dart';
import '../core/app_settings.dart';
import '../core/app_update.dart';
import '../core/crash_log.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/salary_template.dart';
import '../security/lock_service.dart';
import '../state/app_state.dart';
import 'cloud_backup_page.dart';
import 'employer_page.dart';
import 'lock_page.dart';
import 'salary_template_page.dart';
import 'theme.dart';
import 'widgets/app_tip.dart';
import 'widgets/info_hint.dart';
import 'widgets/hsv_palette_picker.dart';
import 'widgets/pin_confirm_dialog.dart';
import 'update_dialog.dart';

enum _PaletteRole { primary, accent, up, down }

extension on _PaletteRole {
  String get label => switch (this) {
        _PaletteRole.primary => '主色',
        _PaletteRole.accent => '辅色',
        _PaletteRole.up => '上涨',
        _PaletteRole.down => '下跌',
      };
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;
  String _busyText = '';

  /// 当前安装包版本（从原生 PackageManager 读，和系统里显示的一致）
  String _version = '';
  bool? _cloudConfigured;
  int? _localBackupAt;
  int? _cloudManualBackupAt;
  bool? _biometricAvailable;
  bool _securityBusy = false;

  @override
  void initState() {
    super.initState();
    _refreshDeviceState();
    UpdateChecker.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  Future<void> _refreshDeviceState() async {
    final lock = context.read<LockService>();
    try {
      final cfg = await WebDavConfig.load();
      final prefs = await SharedPreferences.getInstance();
      final available = lock.enabled && lock.bioEnabled
          ? await lock.canUseBiometric()
          : false;
      if (!mounted) return;
      setState(() {
        _cloudConfigured = cfg?.isValid ?? false;
        _localBackupAt = prefs.getInt('last_backup_at');
        _cloudManualBackupAt = prefs.getInt(kCloudBackupLastUploadedAt);
        _biometricAvailable = available;
      });
    } catch (_) {
      // Unknown is not the same as unconfigured or unsupported.
      if (mounted)
        setState(() {
          _cloudConfigured = null;
          _biometricAvailable = null;
        });
    }
  }

  String _dateLabel(int? stamp) {
    if (stamp == null || stamp <= 0) return '暂无成功记录';
    final date = DateTime.fromMillisecondsSinceEpoch(stamp);
    return '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _cloudSummary(AppSettings settings) {
    final config = _cloudConfigured == null
        ? '配置状态待确认'
        : _cloudConfigured!
            ? '已配置'
            : '未配置';
    final auto = settings.cloudAutoBackup
        ? '每月 ${settings.cloudAutoBackupDay} 日自动备份'
        : '自动备份未开启';
    final last = [settings.cloudAutoBackupLastAt, _cloudManualBackupAt ?? 0]
        .reduce((a, b) => a > b ? a : b);
    return '$config · $auto\n最近成功：${_dateLabel(last)}'
        '${settings.cloudAutoBackupError.isEmpty ? '' : '\n最近自动备份失败，请进入查看'}';
  }

  Future<void> _verifyPin() async {
    final lock = context.read<LockService>();
    if (!lock.enabled) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => PinConfirmDialog(lock: lock),
    );
    if (ok != true) throw BackupException('已取消验证');
  }

  // ------------------------------------------------------------ 备份

  /// 合并后的单一导出入口：先选明文/加密，再走密码、导出到下载目录。
  Future<void> _exportBackup() async {
    // 第 1 步：选明文还是加密
    final encryptedChoice = await showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导出备份'),
        content: const Text(
          '明文备份：ZIP 里含 CSV，能用 Excel 直接打开，但谁拿到都能看。\n\n'
          '加密备份：需要密码才能恢复，适合传到网盘或发给别人。',
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('明文备份'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('加密备份'),
          ),
        ],
      ),
    );
    if (encryptedChoice == null || !mounted) return;
    final encrypted = encryptedChoice;

    // 第 2 步：加密的话先要密码
    String? password;
    if (encrypted) {
      password = await _askPassword();
      if (password == null || !mounted) return;
    }

    setState(() {
      _busy = true;
      _busyText = '正在打包…';
    });

    try {
      final db = await AppDb.instance;
      final service = BackupService(db);
      final result = await service.exportToDownloads(
        encrypted: encrypted,
        password: password,
      );

      final sp = await SharedPreferences.getInstance();
      await sp.setInt('last_backup_at', DateTime.now().millisecondsSinceEpoch);

      if (!mounted) return;
      setState(() {
        _busy = false;
        _localBackupAt = sp.getInt('last_backup_at');
      });

      final size = (result.size / 1024).toStringAsFixed(0);
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('备份已生成'),
          content: Text(
            '已存到 ${result.shownPath}\n'
            '大小约 $size KB\n\n'
            '在手机文件管理器的「下载」目录里能找到并删除。\n'
            '${encrypted ? '已加密，恢复时需要这个密码，别忘。' : '未加密，任何拿到文件的人都能打开。'}',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Share.shareXFiles([XFile(result.sharePath)], text: '薪迹备份');
              },
              child: const Text('发送到别处'),
            ),
          ],
        ),
      );
    } catch (e) {
      _fail('导出失败：$e');
    }
  }

  Future<String?> _askPassword() async {
    final ctrl = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: const Text('设置备份密码'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '备份里有你全部工资数据，一旦忘记密码，这份备份就再也打不开了。',
                style: TextStyle(fontSize: 12.5, height: 1.6, color: kWarnLink),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '密码（至少 4 位）',
                  errorText: error,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirm,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '再输一次',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final p = ctrl.text;
                if (p.length < 4) {
                  setInner(() => error = '至少 4 位');
                  return;
                }
                if (p != confirm.text) {
                  setInner(() => error = '两次输入不一致');
                  return;
                }
                Navigator.pop(ctx, p);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      dialogTitle: '选择薪迹备份文件（.zip 或 .xbk）',
    );
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    final db = await AppDb.instance;
    final service = BackupService(db);
    final isEncrypted = await service.isEncryptedFile(path);

    String? password;
    if (isEncrypted) {
      password = await _askRestorePassword();
      if (password == null) return;
    }

    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认恢复？'),
        content: const Text(
          '恢复将替换当前全部记录与图片，无法撤销。\n\n'
          '如果当前数据还有用，请先导出一份备份。',
          style: TextStyle(fontSize: 13.5, height: 1.7),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kUp),
            child: const Text('确认替换'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    setState(() {
      _busy = true;
      _busyText = '正在恢复…';
    });

    try {
      final result = await service.importFromFile(path, password: password);
      if (!mounted) return;
      // 偏好写回了 SharedPreferences，重新加载让主题/开关立即生效
      await context.read<AppSettings>().load();
      if (!mounted) return;
      await context.read<AppState>().reload(rereadCurrentEmployer: true);
      if (!mounted) return;
      setState(() => _busy = false);

      showTip(
          context,
          '已恢复 ${result.recordCount} 条记录、${result.itemCount} 个明细、'
          '${result.imageCount} 张图片${result.wasEncrypted ? '（来自加密备份）' : ''}');
    } catch (e) {
      _fail('恢复失败：${e is BackupException ? e.message : e}');
    }
  }

  Future<String?> _askRestorePassword() async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('这份备份有密码'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '备份密码',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _fail(String msg) {
    if (!mounted) return;
    setState(() => _busy = false);
    showTip(context, msg);
  }

  // ------------------------------------------------------------ 检查更新

  /// 手动检查更新。和启动时的自动检查共用同一套逻辑，
  /// 区别只是：这里失败要明说原因（自动检查是静默的）。
  Future<void> _checkUpdate() async {
    final current =
        _version.isEmpty ? await UpdateChecker.currentVersion() : _version;
    if (!mounted) return;

    setState(() {
      _busy = true;
      _busyText = '正在检查更新…';
    });

    ReleaseInfo? latest;
    String? error;
    try {
      latest = await UpdateChecker.fetchLatest();
      await UpdateChecker.markChecked();
    } catch (e) {
      error = e is UpdateException ? e.message : '$e';
    }

    if (!mounted) return;
    setState(() => _busy = false);

    if (error != null) {
      await _showUpdateError(error);
      return;
    }
    final found = latest;
    if (found == null) {
      _fail('远端还没有发布过正式版本');
      return;
    }
    if (UpdateChecker.compareVersions(found.version, current) <= 0) {
      // 已经是最新：顺手把"以后再说"的记录清掉，下次真有新版才会弹
      await UpdateChecker.skipVersion('');
      if (!mounted) return;
      showTip(context, '已是最新版本 $current');
      return;
    }

    await showUpdateDialog(context, found, currentVersion: current);
  }

  /// 检查更新失败时，给出原因 + 一条"手动去 Release 页看看"的退路
  Future<void> _showUpdateError(String message) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('检查更新失败'),
        content: Text(
          '$message\n\n'
          '也可以直接用浏览器打开 Release 页面，手动下载最新安装包。',
          style: const TextStyle(fontSize: 13.5, height: 1.6),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('知道了')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('打开页面'),
          ),
        ],
      ),
    );
    if (go == true) {
      try {
        await UpdateChecker.openUrl(
            'https://github.com/${UpdateChecker.repo}/releases');
      } catch (_) {
        // 连浏览器都打不开就不用再提示了
      }
    }
  }

  // ------------------------------------------------------------ UI

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
                color: kSeed.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.auto_stories_outlined, color: kSeed, size: 21),
          ),
          const SizedBox(width: 11),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('关于薪迹',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text('工资记录与管理', style: TextStyle(fontSize: 11.5, color: kTextHint)),
          ]),
        ]),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _aboutFact(
                icon: Icons.phone_android_outlined,
                title: '数据保存在本机',
                detail: '工资记录与图片默认保存在本机，图片识别也在本机完成。',
              ),
              const SizedBox(height: 9),
              _aboutFact(
                icon: Icons.cloud_outlined,
                title: '云盘备份会加密',
                detail: '使用云盘备份时，备份文件会加密上传至你配置的云盘。',
              ),
              const SizedBox(height: 9),
              _aboutFact(
                icon: Icons.backup_outlined,
                title: '记得定期备份',
                detail: '卸载应用或清除数据会删除本机记录与图片，请提前备份。',
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                    color: kInfoBg, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.wifi_outlined, size: 16, color: kInfoText),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text('检查更新和下载安装包时需要联网。',
                          style: TextStyle(
                              fontSize: 11.5, height: 1.5, color: kInfoText)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Widget _aboutFact({
    required IconData icon,
    required String title,
    required String detail,
  }) =>
      Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
            color: kSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kDivider)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
                color: kSeed.withValues(alpha: .1), shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: kSeed),
          ),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: kTextPrimary)),
              const SizedBox(height: 3),
              Text(detail,
                  style: TextStyle(
                      fontSize: 11.5, height: 1.55, color: kTextSecondary)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<LockService>();
    final state = context.watch<AppState>();
    final settings = context.watch<AppSettings>();

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              _sectionTitle('主题与配色'),
              _card([
                _item(
                  icon: Icons.brightness_6_outlined,
                  title: '深浅模式',
                  subtitle: settings.themeMode == 1
                      ? '浅色'
                      : settings.themeMode == 2
                          ? '深色'
                          : '跟随系统',
                  onTap: () => _pickThemeMode(context, settings),
                ),
                _swatches(settings),
              ]),
              _sectionTitle('安全'),
              _card([
                _item(
                  icon: Icons.lock_outline,
                  title: '应用锁',
                  subtitle: lock.enabled
                      ? (!lock.bioEnabled
                          ? '已开启 · 使用 PIN'
                          : _biometricAvailable == true
                              ? '已开启 · 可用生物识别'
                              : _biometricAvailable == false
                                  ? '已开启 · 生物识别不可用，使用 PIN'
                                  : '已开启 · 正在检测生物识别')
                      : '未开启，打开薪迹不需要验证',
                  trailing: Switch(
                    value: lock.enabled,
                    onChanged: _securityBusy
                        ? null
                        : (v) async {
                            setState(() => _securityBusy = true);
                            try {
                              if (v) {
                                await Navigator.of(context)
                                    .push(MaterialPageRoute(
                                  builder: (_) =>
                                      const SetupLockPage(allowSkip: false),
                                ));
                              } else {
                                await _verifyPin();
                                if (!mounted) return;
                                await lock.disable();
                              }
                              if (mounted) await _refreshDeviceState();
                            } on BackupException {
                              // Cancellation leaves the switch as it was.
                            } catch (_) {
                              if (context.mounted)
                                showTip(context, '操作未完成，请重试');
                            } finally {
                              if (mounted)
                                setState(() => _securityBusy = false);
                            }
                          },
                  ),
                ),
                if (lock.enabled) ...[
                  const Divider(height: 1),
                  _item(
                    icon: Icons.password,
                    title: '修改 PIN',
                    subtitle: '重新设置 PIN 和恢复答案（答案不显示）',
                    onTap: _securityBusy
                        ? null
                        : () async {
                            setState(() => _securityBusy = true);
                            try {
                              await _verifyPin();
                              if (context.mounted) {
                                await Navigator.of(context)
                                    .push(MaterialPageRoute(
                                  builder: (_) =>
                                      const SetupLockPage(allowSkip: false),
                                ));
                              }
                            } on BackupException {
                              // Cancellation is not an error.
                            } catch (_) {
                              if (context.mounted)
                                showTip(context, '操作未完成，请重试');
                            } finally {
                              if (mounted)
                                setState(() => _securityBusy = false);
                            }
                          },
                  ),
                  const Divider(height: 1),
                  _item(
                    icon: Icons.timer_outlined,
                    title: '切后台重新锁定',
                    subtitle: settings.lockDelaySeconds == 0
                        ? '切走立刻锁'
                        : '离开超过 ${settings.lockDelayLabel} 后回来要重新验证',
                    onTap: () => _pickLockDelay(context, settings),
                  ),
                  const Divider(height: 1),
                  _item(
                    icon: Icons.lock_clock,
                    title: '悬浮锁定按钮',
                    subtitle: settings.floatingLock
                        ? '已开启 · 点按锁定，长按拖动'
                        : '未开启 · 可配置大小和贴边方式',
                    onTap: () => _pickFloatingLock(context, settings),
                  ),
                ],
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.privacyMask,
                  onChanged: (v) => settings.setPrivacyMask(v),
                  title: const Text('后台隐藏内容', style: TextStyle(fontSize: 14)),
                  subtitle: Row(
                    children: [
                      Flexible(
                        child: Text('切到后台时隐藏工资明细',
                            style: TextStyle(fontSize: 11.5, color: kTextHint)),
                      ),
                      const SizedBox(width: 4),
                      const InfoHint(
                        tapTargetSize: 44,
                        size: 13,
                        title: '后台隐藏内容',
                        text: '切到后台时优先显示磨砂隐私封面（应用图标 + 闭眼），回前台自动恢复。'
                            '小窗失去焦点时也可能触发遮罩。'
                            '部分系统可能显示占位卡；Android 12 及以下还会限制截图、录屏和投屏。',
                      ),
                    ],
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  secondary: Icon(Icons.visibility_off_outlined,
                      size: 20, color: kTextBody),
                ),
              ]),
              const SizedBox(height: 18),
              _sectionTitle('雇主'),
              _card([
                _item(
                  icon: Icons.business_outlined,
                  title: '雇主档案',
                  subtitle: state.employers.length <= 1
                      ? '只有一家；换工作后在这里新增，旧工资条不受影响'
                      : '共 ${state.employers.length} 家，当前：'
                          '${state.currentEmployer?.name ?? '未设置'}',
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const EmployerPage()),
                    );
                  },
                ),
              ]),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Row(
                  children: [
                    Text('模板',
                        style: TextStyle(
                            fontSize: 12.5,
                            color: kTextSecondary,
                            fontWeight: FontWeight.w500)),
                    const SizedBox(width: 6),
                    const InfoHint(
                      tapTargetSize: 44,
                      size: 14,
                      title: '两种模板的区别',
                      text: '这两个不是一回事：\n'
                          '· 项目模板 = 名字词典。决定某一项算收入还是扣款、还有哪些别名，'
                          '识别和跨月对齐都靠它，全局共用、不分雇主。\n'
                          '· 工资条模板 = 这家公司工资条长什么样。有哪些字段、按什么顺序排、'
                          '是月度还是奖金，只管录入时的预填与排序。',
                    ),
                  ],
                ),
              ),
              _card([
                _item(
                  icon: Icons.tune,
                  title: '项目模板',
                  subtitle: '名称、别名与归类 · 共 ${state.templates.length} 项',
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const TemplatePage()),
                    );
                  },
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.assignment_outlined,
                  title: '工资条模板',
                  subtitle: '录入字段与排列顺序\n${_templateSummary(state)}',
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SalaryTemplatePage(
                          employerId: state.currentEmployer?.id,
                        ),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ]),
              const SizedBox(height: 18),
              _sectionTitle('图片与识别'),
              _card([
                SwitchListTile(
                  value: settings.compressImages,
                  onChanged: (v) => settings.setCompressImages(v),
                  title: const Text('保存时压缩图片', style: TextStyle(fontSize: 14)),
                  subtitle: Row(
                    children: [
                      Flexible(
                        child: Text('开启省空间，关闭保留原图细节',
                            style: TextStyle(fontSize: 11.5, color: kTextHint)),
                      ),
                      const SizedBox(width: 4),
                      const InfoHint(
                        tapTargetSize: 44,
                        size: 13,
                        title: '保存时压缩图片',
                        text: '开启：宽度压到 1600、JPEG 质量 88，字仍然看得清，最省空间。\n'
                            '关闭：原图直接存进 App 私有目录，细节完全保留，但长截图能占好几 MB。',
                      ),
                    ],
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  secondary: Icon(Icons.compress, size: 20, color: kTextBody),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.deWatermark,
                  onChanged: (v) => settings.setDeWatermark(v),
                  title:
                      const Text('识别前去除浅灰水印', style: TextStyle(fontSize: 14)),
                  subtitle: Row(
                    children: [
                      Flexible(
                        child: Text('水印刷白后再识别，提升准确率',
                            style: TextStyle(fontSize: 11.5, color: kTextHint)),
                      ),
                      const SizedBox(width: 4),
                      const InfoHint(
                        tapTargetSize: 44,
                        size: 13,
                        title: '识别前去除浅灰水印',
                        text: '把比纸面浅一大截的灰色（水印、屏幕上下的渐变）刷成白，再交给识别。\n'
                            '如果发现某个浅色小字没被识别出来，可以关掉这里再试一次。',
                      ),
                    ],
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  secondary:
                      Icon(Icons.auto_fix_high, size: 20, color: kTextBody),
                ),
              ]),
              const SizedBox(height: 18),
              _sectionTitle('录入'),
              _card([
                SwitchListTile(
                  value: settings.perfAuto,
                  onChanged: (v) => settings.setPerfAuto(v),
                  title: const Text('绩效工资自动计算', style: TextStyle(fontSize: 14)),
                  subtitle: Row(
                    children: [
                      Flexible(
                        child: Text('绩效工资 = 基本绩效 × 系数',
                            style: TextStyle(fontSize: 11.5, color: kTextHint)),
                      ),
                      const SizedBox(width: 4),
                      const InfoHint(
                        tapTargetSize: 44,
                        size: 13,
                        title: '绩效工资自动计算',
                        text: '开启后：绩效工资 = 基本绩效 × 绩效系数。\n'
                            '没填基本绩效时，一律按「绩效工资 ÷ 系数」反推（推算值不计入合计）',
                      ),
                    ],
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  secondary: Icon(Icons.functions, size: 20, color: kTextBody),
                ),
              ]),
              const SizedBox(height: 18),
              _sectionTitle('备份与恢复'),
              _card([
                _item(
                  icon: Icons.backup_outlined,
                  title: '导出备份',
                  subtitle:
                      '保存到下载目录 · 可选加密\n最近成功：${_dateLabel(_localBackupAt)}',
                  onTap: _exportBackup,
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.restore,
                  title: '从备份恢复',
                  subtitle: '用备份替换当前全部数据，操作前需确认',
                  onTap: _restoreBackup,
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.cloud_outlined,
                  title: '云盘备份（WebDAV）',
                  subtitle: _cloudSummary(settings),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CloudBackupPage()),
                    );
                    if (mounted) await _refreshDeviceState();
                  },
                ),
              ]),
              const SizedBox(height: 18),
              _sectionTitle('关于'),
              _card([
                _item(
                  icon: Icons.info_outline,
                  title: '薪迹',
                  subtitle: '${_version.isEmpty ? '' : '版本 $_version · '}'
                      '共记录 ${state.records.length} 条'
                      '（${state.employers.length} 家雇主）',
                  trailing: const SizedBox.shrink(),
                  onTap: _showAbout,
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.system_update_alt,
                  title: '检查更新',
                  subtitle: '从 GitHub 检查新版本',
                  onTap: _checkUpdate,
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.bug_report_outlined,
                  title: '诊断日志',
                  subtitle: '查看识别与运行故障记录',
                  onTap: _showDiagnostics,
                ),
                const Divider(height: 1),
                _item(
                  icon: Icons.cleaning_services_outlined,
                  title: '清理更新缓存',
                  subtitle: '仅清理更新安装包，不影响工资记录和图片',
                  onTap: _clearUpdateCache,
                ),
              ]),
            ],
          ),
          if (_busy)
            Container(
              color: Colors.black.withOpacity(0.3),
              alignment: Alignment.center,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 14),
                    Text(_busyText, style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _editColorPalette(AppSettings settings) async {
    var presetIndex = settings.seedIndex.clamp(0, kSeedSchemes.length - 1);
    var primary = settings.themeSeed;
    var accent = settings.themeAccent;
    var up = settings.upColor;
    var down = settings.downColor;
    var role = _PaletteRole.primary;
    var pickerColor = HSVColor.fromColor(primary);

    Color valueFor(_PaletteRole value) => switch (value) {
          _PaletteRole.primary => primary,
          _PaletteRole.accent => accent,
          _PaletteRole.up => up,
          _PaletteRole.down => down,
        };

    void setValue(_PaletteRole value, Color color) {
      switch (value) {
        case _PaletteRole.primary:
          primary = color;
        case _PaletteRole.accent:
          accent = color;
        case _PaletteRole.up:
          up = color;
        case _PaletteRole.down:
          down = color;
      }
      pickerColor = HSVColor.fromColor(color);
    }

    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final selectedColor = valueFor(role);
          final hex = selectedColor
              .toARGB32()
              .toRadixString(16)
              .padLeft(8, '0')
              .substring(2)
              .toUpperCase();

          // 每一段的标题统一字号/字重/颜色，避免对话框里层级混乱。
          Widget sectionTitle(String text) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(text,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: kTextSecondary)),
              );

          // 角色卡等宽两列，带色点和选中态，替代原来宽度不一的 ChoiceChip。
          Widget roleTile(_PaletteRole item) {
            final active = role == item;
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setDialogState(() {
                role = item;
                pickerColor = HSVColor.fromColor(valueFor(item));
              }),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active ? kSeed.withValues(alpha: .10) : kSurfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: active ? kSeed : kDivider,
                      width: active ? 1.5 : 1),
                ),
                child: Row(children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: valueFor(item),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                active ? FontWeight.w600 : FontWeight.normal,
                            color: active ? kSeed : kTextBody)),
                  ),
                  if (active) Icon(Icons.check, size: 15, color: kSeed),
                ]),
              ),
            );
          }

          return AlertDialog(
            title: const Text('主题调色盘'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('选一套完整方案，或点按色环、色板分别调整主辅色与涨跌色。',
                        style: TextStyle(
                            fontSize: 12.5, height: 1.5, color: kTextBody)),
                    const SizedBox(height: 16),
                    sectionTitle('配色方案'),
                    Row(children: [
                      for (var i = 0;
                          i < kVisibleSeedSchemeIndices.length;
                          i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _palettePresetCard(
                            scheme: kSeedSchemes[kVisibleSeedSchemeIndices[i]],
                            selected: presetIndex ==
                                    kVisibleSeedSchemeIndices[i] &&
                                primary ==
                                    kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                                        .seed &&
                                accent ==
                                    kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                                        .accent,
                            onTap: () => setDialogState(() {
                              presetIndex = kVisibleSeedSchemeIndices[i];
                              primary = kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                                  .seed;
                              accent = kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                                  .accent;
                              up = const Color(0xFFC62828);
                              down = const Color(0xFF2E7D32);
                              role = _PaletteRole.primary;
                              pickerColor = HSVColor.fromColor(primary);
                            }),
                          ),
                        ),
                      ],
                    ]),
                    const SizedBox(height: 16),
                    sectionTitle('调整颜色'),
                    LayoutBuilder(builder: (ctx, constraints) {
                      const gap = 8.0;
                      final w = (constraints.maxWidth - gap) / 2;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final item in _PaletteRole.values)
                            SizedBox(width: w, child: roleTile(item)),
                        ],
                      );
                    }),
                    const SizedBox(height: 16),
                    sectionTitle('自定义'),
                    Center(
                      child: HsvPalettePicker(
                        color: pickerColor.toColor(),
                        size: 220,
                        onChanged: (color) => setDialogState(() {
                          setValue(role, color);
                          presetIndex = settings.seedIndex;
                        }),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: kSurfaceAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kDivider),
                        ),
                        child: Text('${role.label}  #$hex',
                            style: TextStyle(
                                fontSize: 11.5,
                                letterSpacing: .6,
                                color: kTextSecondary)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: Text('点按选色，左右拖动连续微调',
                          style: TextStyle(fontSize: 10.5, color: kTextHint)),
                    ),
                    const SizedBox(height: 16),
                    sectionTitle('效果预览'),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: kSurfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kDivider),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: primary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(children: [
                              const Icon(Icons.account_balance_wallet_outlined,
                                  color: Colors.white, size: 17),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text('本月实发',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 12)),
                              ),
                              Text('¥8,520.00',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            _previewPill('工资', primary),
                            const SizedBox(width: 6),
                            _previewPill('奖金', accent),
                            const Spacer(),
                            Text('+¥320',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: up)),
                            const SizedBox(width: 8),
                            Text('−¥45',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: down)),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('应用')),
            ],
          );
        },
      ),
    );
    if (apply != true) return;
    await settings.setColorPalette(
      presetIndex: presetIndex,
      seedArgb: primary.toARGB32(),
      accentArgb: accent.toARGB32(),
      upArgb: up.toARGB32(),
      downArgb: down.toARGB32(),
    );
  }

  /// 单套配色预览卡：左半是主色/辅色，右半是涨/跌色。
  ///
  /// 注意两个 Column 必须 `crossAxisAlignment: stretch`：
  /// [ColoredBox] 没有 child，在 Column 默认的居中松约束下宽度会算成 0，
  /// 整块色条就变成空白、只剩方案名——之前"看不到配色"就是这个原因。
  Widget _palettePresetCard({
    required SeedScheme scheme,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: selected ? scheme.seed.withValues(alpha: .08) : kSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? scheme.seed : kDivider,
                width: selected ? 1.5 : 1),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 44,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: scheme.seed)),
                        Expanded(child: ColoredBox(color: scheme.accent)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: const [
                        Expanded(
                            child: ColoredBox(color: Color(0xFFC62828))),
                        Expanded(
                            child: ColoredBox(color: Color(0xFF2E7D32))),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 5),
            Text(scheme.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    color: selected ? kTextPrimary : kTextSecondary)),
          ]),
        ),
      );

  Widget _previewPill(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
      );

  /// 诊断日志。
  ///
  /// 三类信息按「证据硬度」从高到低拼起来：
  /// 1. `last_exit.txt` —— 系统记录的上次各进程死亡原因。
  ///    这是 native 崩溃（Dart 完全抓不到）唯一的硬证据：
  ///    `CRASH_NATIVE 信号=11` 是段错误，`LOW_MEMORY` 是内存不够被杀，
  ///    看「进程=…:ocr」就知道崩的是识别进程还是主进程。
  /// 2. `ocr_trace.log` —— 识别进程写的一行行面包屑，最后一行就是崩在哪一步。
  /// 3. `crash.log` —— Dart 层能抓到的异常。
  Future<void> _showDiagnostics() async {
    var text = await _collectDiagnostics();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final lines = text.split('\n');
          final tail = lines.length > 240
              ? lines.sublist(lines.length - 240).join('\n')
              : text;
          return AlertDialog(
            title: Row(children: [
              const Expanded(child: Text('诊断日志')),
              CloseButton(onPressed: () => Navigator.pop(ctx))
            ]),
            content: SizedBox(
              width: double.maxFinite,
              height: 380,
              child: SingleChildScrollView(
                child: SelectableText(
                  tail.trim().isEmpty ? '暂无记录。说明还没发生过异常。' : tail,
                  style: const TextStyle(fontSize: 10.5, height: 1.5),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await _clearDiagnostics();
                  text = await _collectDiagnostics();
                  if (ctx.mounted) setDialogState(() {});
                },
                child: const Text('清空'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 清理更新缓存：删掉 update/ 目录里所有安装包和 .part 残留。
  /// 正在下载的 .part 原生侧会跳过（不会打断后台下载）。
  Future<void> _clearUpdateCache() async {
    final busyDialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    final freed = await UpdateChecker.clearUpdateCache();
    if (mounted) Navigator.of(context).pop(); // 关掉 busy 弹窗
    await busyDialog;
    if (!mounted) return;
    final mb = freed / 1024 / 1024;
    showTip(context,
        freed <= 0 ? '没有需要清理的更新缓存' : '已清理更新缓存，释放 ${mb.toStringAsFixed(1)} MB',
        duration: const Duration(seconds: 3));
  }

  /// 三个来源一起清：crash.log（Dart 异常）、last_exit.txt（系统退出原因）、
  /// ocr_trace.log（识别面包屑）。以前只删 crash.log，另外两个还在，
  /// 下次打开又读回来，看起来就是"点了清空没反应"。
  Future<void> _clearDiagnostics() async {
    await CrashLog.clear();
    try {
      final dir = await getApplicationSupportDirectory();
      for (final name in ['last_exit.txt', 'ocr_trace.log']) {
        final f = File('${dir.path}/$name');
        if (await f.exists()) await f.delete();
      }
    } catch (_) {
      // 清不掉也不能让弹窗崩；能清几个是几个
    }
  }

  /// 拼装诊断信息。任何一步读不到都跳过，绝不因为诊断本身抛异常
  Future<String> _collectDiagnostics() async {
    final buf = StringBuffer();
    buf.writeln('系统：${Platform.operatingSystemVersion}');
    try {
      final dir = await getApplicationSupportDirectory();
      for (final name in ['last_exit.txt', 'ocr_trace.log']) {
        final f = File('${dir.path}/$name');
        if (!await f.exists()) continue;
        var content = await f.readAsString();
        content = CrashLog.sanitize(content).replaceAllMapped(
          RegExp(r'(图\d+ 开始分块 ).*?( clean=)'),
          (match) => '${match[1]}[图片名已隐藏]${match[2]}',
        );
        if (content.length > 3000) {
          content = content.substring(content.length - 3000);
        }
        buf.writeln('\n===== $name =====');
        buf.writeln(content.trim());
      }
    } catch (_) {
      // 私有目录读不到就只给 crash.log
    }
    buf.writeln('\n===== crash.log =====');
    buf.write(await CrashLog.read());
    return buf.toString();
  }

  /// 「录入与显示」里的模板摘要：一句话说清当前公司在用什么
  String _templateSummary(AppState state) {
    final id = state.currentEmployer?.id;
    final count = state.salaryTemplatesOf(id).length;
    if (count == 0) return '未设置，录入时不会预填字段';
    final monthly = state.activeTemplateFor(id, appliesTo: kTplMonthly);
    final extra = state.activeTemplateFor(id, appliesTo: kTplExtra);
    return '共 $count 套 · 月度：${monthly?.name ?? '未设置'}'
        ' · 奖金：${extra?.name ?? '未设置'}';
  }

  /// Quick theme presets plus a single entry for editing all palette roles.
  Widget _swatches(AppSettings settings) {
    final custom = settings.customSeedValue != null ||
        settings.customAccentValue != null ||
        settings.upColorValue != 0xFFC62828 ||
        settings.downColorValue != 0xFF2E7D32;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('主题配色',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: kTextPrimary)),
                    const SizedBox(height: 2),
                    Text('预览包含工资、奖金和涨跌颜色',
                        style: TextStyle(fontSize: 10.5, color: kTextHint)),
                  ]),
            ),
            TextButton.icon(
              onPressed: () => _editColorPalette(settings),
              icon: const Icon(Icons.palette_outlined, size: 17),
              label: const Text('自定义'),
            ),
          ]),
          const SizedBox(height: 8),
          // 四套方案等宽铺满一行：Wrap 会按内容宽度各换各的行，看着乱。
          Row(children: [
            for (var i = 0; i < kVisibleSeedSchemeIndices.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _palettePresetCard(
                  scheme: kSeedSchemes[kVisibleSeedSchemeIndices[i]],
                  selected: !custom &&
                      settings.seedIndex == kVisibleSeedSchemeIndices[i],
                  onTap: () => settings.setColorPalette(
                    presetIndex: kVisibleSeedSchemeIndices[i],
                    seedArgb: kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                        .seed
                        .toARGB32(),
                    accentArgb: kSeedSchemes[kVisibleSeedSchemeIndices[i]]
                        .accent
                        .toARGB32(),
                    upArgb: 0xFFC62828,
                    downArgb: 0xFF2E7D32,
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
                color: kSurfaceAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kDivider)),
            child: Row(children: [
              _previewPill('工资', settings.themeSeed),
              const SizedBox(width: 5),
              _previewPill('奖金', settings.themeAccent),
              const Spacer(),
              Text('+¥320',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: settings.upColor)),
              const SizedBox(width: 7),
              Text('−¥45',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: settings.downColor)),
            ]),
          ),
        ],
      ),
    );
  }

  /// 选「切后台多久回来要重新验证」。0 秒 = 切走就锁。
  Future<void> _pickLockDelay(
      BuildContext context, AppSettings settings) async {
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('切后台重新锁定', style: TextStyle(fontSize: 15)),
        children: [
          for (final e in AppSettings.lockDelayOptions.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(e.key),
              child: Row(
                children: [
                  Text(e.value, style: const TextStyle(fontSize: 14)),
                  const Spacer(),
                  if (settings.lockDelaySeconds == e.key)
                    Icon(Icons.check, size: 18, color: kSeed),
                ],
              ),
            ),
        ],
      ),
    );
    if (v == null) return;
    await settings.setLockDelay(v);
    if (mounted) setState(() {});
  }

  /// 悬浮锁定按钮统一配置：是否开启、大小、贴边档位。
  /// 弹框里用临时值，点「确定」才一次性落盘，取消则不改。
  Future<void> _pickFloatingLock(
      BuildContext context, AppSettings settings) async {
    var tempEnabled = settings.floatingLock;
    var tempSize = settings.floatingLockSize.toDouble();
    var tempEdge = settings.floatingLockEdge;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('悬浮锁定按钮', style: TextStyle(fontSize: 15)),
        content: StatefulBuilder(
          builder: (ctx, setDialogState) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    value: tempEnabled,
                    onChanged: (v) => setDialogState(() => tempEnabled = v),
                    title: const Text('启用悬浮锁定按钮',
                        style: TextStyle(fontSize: 13.5)),
                    subtitle: Text('渐变透明、可拖动，点一下立即上锁',
                        style: TextStyle(fontSize: 11.5, color: kTextHint)),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 8),
                  Text('按钮大小：${tempSize.round()} dp',
                      style: const TextStyle(fontSize: 12.5)),
                  Slider(
                    value: tempSize,
                    min: 40.0,
                    max: 68.0,
                    divisions: 7,
                    label: '${tempSize.round()}',
                    onChanged: (v) => setDialogState(() => tempSize = v),
                  ),
                  const SizedBox(height: 4),
                  Text('贴边方式', style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 6),
                  SegmentedButton<int>(
                    style: themedSegmentedButtonStyle(context),
                    segments: [
                      for (final e
                          in AppSettings.floatingLockEdgeLabels.entries)
                        ButtonSegment<int>(
                          value: e.key,
                          label: Text(e.value,
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                    ],
                    selected: {tempEdge},
                    onSelectionChanged: (s) {
                      if (s.isEmpty) return;
                      setDialogState(() => tempEdge = s.first);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '贴边=约一半露在屏外，锁图标跟着被裁一部分；微贴=约 1/3；不贴=完整显示在屏内。',
                    style: TextStyle(
                        fontSize: 10.5, color: kTextHint, height: 1.5),
                  ),
                ],
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await settings.setFloatingLock(tempEnabled);
    await settings.setFloatingLockSize(tempSize.round());
    await settings.setFloatingLockEdge(tempEdge);
    if (mounted) setState(() {});
  }

  Future<void> _pickThemeMode(
      BuildContext context, AppSettings settings) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('深浅模式', style: TextStyle(fontSize: 15)),
        children: [
          for (var i = 0; i < 3; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(i),
              child: Row(
                children: [
                  Icon(
                    [
                      Icons.brightness_auto,
                      Icons.light_mode,
                      Icons.dark_mode
                    ][i],
                    size: 18,
                    color: kTextBody,
                  ),
                  const SizedBox(width: 12),
                  Text(['跟随系统', '浅色', '深色'][i],
                      style: const TextStyle(fontSize: 14)),
                  if (settings.themeMode == i) ...[
                    const Spacer(),
                    Icon(Icons.check, size: 18, color: kSeed),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
    if (v != null) await settings.setThemeMode(v);
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(text,
            style: TextStyle(
                fontSize: 12.5,
                color: kTextSecondary,
                fontWeight: FontWeight.w500)),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: cardDecoration(),
        child: Column(children: children),
      );

  Widget _item({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Icon(icon, size: 20, color: kTextBody),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, style: TextStyle(fontSize: 11.5, color: kTextHint)),
      trailing: trailing ??
          (onTap == null
              ? null
              : Icon(Icons.chevron_right, size: 18, color: kTextFaint)),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    );
  }
}

// ---------------------------------------------------------------- 模板管理

class TemplatePage extends StatelessWidget {
  const TemplatePage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final incomes =
        state.templates.where((t) => t.category == kCategoryIncome).toList();
    final deductions =
        state.templates.where((t) => t.category == kCategoryDeduction).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('项目模板')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(context, null),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
        children: [
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: kInfoBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '模板有两个作用：\n'
              '1. 识别时把 OCR 认出来的名字归一到标准名\n'
              '2. 对比时把「岗位津贴」和「岗位工资」这种同义不同名对齐\n\n'
              '公司改项目名了，在这里给它加个别名就行。',
              style: TextStyle(fontSize: 12, height: 1.75, color: kInfoText),
            ),
          ),
          const SizedBox(height: 16),
          _group(context, '收入项', incomes),
          const SizedBox(height: 16),
          _group(context, '扣款项', deductions),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, String title, List<ItemTemplate> items) {
    return Container(
      decoration: cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
            child: Text(title,
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w600)),
          ),
          for (final t in items)
            ListTile(
              dense: true,
              title: Text(t.name, style: const TextStyle(fontSize: 13.5)),
              subtitle: Text(
                [
                  if (t.valueType == kValueCoefficient) '系数型',
                  if (t.aliases.isNotEmpty) '别名：${t.aliases.join('、')}',
                ].join('  '),
                style: TextStyle(fontSize: 11, color: kTextHint),
              ),
              trailing: Icon(Icons.edit_outlined, size: 16, color: kTextFaint),
              onTap: () => _edit(context, t),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, ItemTemplate? existing) async {
    final state = context.read<AppState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final aliasCtrl =
        TextEditingController(text: existing?.aliases.join('，') ?? '');
    var category = existing?.category ?? kCategoryIncome;
    var isCoefficient = existing?.valueType == kValueCoefficient;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: Text(existing == null ? '新增项目' : '编辑项目'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: existing == null,
                  decoration: const InputDecoration(
                    labelText: '标准名称',
                    hintText: '如：岗位津贴',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        style: themedSegmentedButtonStyle(context),
                        segments: const [
                          ButtonSegment(
                              value: kCategoryIncome,
                              label:
                                  Text('收入', style: TextStyle(fontSize: 12))),
                          ButtonSegment(
                              value: kCategoryDeduction,
                              label:
                                  Text('扣款', style: TextStyle(fontSize: 12))),
                        ],
                        selected: {category},
                        onSelectionChanged: (s) =>
                            setInner(() => category = s.first),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: aliasCtrl,
                  decoration: const InputDecoration(
                    labelText: '别名（用逗号分隔）',
                    hintText: '岗位工资，职务津贴',
                    helperText: 'OCR 认到这些名字时，自动归到这个标准名',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: isCoefficient,
                  onChanged: (v) => setInner(() => isCoefficient = v),
                  title: const Text('这是系数（不是金额）',
                      style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () async {
                  await state.deleteTemplate(existing.id!);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                style: TextButton.styleFrom(foregroundColor: kUp),
                child: const Text('删除'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final aliases = aliasCtrl.text
                    .split(RegExp(r'[,，、]'))
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty)
                    .toList();
                await state.saveTemplate(ItemTemplate(
                  id: existing?.id,
                  name: name,
                  category: category,
                  aliases: aliases,
                  valueType: isCoefficient ? kValueCoefficient : kValueAmount,
                  sortOrder: existing?.sortOrder ?? 99,
                ));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}
