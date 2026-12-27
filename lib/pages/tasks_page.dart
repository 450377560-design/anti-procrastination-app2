import '../skin.dart';

import 'dart:io';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/dao_task.dart';
import '../db/backups.dart';
import '../db/dao_template.dart';
import '../models/task.dart';
import '../models/project.dart';
import '../utils/color_hash.dart';
import '../widgets/plan_calendar.dart';
import '../widgets/project_picker.dart';
import '../notify/notification_service.dart';
import 'task_note_page.dart';
import 'plan_editor.dart';

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.onFocus, required this.onQuick});
  final ValueChanged<Task> onFocus, onQuick;
  @override
  State<TasksPage> createState() => TasksPageState();
}

class TasksPageState extends State<TasksPage> with WidgetsBindingObserver {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  DateTime _lastToday = DateUtils.dateOnly(DateTime.now());
  String get _date => dayKey(_day);
  String _sort = 'project';
  static const views = {
    'project': '项目',
    'time': '时间',
    'priority': '优先级',
    'manual': '手动',
  };
  final _expandedDone = <String>{};
  final _collapsed = <String>{};
  final _selected = <int>{};
  final _scroll = ScrollController();
  late Future<List<Task>> _pending;
  late Future<void> _ready;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ready = _seed();
    _pending = _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final day = DateUtils.dateOnly(DateTime.now());
    if (day != _lastToday && _day == _lastToday) selectDate(day);
    _lastToday = day;
    refresh();
  }

  Future<void> _seed() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString('plan.view');
    _sort = mode != null && views.containsKey(mode) ? mode : 'project';
    if (prefs.getBool('templatesSeeded') != true) {
      await TemplateDao.seedDefaults(_date);
      await prefs.setBool('templatesSeeded', true);
    }
  }

  Future<List<Task>> _load() async {
    await _ready;
    if (Platform.isAndroid) {
      Backups.channel.invokeMethod<void>('widgets').catchError((_) {});
    }
    return TaskDao.listByDate(_date, sort: _sort == 'project' ? 'time' : _sort);
  }

  void refresh() {
    if (mounted)
      setState(() {
        _pending = _load();
      });
  }

  void restored() {
    _ready = _seed();
    selectDate(DateTime.now());
  }

  void selectDate(DateTime date) {
    if (date.year < 2000 || date.year > 2100) return;
    _selected.clear();
    _expandedDone.clear();
    _collapsed.clear();
    _day = DateUtils.dateOnly(date);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    refresh();
  }

  void _message(String text) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit([Task? t, String? project]) async {
    final result = await Navigator.push<(Task, bool)>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PlanEditor(task: t, date: _date, initialProject: project),
      ),
    );
    if (!mounted || result == null) return;
    final (task, template) = result;
    await _write(() async {
      if (task.id == null) {
        task.id = await TaskDao.insert(task);
      } else {
        await TaskDao.update(task);
      }
      if (task.date != _date) _collapsed.clear();
      _collapsed.remove(projectKey(task.project));
      _day = DateTime.parse(task.date);
      if (template) await TemplateDao.saveTemplate(task.title, task);
      return [task];
    });
  }

  Future<void> _write(
    Future<List<Task>> Function() change, {
    bool remove = false,
  }) async {
    if (_saving) {
      _message('正在保存上一项更改，请稍后再试。');
      return;
    }
    setState(() => _saving = true);
    try {
      final changed = await change();
      _selected.clear();
      refresh();
      try {
        bool ok = true;
        for (final t in changed) {
          if (!await NotificationService.update(t, remove: remove)) ok = false;
        }
        if (!ok) _message('计划已保存，请在系统设置中开启通知。');
      } catch (_) {
        _message('计划已保存，但系统提醒未能更新。');
      }
    } catch (_) {
      _message('更改未能全部保存，请检查后重试。');
      refresh();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pick() async {
    final date = await showPlanCalendar(context, _day);
    if (mounted && date != null) selectDate(date);
  }

  Future<void> _changeView(String mode) async {
    if (_sort == mode) return;
    _sort = mode;
    refresh();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('plan.view', mode);
  }

  Future<void> _assign(List<Task> chosen) async {
    final name = await chooseProject(context, count: chosen.length);
    if (name == null || !mounted || _saving) return;
    setState(() => _saving = true);
    try {
      await TaskDao.assignProject([for (final task in chosen) task.id!], name);
      _collapsed.remove(projectKey(name));
      _selected.clear();
      refresh();
      _message('已将 ${chosen.length} 项计划移至「${name.isEmpty ? "未分组" : name}」');
    } catch (_) {
      _message('项目未能更改，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _move(List<Task> list) async {
    final items = list.where((t) => !t.done).toList();
    final next = DateTime(_day.year, _day.month, _day.day + 1);
    if (next.year > 2100) {
      _message('日期超出可选范围');
      return;
    }
    if (items.isEmpty) {
      _message('当天没有未完成的计划');
      return;
    }
    if (!await confirm(
          context,
          '把 ${items.length} 项未完成计划移至${dateLabel(next)}？',
          '移至次日',
        ) ||
        !mounted)
      return;
    await _write(() async {
      await TaskDao.moveUnfinishedToTomorrow(items.first.date);
      _collapsed.clear();
      _day = next;
      for (final t in items) {
        t.date = dayKey(next);
      }
      return items;
    });
  }

  Future<void> _setDone(List<Task> list, bool done) => _write(() async {
    await TaskDao.setDoneMany(list.map((e) => e.id!).toList(), done);
    if (done && mounted) {
      HapticFeedback.lightImpact();
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(milliseconds: 1000),
              content: Row(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutBack,
                    builder: (c, v, child) =>
                        Transform.scale(scale: v, child: child),
                    child: Icon(
                      Icons.check_circle,
                      color: context.palette.onInverseSurface,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('完成了 ${list.length} 项计划'),
                ],
              ),
            ),
          );
      }
    }

    for (final t in list) {
      t.done = done;
    }
    return list;
  });
  Future<void> _delete(List<Task> items) async {
    if (!await confirm(context, '删除 ${items.length} 项计划及对应笔记？', '删除') ||
        !mounted)
      return;
    await _write(() async {
      await TaskDao.deleteMany(items.map((e) => e.id!).toList());
      return items;
    }, remove: true);
  }

  Future<void> _note(Task t) async {
    final value = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => TaskNotePage(task: t)),
    );
    if (!mounted || value == null) return;
    await TaskDao.saveNote(t.id!, value);
    refresh();
  }

  Future<void> _exportDialog() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('导出已完成任务'),
        children: [
          SimpleDialogOption(
            child: const Text('近 7 天'),
            onPressed: () => Navigator.pop(c, '7'),
          ),
          SimpleDialogOption(
            child: const Text('近 30 天'),
            onPressed: () => Navigator.pop(c, '30'),
          ),
          SimpleDialogOption(
            child: const Text('本月'),
            onPressed: () => Navigator.pop(c, 'month'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == null) return;

    DateTime from, to;
    final now = DateTime.now();
    if (choice == 'month') {
      from = DateTime(now.year, now.month, 1);
      to = DateTime(now.year, now.month + 1, 0); // 本月最后一天
    } else {
      final days = int.parse(choice);
      from = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: days - 1));
      to = DateTime(now.year, now.month, now.day);
    }

    final tasks = await TaskDao.completedInRange(from, to);
    if (tasks.isEmpty) {
      _message('所选时段内还没有已完成的计划');
      return;
    }
    String cell(String? text) =>
        (text ?? '').replaceAll('|', r'\|').replaceAll('\n', '<br/>');
    final buf = StringBuffer()
      ..writeln('# 已完成任务导出')
      ..writeln(
        '时间范围：${DateFormat('yyyy-MM-dd').format(from)} ~ ${DateFormat('yyyy-MM-dd').format(to)}',
      )
      ..writeln()
      ..writeln('| 日期 | 标题 | 项目 | 时段 | 笔记 |')
      ..writeln('|---|---|---|---|---|');

    for (final t in tasks) {
      final slot = (t.startTime != null || t.endTime != null)
          ? '${t.startTime ?? "--"}-${t.endTime ?? "--"}'
          : '';
      final note = cell(t.note);
      buf.writeln(
        '| ${t.date} | ${cell(t.title)} | ${cell(t.project)} | $slot | ${note.isEmpty ? "" : note} |',
      );
    }

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/tasks_export_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.md',
    );
    await file.writeAsString(buf.toString());

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: '完成任务导出'),
    );
  }

  void _toggle(Task t) => setState(() {
    if (!_selected.add(t.id!)) _selected.remove(t.id);
  });
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final multi = _selected.isNotEmpty;
    return FutureBuilder<List<Task>>(
      future: _pending,
      builder: (c, snap) {
        final ready = snap.connectionState == ConnectionState.done;
        final list =
            snap.data?.where((t) => t.date == _date).toList() ?? <Task>[];
        final chosen = list.where((t) => _selected.contains(t.id)).toList();
        final count = list.where((t) => t.done).length;
        final remaining = list
            .where((t) => !t.done)
            .fold(0, (n, t) => n + (t.expectedMinutes ?? 0));
        return Scaffold(
          appBar: AppBar(
            leading: multi
                ? IconButton(
                    tooltip: '退出多选',
                    onPressed: () => setState(_selected.clear),
                    icon: const Icon(Icons.close),
                  )
                : null,
            title: Text(
              multi ? '已选 ${_selected.length}' : '我的计划',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: multi
                ? [
                    IconButton(
                      tooltip: '移至项目',
                      onPressed: chosen.isEmpty ? null : () => _assign(chosen),
                      icon: const Icon(Icons.drive_file_move_outline),
                    ),
                    IconButton(
                      tooltip: '标记完成',
                      onPressed: chosen.isEmpty
                          ? null
                          : () => _setDone(chosen, true),
                      icon: const Icon(Icons.check_circle_outline),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '更多操作',
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'undo', child: Text('恢复待办')),
                        PopupMenuItem(value: 'delete', child: Text('删除所选')),
                      ],
                      onSelected: (v) => v == 'undo'
                          ? _setDone(chosen, false)
                          : _delete(chosen),
                    ),
                  ]
                : [
                    if ((ready || snap.hasData) && !snap.hasError)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: _saving ? null : () => _edit(),
                        icon: const Icon(Icons.add, size: 20),
                        label: const Text('新建计划'),
                      ),
                    PopupMenuButton<String>(
                      tooltip: '计划选项',
                      onSelected: (v) {
                        if (v == 'move') {
                          _move(list);
                        } else if (v == 'export') {
                          _exportDialog();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'move',
                          child: Text('未完成移至次日'),
                        ),
                        const PopupMenuItem(
                          value: 'export',
                          child: Text('导出已完成任务'),
                        ),
                      ],
                    ),
                  ],
          ),
          body: snap.hasError
              ? Center(
                  child: FilledButton(
                    onPressed: () {
                      _ready = _seed();
                      refresh();
                    },
                    child: const Text('计划加载失败，点击重试'),
                  ),
                )
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 28),
                  children: [
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final d in [now, tomorrow])
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(d == now ? '今天' : '明天'),
                            selected: DateUtils.isSameDay(d, _day),
                            onSelected: (_) => selectDate(d),
                          ),
                        ActionChip(
                          avatar: const Icon(
                            Icons.calendar_month_outlined,
                            size: 19,
                          ),
                          label: const Text('月历'),
                          tooltip: '选择日期',
                          onPressed: _pick,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: context.tint,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Stack(
                        children: [
                          const Positioned.fill(child: SkinBanner()),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 10, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Material(
                                  color: Colors.transparent,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: _pick,
                                          child: Text(
                                            dateLabel(_day),
                                            style: const TextStyle(
                                              fontSize: 19,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                      for (final i in [-1, 1])
                                        IconButton.filledTonal(
                                          tooltip: i < 0 ? '前一天' : '后一天',
                                          icon: Icon(
                                            i < 0
                                                ? Icons.chevron_left
                                                : Icons.chevron_right,
                                          ),
                                          onPressed: () => selectDate(
                                            DateTime(
                                              _day.year,
                                              _day.month,
                                              _day.day + i,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  !ready && !snap.hasData
                                      ? '读取中…'
                                      : list.isEmpty
                                      ? '还没有计划'
                                      : '已完成 $count   ·   未完成 ${list.length - count}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                FractionallySizedBox(
                                  widthFactor: .52,
                                  child: LinearProgressIndicator(
                                    value: list.isEmpty
                                        ? 0
                                        : count / list.length,
                                    minHeight: 6,
                                    borderRadius: BorderRadius.circular(5),
                                    backgroundColor: context.card,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  list.isEmpty
                                      ? '从一件小事开始'
                                      : count == list.length
                                      ? '全部完成'
                                      : remaining == 0
                                      ? '尚未设置预计用时'
                                      : '待办预计 $remaining 分钟',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: context.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (list.isEmpty && ready)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Column(
                          children: [
                            Icon(
                              Icons.playlist_add_check_circle_outlined,
                              size: 44,
                              color: context.teal,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              '这一天想做什么？',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 19,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '点「新建计划」写下任务，也可以套用模板。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.muted),
                            ),
                            TextButton.icon(
                              onPressed: () => _edit(),
                              icon: const Icon(
                                Icons.dashboard_customize_outlined,
                              ),
                              label: const Text('从模板开始'),
                            ),
                          ],
                        ),
                      ),
                    if (list.isNotEmpty) ...[
                      if (!multi)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _priorities(list),
                        ),
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: context.tint,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Row(
                          children: [
                            for (final view in views.entries)
                              Expanded(
                                child: Semantics(
                                  selected: view.key == _sort,
                                  button: true,
                                  child: Material(
                                    borderRadius: BorderRadius.circular(12),
                                    color: view.key == _sort
                                        ? context.card
                                        : Colors.transparent,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => _changeView(view.key),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 9,
                                        ),
                                        child: Text(
                                          view.value,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: view.key == _sort
                                                ? context.teal
                                                : context.muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_sort == 'project')
                        for (final group in ProjectGroup.collect(list))
                          _section(group, multi)
                      else
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: _rows(list, multi),
                        ),
                      const SizedBox(height: 10),
                      if (!multi)
                        Text(
                          _sort == 'manual' ? '长按右侧手柄拖动排序' : '右滑完成，左滑顺延，长按多选',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: context.muted),
                        ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Future<void> _star(Task t) async {
    if (!await TaskDao.markStar(t)) {
      _message('每天最多选三件要事，请先取消一项。');
      return;
    }
    refresh();
  }

  Future<void> _postpone(Task t) async {
    final date = dayKey(DateTime(_day.year, _day.month, _day.day + 1));
    if (date.compareTo('2100-12-31') > 0) return;
    await _write(() async {
      await TaskDao.moveOne(t, date);
      t.date = date;
      _message('已顺延至 $date');
      return [t];
    });
  }

  Widget _priorities(List<Task> list) {
    final top = list.where((t) => t.star);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.star_rounded, color: context.teal),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${DateUtils.isSameDay(_day, DateTime.now()) ? '今日' : '当日'}三件事  ·  ${top.length}/3',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: '选择三件事',
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () => _chooseTop(list),
                ),
              ],
            ),
            for (final t in top)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  t.done ? Icons.check_circle : Icons.circle_outlined,
                  color: ProjectTheme.color(context, projectName(t.project)),
                ),
                title: Text(
                  t.title,
                  style: TextStyle(
                    decoration: t.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                trailing: t.done
                    ? null
                    : TextButton(
                        onPressed: () => widget.onQuick(t),
                        child: const Text('先做 5 分钟'),
                      ),
                onTap: () => _edit(t),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseTop(List<Task> list) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final n = list.where((t) => t.star).length;
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Text('最重要的三件事 · $n/3', style: Theme.of(c).textTheme.titleLarge),
                for (final t in list)
                  CheckboxListTile(
                    title: Text(t.title),
                    subtitle: Text(
                      projectName(t.project).isEmpty
                          ? '未分组'
                          : projectName(t.project),
                    ),
                    value: t.star,
                    onChanged: (!t.star && n >= 3)
                        ? null
                        : (v) async {
                            if (await TaskDao.markStar(t) && c.mounted)
                              update(() => t.star = v!);
                          },
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('完成选择'),
                ),
              ],
            ),
          );
        },
      ),
    );
    refresh();
  }

  Widget _rows(List<Task> items, bool multi, {Color? accent}) {
    final todo = items.where((t) => !t.done).toList();
    final done = items.where((t) => t.done).toList();
    final tag = accent == null
        ? 'all'
        : 'group:${projectKey(items.first.project)}';
    final opened = multi || _expandedDone.contains(tag);
    Widget row(Task t) => Material(
      key: ValueKey(t.id),
      color: context.card,
      child: _tile(
        t,
        multi,
        accent ?? ProjectTheme.color(context, projectName(t.project)),
      ),
    );
    return Column(
      children: [
        if (_sort == 'manual' && !multi)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: todo.length,
            itemBuilder: (c, i) => Row(
              key: ValueKey('drag-${todo[i].id}'),
              children: [
                Expanded(child: row(todo[i])),
                ReorderableDelayedDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ],
            ),
            onReorderItem: (a, b) async {
              todo.insert(b, todo.removeAt(a));
              await TaskDao.reorder(todo);
              refresh();
            },
          )
        else
          for (final t in todo) ...[
            if (t != todo.first) const Divider(height: 1, indent: 42),
            row(t),
          ],
        if (done.isNotEmpty && !multi)
          ListTile(
            dense: true,
            title: Text('已完成 · ${done.length}'),
            trailing: Icon(opened ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() {
              if (opened) {
                _expandedDone.remove(tag);
              } else {
                _expandedDone.add(tag);
              }
            }),
          ),
        if (opened)
          for (final t in done) row(t),
      ],
    );
  }

  Widget _section(ProjectGroup group, bool multi) {
    final accent = ProjectTheme.color(context, group.name);
    final folded = !multi && _collapsed.contains(group.key);
    final done = group.completed;
    final minutes = group.remaining;
    final progress = '$done/${group.tasks.length} 已完成';
    return Padding(
      key: ValueKey('group-${group.key}'),
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: context.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: accent.withValues(alpha: .18)),
        ),
        child: Column(
          children: [
            Ink(
              color: accent.withValues(alpha: .095),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: multi
                          ? null
                          : () => setState(() {
                              if (folded) {
                                _collapsed.remove(group.key);
                              } else {
                                _collapsed.add(group.key);
                              }
                            }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 9,
                          horizontal: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              folded ? Icons.chevron_right : Icons.expand_more,
                              color: accent,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    group.label,
                                    style: TextStyle(
                                      color: accent,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  Text(
                                    minutes > 0
                                        ? '$progress  ·  待办 $minutes 分钟'
                                        : progress,
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!multi) ...[
                    if (group.name.isNotEmpty)
                      IconButton(
                        tooltip: '更改${group.label}颜色',
                        onPressed: () => chooseColor(context, group.name),
                        icon: Icon(
                          Icons.palette_outlined,
                          color: accent,
                          size: 20,
                        ),
                      ),
                    IconButton(
                      tooltip: '在${group.label}中新建计划',
                      onPressed: () => _edit(null, group.name),
                      icon: Icon(Icons.add, color: accent),
                    ),
                  ],
                ],
              ),
            ),
            if (!folded) _rows(group.tasks, multi, accent: accent),
          ],
        ),
      ),
    );
  }

  Widget _tile(Task t, bool multi, Color accent) {
    final info = [
      if (t.star) '要事',
      if (t.steps.isNotEmpty) '子任务 ${t.finishedSteps}/${t.steps.length}',
      if (t.delays > 0)
        '原定 ${t.original} · 延期 ${t.delays} 次 · 比原定晚 ${t.shiftedDays.clamp(0, 999999)} 天',
      if (t.startTime != null)
        [t.startTime, t.endTime].whereType<String>().join('–'),
      if (t.expectedMinutes != null) '${t.expectedMinutes} 分钟',

      if (t.priority != 2) t.priority == 1 ? '高优先级' : '低优先级',
      if (t.actualPomos > 0 || t.estimatePomos != null)
        '${t.actualPomos}${t.estimatePomos == null ? "" : "/${t.estimatePomos}"} 轮',
    ];
    final content = Ink(
      key: ValueKey('task-${t.id}'),
      decoration: BoxDecoration(
        color: _selected.contains(t.id)
            ? accent.withValues(alpha: .12)
            : Colors.transparent,
        border: Border(left: BorderSide(width: 4, color: accent)),
      ),
      child: InkWell(
        onTap: () => multi ? _toggle(t) : _edit(t),
        onLongPress: () => _toggle(t),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 2, 4, 2),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    activeColor: accent,
                    value: multi ? _selected.contains(t.id) : t.done,
                    onChanged: (b) => multi ? _toggle(t) : _setDone([t], b!),
                    semanticLabel: multi ? '多选 ${t.title}' : '完成 ${t.title}',
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_sort != 'project')
                            Text(
                              projectName(t.project).isEmpty
                                  ? '未分组'
                                  : projectName(t.project),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: accent,
                              ),
                            ),
                          Text(
                            t.title,
                            style: TextStyle(
                              color: t.done ? context.muted : context.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              decoration: t.done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (info.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                info.join('  ·  '),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.muted,
                                ),
                              ),
                            ),
                          if (t.description?.isNotEmpty == true)
                            Text(
                              t.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (t.labels?.isNotEmpty == true)
                            Text(
                              t.labels!
                                  .split(RegExp('[,，]'))
                                  .map((e) => ' #${e.trim()}')
                                  .join(),
                              style: TextStyle(color: context.muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!multi)
                    PopupMenuButton<String>(
                      tooltip: '任务选项',
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'star',
                          child: Text(t.star ? '取消要事' : '设为要事'),
                        ),
                        if (!t.done)
                          const PopupMenuItem(
                            value: 'delay',
                            child: Text('顺延一天'),
                          ),
                        const PopupMenuItem(
                          value: 'assign',
                          child: Text('移至项目'),
                        ),
                        PopupMenuItem(value: 'delete', child: Text('删除计划')),
                      ],
                      onSelected: (v) => v == 'star'
                          ? _star(t)
                          : v == 'delay'
                          ? _postpone(t)
                          : v == 'assign'
                          ? _assign([t])
                          : _delete([t]),
                    ),
                ],
              ),
              if (t.delays >= 2 && !t.done && t.steps.isEmpty && !multi)
                TextButton.icon(
                  icon: const Icon(Icons.account_tree_outlined),
                  onPressed: () => _edit(t),
                  label: const Text('已经多次顺延，拆成小步骤'),
                ),
              if (!multi)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    children: [
                      if (!t.done)
                        TextButton(
                          onPressed: () => widget.onQuick(t),
                          child: const Text('先做 5 分钟'),
                        ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: context.muted,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _note(t),
                        icon: const Icon(Icons.edit_note),
                        label: Text(t.note?.isNotEmpty == true ? '查看笔记' : '笔记'),
                      ),
                      if (!t.done)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: accent,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => widget.onFocus(t),
                          icon: const Icon(Icons.play_circle_fill_rounded),
                          label: const Text('去专注'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (multi) return content;
    return Dismissible(
      key: ValueKey('swipe-${t.id}'),
      direction: t.done
          ? DismissDirection.startToEnd
          : DismissDirection.horizontal,
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.all(16),
        color: context.tint,
        child: Text(t.done ? '恢复待办' : '完成'),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.all(16),
        color: context.tint,
        child: const Text('顺延一天'),
      ),
      confirmDismiss: (dir) async {
        if (_saving) return false;
        if (dir == DismissDirection.startToEnd) {
          await _setDone([t], !t.done);
        } else if (await confirm(context, '将「${t.title}」顺延一天？', '顺延') &&
            mounted) {
          await _postpone(t);
        }
        return false;
      },
      child: content,
    );
  }
}
