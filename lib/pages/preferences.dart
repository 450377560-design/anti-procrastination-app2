import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/backups.dart';
import '../db/app_db.dart';
import '../db/dao_focus.dart';
import '../focus_bridge.dart';
import '../models/task.dart';
import '../skin.dart';
import '../utils/color_hash.dart';
import 'plan_editor.dart';
import 'settings_equivalents_page.dart';

class PreferencesPage extends StatefulWidget {
  const PreferencesPage({
    super.key,
    required this.active,
    required this.onRestore,
  });
  final bool active;
  final VoidCallback onRestore;
  @override
  State<PreferencesPage> createState() => _PrefsState();
}

class _PrefsState extends State<PreferencesPage> {
  bool saving = false;
  SharedPreferences? prefs;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() {});
  }

  void message(String s) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> run(Future<void> Function() f) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await f();
    } catch (_) {
      message('操作失败，请检查存储权限、文件格式和大小（上限 24 MB）。');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> export() async {
    final s = await FocusBridge.send('state');
    await FocusDao.sync(s.records);
    final ok = await Backups.channel.invokeMethod<bool>(
      'export',
      await Backups.snapshot(),
    );
    if (ok == true) message('已导出完整数据，请妥善保存文件。');
  }

  Future<void> restore([File? file]) async {
    if (widget.active) {
      message('请先结束专注再恢复。');
      return;
    }
    final raw = file == null
        ? await Backups.channel.invokeMethod<String>('import')
        : await file.readAsString();
    if (raw == null || !mounted) return;
    final data = Backups.parse(raw)['tables'];
    final n = (data['tasks'] as List).length;
    final m = (data['focus_sessions'] as List).length;
    if (!await confirm(
          context,
          '用备份中的 $n 项计划、$m 条专注记录及相关数据替换当前内容？恢复前会自动保留当前副本。',
          '确认替换',
        ) ||
        !mounted)
      return;
    final current = await FocusBridge.send('state');
    if (!current.idle || !mounted) return;
    final styles = context.styles;
    final palette = ProjectTheme.read(context);
    await FocusDao.sync(current.records);
    await Backups.local('恢复前');
    await Backups.restore(raw);
    var ok = false;
    try {
      final tasks = (await (await AppDb.db).query(
        'tasks',
        where: 'done=0 AND start_time IS NOT NULL',
      )).map(Task.fromMap);
      ok =
          await Backups.channel.invokeMethod<bool>('reset', [
            for (final t in tasks)
              {
                'id': t.id,
                'title': t.title,
                'when': '${t.date} ${t.startTime}',
              },
          ]) ??
          false;
    } catch (_) {
      ok = false;
    } finally {
      await styles.load();
      await palette.load();
      if (mounted) {
        message(ok ? '恢复完成' : '已恢复数据，请复查系统通知和提醒。');
        widget.onRestore();
      }
    }
  }

  Future<void> snapshots() async {
    final list = await Backups.files();
    if (!mounted) return;
    if (list.isEmpty) {
      message('还没有本地备份');
      return;
    }
    final file = await showModalBottomSheet<File>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final f in list)
              ListTile(
                title: Text(
                  f.uri.pathSegments.last
                      .replaceAll('.json', '')
                      .replaceAll('T', ' '),
                ),
                trailing: const Icon(Icons.restore),
                onTap: () => Navigator.pop(c, f),
              ),
          ],
        ),
      ),
    );
    if (file != null && mounted) await restore(file);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: AbsorbPointer(
        absorbing: saving,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
          children: [
            if (saving) const LinearProgressIndicator(),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('皮肤与外观'),
                    subtitle: Text(
                      '${context.styles.current.name} · 12 款内置 / 自定义',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SkinsPage()),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.timelapse),
                    title: const Text('时间换算设置'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SettingsEquivalentsPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('数据与迁移', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.file_upload_outlined),
                    title: const Text('导出完整备份'),
                    subtitle: const Text('计划、项目、笔记、专注记录、模板和皮肤等'),
                    onTap: () => run(export),
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('从文件恢复'),
                    onTap: () => run(() => restore()),
                  ),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('每日自动备份'),
                    subtitle: Text(
                      prefs?.getBool('backup.error') == true
                          ? '上一次备份失败，请检查存储空间。'
                          : '每天首次使用时备份，保留最近 7 份',
                    ),
                    value: prefs?.getBool('backup.enabled') ?? false,
                    onChanged: prefs == null
                        ? null
                        : (v) => run(() async {
                            await prefs!.setBool('backup.enabled', v);
                            await Backups.automatic();
                          }),
                  ),
                  ListTile(
                    leading: const Icon(Icons.restore),
                    title: const Text('查看本地副本与恢复'),
                    onTap: () => run(snapshots),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '卸载会清除本地副本。换机或重装前请导出文件，备份为明文，请存放在可信位置。系统权限、正在计时的进度和设备提醒偏好不迁移。',
                style: TextStyle(color: context.muted, fontSize: 13),
              ),
            ),
            const Card(
              child: ListTile(
                leading: Icon(Icons.widgets_outlined),
                title: Text('桌面小组件'),
                subtitle: Text('长按手机桌面空白处 → 小组件 → 选择「今日计划」。可直接勾选今日任务，注意桌面可见性。'),
              ),
            ),
            const SizedBox(height: 20),
            const Center(child: Text('计划与专注  ·  2.5.0')),
          ],
        ),
      ),
    );
  }
}
