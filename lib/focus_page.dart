import 'skin.dart';
import 'utils/color_hash.dart';
import 'models/project.dart';

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'focus_bridge.dart';
import 'focus_widgets.dart';
import 'sheets.dart';

import 'models/task.dart';
import 'db/dao_focus.dart';
import 'db/app_db.dart';
import 'db/backups.dart';

class FocusPage extends StatefulWidget {
  const FocusPage({
    super.key,
    required this.onNavigate,
    required this.onPick,
    required this.onChanged,
  });
  final ValueChanged<String> onNavigate;
  final VoidCallback onPick;
  final void Function(bool active, bool changed) onChanged;
  @override
  State<FocusPage> createState() => FocusPageState();
}

class FocusPageState extends State<FocusPage> with WidgetsBindingObserver {
  FocusState? _data;
  int? _taskId;
  String _title = '';
  String _project = '';
  List<FocusRecord> _history = [];
  String? _syncedToken;
  bool _starting = false;
  final _scroll = ScrollController();

  Future<void> selectTask(Task task, {bool quick = false}) async {
    if (_data == null || _busy) {
      _message('正在读取计时，请稍后再选计划');
      return;
    }
    if (!_data!.idle) {
      _message('已有一轮专注，请先继续或结束本轮');
      return;
    }
    setState(() {
      _taskId = task.id;
      _title = task.title;
      _project = projectName(task.project);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    final mins = quick ? 5 : task.expectedMinutes ?? 25;
    await _configure(mins.clamp(5, 180), _data!.lock);
    if (quick && mounted && _data?.minutes == 5 && _data!.idle) await _start();
    if (mins < 5 || mins > 180) _message('单轮专注支持 5–180 分钟，已调整本轮时长');
  }

  Future<void> _again([int? minutes]) async {
    final duration = minutes ?? await chooseMinutes(context, 25);
    if (!mounted || duration == null || _busy) return;
    await _configure(duration, _data!.lock);
    if (mounted && _data?.minutes == duration && _data!.idle) await _start();
  }

  Future<void> _start() async {
    if (_starting || _busy) return;
    _starting = true;
    try {
      await _startSelected();
    } on Exception {
      if (mounted) _message('读取关联计划失败，请重试。');
    } finally {
      _starting = false;
    }
  }

  Future<void> _startSelected() async {
    if (_taskId != null) {
      final tasks = await (await AppDb.db).query(
        'tasks',
        where: 'id=?',
        whereArgs: [_taskId],
      );
      if (!mounted) return;
      if (tasks.isEmpty || tasks.first['done'] == 1) {
        setState(() {
          _taskId = null;
          _title = '';
          _project = '';
        });
        _message('计划已删除或完成，请重新选择。');
        return;
      }
      _title = tasks.first['title'] as String;
      _project = projectName(tasks.first['project'] as String?);
    }
    await _send('startFocus', {
      'taskId': _taskId ?? 0,
      'title': _title,
      'project': _project,
    });
  }

  Timer? _pulse;
  bool _busy = false;
  bool _refreshPending = false;
  bool _failed = false;
  bool _foreground = true;
  bool _congratulate = false;
  final _elapsed = clock.stopwatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusBridge.channel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted) await _refresh();
    });
    _refresh();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _pulse?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    FocusBridge.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _refresh();
    } else {
      _pulse?.cancel();
    }
  }

  int get _seconds {
    final s = _data!;
    if (!s.running) return s.seconds;
    return ((s.remainingMs - _elapsed.elapsedMilliseconds + 999) ~/ 1000).clamp(
      0,
      s.minutes * 60,
    );
  }

  void _sync(FocusState next) {
    _pulse?.cancel();
    _elapsed
      ..reset()
      ..start();
    if (next.outcome == 'completed' &&
        (_data?.idle == false ||
            (_data == null &&
                next.records.isNotEmpty &&
                DateTime.now()
                        .difference(next.records.first.at)
                        .inMinutes
                        .abs() <
                    5))) {
      _congratulate = true;
      if (_data == null && next.records.isNotEmpty) {
        _title = next.records.first.title;
        _project = next.records.first.project;
        _taskId = next.records.first.taskId;
      }
    }
    if (!next.idle || next.outcome != 'completed') _congratulate = false;
    _data = next;
    _failed = false;
    if (!_foreground || next.paused) return;
    _pulse = Timer.periodic(Duration(seconds: next.running ? 1 : 30), (timer) {
      if (next.running && _seconds == 0) {
        timer.cancel();
        _refresh();
      } else {
        setState(() {});
      }
    });
  }

  void afterRestore() {
    _syncedToken = null;
    _title = '';
    _project = '';
    _taskId = null;
    _congratulate = false;
    _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) {
      _refreshPending = true;
      return;
    }
    await _send('state');
  }

  Future<void> _send(String method, [Map<String, Object>? args]) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      // Keep permission + action atomic: Android may resume the activity
      // before the permission result returns, causing a concurrent refresh.
      if ((method == 'startFocus' ||
              (method == 'planner' && args?['enabled'] == true)) &&
          !_data!.notifications) {
        final permission = await FocusBridge.send('permission');
        if (!mounted) return;
        _sync(permission);
        if (!permission.notifications) {
          if (method == 'planner') {
            _message('请允许通知后再开启晚间提醒。', settings: true);
            return;
          }
          _message('将继续计时，但可能没有通知提醒。', settings: true);
        }
      }
      final next = await FocusBridge.send(method, args);
      if (!mounted) return;
      _sync(next);
      if (!next.idle) {
        _taskId = next.taskId == 0 ? null : next.taskId;
        _title = next.title;
        _project = next.project;
      }
      final token = next.records.firstOrNull?.token ?? '';
      bool changed = false;
      if (_syncedToken != token) {
        changed = await FocusDao.sync(next.records);
        _history = await FocusDao.recent();
        _syncedToken = token;
      }
      if (!mounted) return;
      widget.onChanged(!next.idle, changed);
      if (method == 'state') {
        Backups.automatic();
        final route = await FocusBridge.channel.invokeMethod<String>(
          'destination',
        );
        if (mounted && route != null) widget.onNavigate(route);
      }
    } on Exception catch (e) {
      if (!mounted) return;
      if (method == 'state') {
        _failed = true;
      } else {
        _refreshPending = true;
        _message(e is PlatformException ? e.message ?? '操作失败，请重试' : '操作失败，请重试');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshPending) {
          _refreshPending = false;
          _refresh();
        }
      }
    }
  }

  void _message(String value, {bool settings = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(value),
          action: settings
              ? SnackBarAction(
                  label: '打开设置',
                  onPressed: () => _send('settings'),
                )
              : null,
        ),
      );
  }

  Future<void> _configure(int minutes, bool lock) async {
    _congratulate = false;
    await _send('configure', {'minutes': minutes, 'lock': lock});
  }

  Future<void> _editMinutes() async {
    final data = _data!;
    final value = await chooseMinutes(context, data.minutes);
    if (value != null && mounted) await _configure(value, data.lock);
  }

  Future<void> _completeTask() async {
    if (_taskId == null) return;
    final id = _taskId!;
    await (await AppDb.db).update(
      'tasks',
      {'done': 1},
      where: 'id=?',
      whereArgs: [id],
    );
    if (!mounted) return;
    widget.onChanged(false, true);
    setState(() {
      _taskId = null;
      _title = '';
      _project = '';
    });
    _message('已勾选计划');
    await FocusBridge.channel.invokeMethod<bool>('remind', {'id': id});
  }

  Future<void> _stop() async {
    final reason = await chooseReason(context);
    if (reason != null && mounted && !_data!.idle) {
      await _send('stopFocus', {
        'reason': reason,
        'success': reason == '#success',
      });
    }
  }

  Future<void> _planner(TimeOfDay time, bool on) async {
    await _send('planner', {
      'hour': time.hour,
      'minute': time.minute,
      'enabled': on,
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null || _failed) {
      return Scaffold(
        body: Center(
          child: _failed
              ? FilledButton(
                  onPressed: _busy ? null : _refresh,
                  child: const Text('读取计时失败，点此重试'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    final now = DateTime.now();
    final today = _history.where((r) => DateUtils.isSameDay(r.at, now));
    final minutes = today.fold(0, (sum, r) => sum + r.seconds) ~/ 60;
    final seconds = _seconds;
    final accent = _project.isEmpty
        ? context.teal
        : ProjectTheme.color(context, _project);
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 530),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '专注',
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                          color: context.ink,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => showRecords(context, _history),
                      icon: const Icon(Icons.history_rounded, size: 21),
                      label: const Text('专注记录'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_title.isNotEmpty || data.idle)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _project.isEmpty
                          ? Icons.event_note_rounded
                          : Icons.folder_rounded,
                      color: accent,
                    ),
                    subtitle: _project.isEmpty
                        ? null
                        : Text(
                            _project,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                    title: Text(
                      _title.isEmpty ? '关联计划（可选）' : _title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: data.idle ? widget.onPick : null,
                    trailing: !data.idle
                        ? null
                        : _title.isEmpty
                        ? const Icon(Icons.chevron_right)
                        : IconButton(
                            tooltip: '取消关联',
                            onPressed: () => setState(() {
                              _taskId = null;
                              _title = '';
                              _project = '';
                            }),
                            icon: const Icon(Icons.close),
                          ),
                  ),
                LandscapeTimer(
                  state: data,
                  seconds: seconds,
                  done: _congratulate,
                  now: now,
                  onEdit: _busy || !data.idle ? null : _editMinutes,
                ),
                const SizedBox(height: 20),
                if (data.idle) ...[
                  if (_congratulate && data.minutes == 5)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            const Text(
                              '已经开始了，还想再做一会儿吗？',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Wrap(
                              alignment: WrapAlignment.center,
                              children: [
                                TextButton(
                                  onPressed: () => _again(25),
                                  child: const Text('继续 25 分钟'),
                                ),
                                TextButton(
                                  onPressed: () => _again(),
                                  child: const Text('自定义继续'),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      setState(() => _congratulate = false),
                                  child: const Text('暂时结束'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_congratulate && _taskId != null)
                    TextButton.icon(
                      onPressed: _busy ? null : _completeTask,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('同时标记计划为已完成'),
                    ),
                  Presets(
                    minutes: data.minutes,
                    disabled: _busy,
                    onChoose: (m) => _configure(m, data.lock),
                    onCustom: _editMinutes,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy ? null : _start,
                    icon: const Icon(Icons.play_arrow_rounded, size: 28),
                    label: Text(_congratulate ? '再来一轮' : '开始专注'),
                  ),
                ] else ...[
                  LinearProgressIndicator(
                    value: 1 - seconds / (data.minutes * 60),
                    minHeight: 6,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(3),
                    semanticsLabel: '本轮进度',
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            side: const BorderSide(color: Color(0xffa6c3b9)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: _busy ? null : _stop,
                          child: const Text('结束'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _send(
                                  data.paused ? 'resumeFocus' : 'pauseFocus',
                                ),
                          icon: Icon(
                            data.paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                          label: Text(data.paused ? '继续专注' : '暂停'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 24),
                FocusOptions(
                  data: data,
                  busy: _busy,
                  onLock: (v) => _configure(data.minutes, v),
                  onTime: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: data.reminder,
                      helpText: '每天提醒我安排明天',
                      cancelText: '取消',
                      confirmText: '确定',
                    );
                    if (value != null && mounted)
                      _planner(value, data.plannerOn);
                  },
                  onPlanner: (v) => _planner(data.reminder, v),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    '今日已专注 $minutes 分钟  ·  完成 ${today.where((r) => r.completed).length} 轮',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: context.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
