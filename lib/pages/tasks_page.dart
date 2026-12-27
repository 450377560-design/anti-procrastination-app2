import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/dao_task.dart';
import '../db/dao_template.dart';
import '../focus_widgets.dart';
import '../models/task.dart';
import '../models/project.dart';
import '../utils/color_hash.dart';
import '../widgets/plan_calendar.dart';
import '../widgets/project_picker.dart';
import '../notify/notification_service.dart';
import 'task_note_page.dart';
import 'plan_editor.dart';

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.onFocus});
  final ValueChanged<Task> onFocus;
  @override
  State<TasksPage> createState() => TasksPageState();
}

class TasksPageState extends State<TasksPage> with WidgetsBindingObserver {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  DateTime _lastToday = DateUtils.dateOnly(DateTime.now());
  String get _date => dayKey(_day);
  String _sort = 'project';
  static const views = {'project': '项目', 'time': '时间', 'priority': '优先级'};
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
  }

  Future<void> _seed() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString('plan.view');
    if (mode != null && views.containsKey(mode)) _sort = mode;
    if (prefs.getBool('templatesSeeded') != true) {
      await TemplateDao.seedDefaults(_date);
      await prefs.setBool('templatesSeeded', true);
    }
  }

  Future<List<Task>> _load() async {
    await _ready;
    return TaskDao.listByDate(
      _date,
      sort: _sort == 'priority' ? 'priority' : 'time',
    );
  }

  void refresh() {
    if (mounted)
      setState(() {
        _pending = _load();
      });
  }

  void selectDate(DateTime date) {
    if (date.year < 2000 || date.year > 2100) return;
    _selected.clear();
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
                        color: tint,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Stack(
                        children: [
                          const Positioned.fill(
                            child: Image(
                              image: AssetImage('assets/lake.png'),
                              fit: BoxFit.cover,
                              alignment: Alignment(0, .55),
                              excludeFromSemantics: true,
                            ),
                          ),
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    const Color(0xffe2f3ec),
                                    const Color(0xffe2f3ec)
                                        .withValues(alpha: .93),
                                    const Color(0xffe2f3ec)
                                        .withValues(alpha: .08),
                                  ],
                                  stops: const [0, .47, 1],
                                ),
                              ),
                            ),
                          ),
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
                                    backgroundColor: Colors.white,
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
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: ink,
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
                            const Icon(
                              Icons.playlist_add_check_circle_outlined,
                              size: 44,
                              color: teal,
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
                            const Text(
                              '点「新建计划」写下任务，也可以套用模板。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: muted),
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
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: const Color(0xffe6eeec),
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
                                        ? Colors.white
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
                                                ? teal
                                                : muted,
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
                        for (final task in list)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              clipBehavior: Clip.antiAlias,
                              child: _tile(
                                task,
                                multi,
                                ProjectTheme.color(
                                  context,
                                  projectName(task.project),
                                ),
                              ),
                            ),
                          ),
                      if (!multi)
                        const Text(
                          '点按编辑，长按多选或移动到其他项目',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                    ],
                  ],
                ),
        );
      },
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
        color: Colors.white,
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
            if (!folded)
              for (final t in group.tasks) ...[
                if (t != group.tasks.first)
                  const Divider(height: 1, indent: 46, endIndent: 14),
                _tile(t, multi, accent),
              ],
          ],
        ),
      ),
    );
  }

  Widget _tile(Task t, bool multi, Color accent) {
    final info = [
      if (t.startTime != null)
        [t.startTime, t.endTime].whereType<String>().join('–'),
      if (t.expectedMinutes != null) '${t.expectedMinutes} 分钟',

      if (t.priority != 2) t.priority == 1 ? '高优先级' : '低优先级',
      if (t.actualPomos > 0 || t.estimatePomos != null)
        '${t.actualPomos}${t.estimatePomos == null ? "" : "/${t.estimatePomos}"} 轮',
    ];
    return Ink(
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
                              color: t.done ? muted : ink,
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
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: muted,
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
                              style: const TextStyle(color: muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!multi)
                    PopupMenuButton<String>(
                      tooltip: '任务选项',
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'assign', child: Text('移至项目')),
                        PopupMenuItem(value: 'delete', child: Text('删除计划')),
                      ],
                      onSelected: (v) =>
                          v == 'assign' ? _assign([t]) : _delete([t]),
                    ),
                ],
              ),
              if (!multi)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: muted,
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
  }
}
