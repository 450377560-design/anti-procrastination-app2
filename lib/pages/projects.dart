import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/app_db.dart';
import '../db/dao_focus.dart';
import '../models/task.dart';
import '../models/project.dart';
import '../utils/color_hash.dart';
import '../widgets/project_picker.dart';
import '../skin.dart';
import 'plan_editor.dart';

class ProjectInfo {
  ProjectInfo(this.name);
  String name, goal = '';
  String? deadline;
  int seconds = 0, position = 999999;
  bool archived = false;
  String get key => projectKey(name);
  final tasks = <Task>[];
  int get delays => tasks.fold(0, (n, t) => n + t.delays);
  int get done => tasks.where((t) => t.done).length;

  static Future<List<ProjectInfo>> all() async {
    final db = await AppDb.db;
    final items = <String, ProjectInfo>{};
    ProjectInfo item(String? name) => items.putIfAbsent(
      projectKey(name),
      () => ProjectInfo(projectName(name)),
    );
    for (final e in await db.query('projects')) {
      item(e['name'] as String)
        ..goal = e['goal'] as String
        ..deadline = e['deadline'] as String?
        ..archived = e['archived'] == 1
        ..position = e['position'] as int? ?? 999999;
    }
    for (final t in (await db.query(
      'tasks',
      orderBy: 'done,date,start_time',
    )).map(Task.fromMap)) {
      item(t.project).tasks.add(t);
    }
    for (final r in await db.rawQuery(
      'SELECT project,SUM(${FocusDao.secondsSql}) AS seconds FROM focus_sessions WHERE end_ts IS NOT NULL GROUP BY project',
    )) {
      item(r['project'] as String?).seconds += (r['seconds'] as num).toInt();
    }
    return items.values.toList()..sort((a, b) {
      if (a.key.isEmpty || b.key.isEmpty) return a.key.compareTo(b.key) * -1;
      final p = a.position.compareTo(b.position);
      return p != 0 ? p : a.name.compareTo(b.name);
    });
  }

  Map<String, Object?> get data => {
    'key': key,
    'name': name,
    'goal': goal,
    'deadline': deadline,
    'archived': archived ? 1 : 0,
    'position': position,
  };

  Future<void> save(String previous) async {
    final old = projectKey(previous);
    final db = await AppDb.db;
    await db.transaction((tx) async {
      if (previous.isNotEmpty && previous != name) {
        await tx.delete('projects', where: 'key=?', whereArgs: [old]);
        // A project rename changes the name of the same project. Moving a single
        // task, in contrast, never rewrites a past session.
        for (final table in ['tasks', 'focus_sessions', 'templates']) {
          for (final row in await tx.query(
            table,
            columns: ['id', table == 'templates' ? 'payload' : 'project'],
          )) {
            final map = table == 'templates'
                ? jsonDecode(row['payload'] as String)
                : row;
            if (projectKey(map['project'] as String?) != old) continue;
            await tx.update(
              table,
              table == 'templates'
                  ? {
                      'payload': jsonEncode({...map as Map, 'project': name}),
                    }
                  : {'project': name},
              where: 'id=?',
              whereArgs: [row['id']],
            );
          }
        }
      }
      if (await tx.update('projects', data, where: 'key=?', whereArgs: [key]) ==
          0)
        await tx.insert('projects', data);
    });
    if (old.isNotEmpty && old != key) {
      final prefs = await SharedPreferences.getInstance();
      final color =
          prefs.getString('projectColor.$old') ??
          projectPalette.entries
              .firstWhere((e) => e.value == colorFromString(previous))
              .key;
      await prefs.setString('projectColor.$key', color);
      await prefs.remove('projectColor.$old');
    }
  }
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.onDay});
  final ValueChanged<DateTime> onDay;
  @override
  State<ProjectsPage> createState() => _ProjectsState();
}

class _ProjectsState extends State<ProjectsPage> {
  late Future<List<ProjectInfo>> items = ProjectInfo.all();
  bool archive = false;
  void refresh() {
    if (mounted) setState(() => items = ProjectInfo.all());
  }

  Future<void> edit(ProjectInfo? p) async {
    final result = await Navigator.push<ProjectInfo>(
      context,
      MaterialPageRoute(
        builder: (_) => ProjectForm(p: p, others: items),
      ),
    );
    if (result == null || !mounted) return;
    await result.save(p?.name ?? '');
    if (mounted) {
      setState(() => archive = result.archived);
      refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('项目中心'),
        actions: [
          IconButton(
            tooltip: '新建项目',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () => edit(null),
          ),
        ],
      ),
      body: Column(
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('进行中')),
              ButtonSegment(value: true, label: Text('已归档')),
            ],
            selected: {archive},
            onSelectionChanged: (value) =>
                setState(() => archive = value.first),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              archive ? '归档不删除任务或关闭提醒' : '点项目看全部日期，长按手柄排序',
              style: TextStyle(color: context.muted),
            ),
          ),
          Expanded(
            child: FutureBuilder(
              future: items,
              builder: (c, snap) {
                if (snap.hasError)
                  return TextButton(
                    onPressed: refresh,
                    child: const Text('加载失败，点击重试'),
                  );
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                final visible = snap.data!
                    .where((p) => p.archived == archive)
                    .toList();
                if (visible.isEmpty)
                  return Center(
                    child: archive
                        ? const Text('暂无归档')
                        : FilledButton(
                            onPressed: () => edit(null),
                            child: const Text('创建第一个项目'),
                          ),
                  );
                return ReorderableListView.builder(
                  itemCount: visible.length,
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onReorderItem: (from, to) async {
                    visible.insert(to, visible.removeAt(from));
                    final db = await AppDb.db;
                    final batch = db.batch();
                    for (int j = 0; j < visible.length; j++) {
                      final p = visible[j];
                      if (p.key.isEmpty) continue;
                      p.position = j;
                      batch.rawInsert(
                        'INSERT OR REPLACE INTO projects(key,name,goal,deadline,archived,position) VALUES (?,?,?,?,?,?)',
                        p.data.values.toList(),
                      );
                    }
                    await batch.commit(noResult: true);
                    refresh();
                  },
                  itemBuilder: (c, i) {
                    final p = visible[i],
                        accent = ProjectTheme.color(c, p.name);
                    return Padding(
                      key: ValueKey(p.key),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          leading: Icon(Icons.folder_rounded, color: accent),
                          title: Text(
                            p.name.isEmpty ? '未分组' : p.name,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: accent,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (p.goal.isNotEmpty) Text(p.goal),
                                if (p.deadline != null)
                                  Text('截止 ${p.deadline}'),
                                Text(
                                  '完成 ${p.done}/${p.tasks.length} · 延期 ${p.delays} 次 · 专注 ${p.seconds ~/ 60} 分',
                                ),
                                const SizedBox(height: 8),
                                LinearProgressIndicator(
                                  value: p.tasks.isEmpty
                                      ? 0
                                      : p.done / p.tasks.length,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                          trailing: p.key.isEmpty
                              ? null
                              : ReorderableDelayedDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 14),
                                    child: Icon(Icons.drag_handle),
                                  ),
                                ),
                          children: [
                            if (p.key.isNotEmpty)
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: () => edit(p),
                                    child: const Text('编辑项目'),
                                  ),
                                  TextButton(
                                    onPressed: () => chooseColor(c, p.name),
                                    child: const Text('配色'),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      p.archived = !p.archived;
                                      await p.save(p.name);
                                      refresh();
                                    },
                                    child: Text(archive ? '恢复项目' : '归档'),
                                  ),
                                ],
                              ),
                            for (final t in p.tasks)
                              ListTile(
                                leading: Icon(
                                  t.done
                                      ? Icons.check_circle
                                      : Icons.circle_outlined,
                                  color: accent,
                                ),
                                title: Text(t.title),
                                subtitle: Text(
                                  '${t.date}  ·  子任务 ${t.finishedSteps}/${t.steps.length}${t.delays > 0 ? '  ·  延期 ${t.delays} 次' : ''}',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () =>
                                    widget.onDay(DateTime.parse(t.date)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ProjectForm extends StatefulWidget {
  const ProjectForm({super.key, this.p, required this.others});
  final ProjectInfo? p;
  final Future<List<ProjectInfo>> others;
  @override
  State<ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<ProjectForm> {
  late String name = widget.p?.name ?? '', goal = widget.p?.goal ?? '';
  late String? due = widget.p?.deadline;
  String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.p == null ? '新建项目' : '编辑项目')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        TextFormField(
          initialValue: name,
          decoration: InputDecoration(labelText: '项目名称', errorText: error),
          onChanged: (s) => name = s,
        ),
        const SizedBox(height: 14),
        TextFormField(
          initialValue: goal,
          decoration: const InputDecoration(labelText: '目标（可选）'),
          maxLines: 3,
          onChanged: (v) => goal = v,
        ),
        ListTile(
          leading: const Icon(Icons.calendar_month),
          title: Text(due ?? '设置截止日期'),
          trailing: due == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => due = null),
                ),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(due ?? '') ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100, 12, 31),
            );
            if (d != null && mounted) setState(() => due = dayKey(d));
          },
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: () async {
            final others = await widget.others;
            if (!context.mounted) return;
            if (projectName(name).isEmpty ||
                others.any((p) => p != widget.p && p.key == projectKey(name))) {
              setState(() => error = '请填写不重复的项目名称');
              return;
            }
            Navigator.pop(
              context,
              ProjectInfo(projectName(name))
                ..goal = goal.trim()
                ..deadline = due
                ..archived = widget.p?.archived ?? false
                ..position = widget.p?.position ?? 999999,
            );
          },
          child: const Text('保存项目'),
        ),
      ],
    ),
  );
}
