import '../skin.dart';

import 'package:material_ui/material_ui.dart';

import '../models/task.dart';
import '../models/project.dart';
import '../widgets/project_picker.dart';
import '../utils/color_hash.dart';
import '../db/dao_template.dart';
import '../focus_bridge.dart';

String dayKey(DateTime day) => day.toIso8601String().split('T').first;
String dateLabel(DateTime day) {
  final now = DateTime.now();
  final name = DateUtils.isSameDay(day, now)
      ? '今天'
      : DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day + 1))
      ? '明天'
      : '周${'一二三四五六日'[day.weekday - 1]}';
  return '${day.year == now.year ? '' : '${day.year}年'}${day.month}月${day.day}日  $name';
}

Future<bool> confirm(BuildContext context, String title, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class PlanEditor extends StatefulWidget {
  final Task? task;
  final String date;
  final String? initialProject;
  const PlanEditor({
    super.key,
    required this.date,
    this.task,
    this.initialProject,
  });
  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  final stepText = TextEditingController();
  late List<Map<String, dynamic>> steps;
  void addStep() {
    if (stepText.text.trim().isEmpty) return;
    setState(() {
      steps.add({'title': stepText.text.trim(), 'done': false});
      stepText.clear();
    });
  }

  final title = TextEditingController(),
      desc = TextEditingController(),
      duration = TextEditingController(),
      project = TextEditingController(),
      labels = TextEditingController(),
      rounds = TextEditingController();
  late DateTime day;
  late int priority;
  String? start, end, error;
  bool template = false;
  late Future<List<Map<String, dynamic>>> templates = TemplateDao.list();

  @override
  void initState() {
    super.initState();
    day = DateTime.parse(widget.date);
    fill(widget.task ?? Task(title: '', date: widget.date));
  }

  void fill(Task t) {
    stepText.clear();
    steps = [for (final e in t.steps) Map<String, dynamic>.from(e)];
    title.text = t.title;
    priority = t.priority.clamp(1, 3);
    start = t.startTime;
    end = t.endTime;
    desc.text = t.description ?? '';
    duration.text = (t.expectedMinutes ?? 25).toString();
    project.text = widget.initialProject ?? t.project ?? '';
    labels.text = t.labels ?? '';
    rounds.text = t.estimatePomos?.toString() ?? '';
    error = null;
  }

  @override
  void dispose() {
    for (final c in [
      stepText,
      title,
      desc,
      duration,
      project,
      labels,
      rounds,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pick(bool first) async {
    final cur = first ? start : end;
    final value = await showTimePicker(
      context: context,
      helpText: first ? '开始时间' : '结束时间',
      initialTime: cur == null
          ? TimeOfDay.now()
          : TimeOfDay.fromDateTime(DateTime.parse('${dayKey(day)} $cur')),
    );
    if (!mounted || value == null) return;
    setState(() {
      if (first) {
        start = hhmm(value);
      } else {
        end = hhmm(value);
      }
      if (start != null && end != null && start!.compareTo(end!) < 0) {
        duration.text = DateTime.parse('${dayKey(day)} $end')
            .difference(DateTime.parse('${dayKey(day)} $start'))
            .inMinutes
            .toString();
      }
      error = null;
    });
  }

  void save() {
    final minutes = int.tryParse(duration.text.trim());
    final count = int.tryParse(rounds.text.trim());
    String? problem;
    if (title.text.trim().isEmpty) {
      problem = '请填写计划名称';
    } else if (end != null && (start == null || start!.compareTo(end!) >= 0)) {
      problem = '请先选开始时间，结束时间须晚于当天的开始时间';
    } else if (minutes == null || minutes < 1 || minutes > 1440) {
      problem = '预计用时请填写 1–1440 分钟';
    } else if (rounds.text.trim().isNotEmpty && (count == null || count < 1)) {
      problem = '预计轮数请填写正整数或留空';
    }
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    addStep();
    final task = Task(
      steps: steps,
      id: widget.task?.id,
      title: title.text.trim(),
      description: desc.text.trim(),
      priority: priority,
      project: projectName(project.text),
      labels: labels.text.trim(),
      date: dayKey(day),
      expectedMinutes: minutes,
      startTime: start,
      endTime: end,
      note: widget.task?.note,
      estimatePomos: count,
      actualPomos: widget.task?.actualPomos ?? 0,
      done: widget.task?.done ?? false,
    );
    Navigator.pop(context, (task, template));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.task == null ? '新建计划' : '编辑计划')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(onPressed: save, child: const Text('保存计划')),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        children: [
          TextField(
            key: const Key('title'),
            controller: title,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: '计划名称',
              hintText: '例如：阅读两篇文献',
            ),
          ),
          TextField(
            key: const Key('project'),
            controller: project,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '项目（可选）',
              hintText: '输入名称或选择已有项目',
              prefixIcon: Icon(
                Icons.folder_rounded,
                color: ProjectTheme.color(context, project.text),
              ),
              suffixIcon: IconButton(
                tooltip: '选择项目',
                icon: const Icon(Icons.expand_more),
                onPressed: () async {
                  FocusScope.of(context).unfocus();
                  final value = await chooseProject(
                    context,
                    initial: project.text,
                  );
                  if (mounted && value != null)
                    setState(() => project.text = value);
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (widget.task == null)
            FutureBuilder(
              future: templates,
              builder: (c, snap) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final item in snap.data ?? <Map<String, dynamic>>[])
                      InputChip(
                        label: Text(
                          item['name'] as String,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () async {
                          final task = await TemplateDao.apply(
                            item['id'] as int,
                            dayKey(day),
                          );
                          if (mounted) setState(() => fill(task));
                        },
                        onDeleted: () async {
                          if (!await confirm(context, '删除此模板？', '删除')) return;
                          await TemplateDao.delete(item['id'] as int);
                          if (mounted)
                            setState(() {
                              templates = TemplateDao.list();
                            });
                        },
                        deleteButtonTooltipMessage: '删除模板',
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 14),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: Text(dateLabel(day)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100, 12, 31),
                      initialDate: day,
                    );
                    if (mounted && d != null) setState(() => day = d);
                  },
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.schedule),
                      onPressed: () => pick(true),
                      label: Text(start ?? '开始时间'),
                    ),
                    TextButton(
                      onPressed: () => pick(false),
                      child: Text(end ?? '结束时间'),
                    ),
                    if (start != null || end != null)
                      IconButton(
                        tooltip: '清除时段',
                        onPressed: () => setState(() {
                          start = null;
                          end = null;
                        }),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                if (start != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 14),
                    child: Text(
                      '未来的开始时间会安排系统提醒',
                      style: TextStyle(color: context.muted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: duration,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '预计用时',
              suffixText: '分钟',
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('优先级  '),
              for (int i = 1; i <= 3; i++)
                ChoiceChip(
                  label: Text(['高', '中', '低'][i - 1]),
                  selected: i == priority,
                  onSelected: (_) => setState(() => priority = i),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: desc,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '说明（可选）'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: labels,
            decoration: const InputDecoration(labelText: '标签（用逗号分隔）'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: rounds,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '预计专注轮数（可选）'),
          ),
          const SizedBox(height: 14),
          Text(
            '子任务 · ${steps.where((s) => s['done'] == true).length}/${steps.length}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final step in steps)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: step['done'],
              title: Text(step['title']),
              onChanged: (v) => setState(() => step['done'] = v),
              secondary: IconButton(
                tooltip: '移除子任务',
                onPressed: () => setState(() => steps.remove(step)),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ),
          TextField(
            controller: stepText,
            key: const Key('step'),
            onSubmitted: (_) => addStep(),
            decoration: InputDecoration(
              hintText: '下一步具体做什么？',
              suffixIcon: IconButton(
                tooltip: '添加子任务',
                icon: const Icon(Icons.add),
                onPressed: addStep,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('同时保存为常用模板'),
            value: template,
            onChanged: (v) => setState(() => template = v),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
