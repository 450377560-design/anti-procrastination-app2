import 'skin.dart';
import 'utils/color_hash.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'focus_bridge.dart';

Future<int?> chooseMinutes(BuildContext context, int initial) {
  return showDialog<int>(
    context: context,
    builder: (_) => _DurationInput(initial),
  );
}

class _DurationInput extends StatefulWidget {
  final int initial;
  const _DurationInput(this.initial);
  @override
  State<_DurationInput> createState() => _DurationInputState();
}

class _DurationInputState extends State<_DurationInput> {
  late final input = TextEditingController(text: widget.initial.toString());
  String? error;
  @override
  void initState() {
    super.initState();
    input.selection = TextSelection(
      baseOffset: 0,
      extentOffset: input.text.length,
    );
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void submit() {
    final value = int.tryParse(input.text);
    if (value == null || value < 5 || value > 180) {
      setState(() => error = '请输入 5 到 180 之间的整数');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('自定义专注时长'),
    scrollable: true,
    content: TextField(
      controller: input,
      autofocus: true,
      decoration: InputDecoration(
        labelText: '时长（分钟）',
        helperText: '可选 5–180 分钟',
        errorText: error,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (_) => submit(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: submit, child: const Text('确定')),
    ],
  );
}

Future<String?> chooseReason(BuildContext context) {
  String picked = '';
  String custom = '';
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '提前结束本轮？',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: context.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '已专注的时间会保留。可选一个中断原因：',
                style: TextStyle(color: context.muted),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  for (final reason in [
                    '消息提醒',
                    '刷短视频',
                    '查看邮件',
                    '接电话/开会',
                    '生理需求',
                    '其他',
                  ])
                    ChoiceChip(
                      label: Text(reason),
                      selected: reason == picked,
                      onSelected: (v) => update(() => picked = v ? reason : ''),
                    ),
                ],
              ),
              if (picked == '其他')
                TextField(
                  maxLength: 30,
                  decoration: const InputDecoration(labelText: '其他原因'),
                  onChanged: (v) => custom = v.trim(),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  picked == '其他' && custom.isNotEmpty ? custom : picked,
                ),
                child: const Text('确认结束'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, '#success'),
                child: const Text('本轮目标已提前达成'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('返回计时页'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showRecords(BuildContext context, List<FocusRecord> records) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '专注记录',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: context.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    tooltip: '关闭',
                  ),
                ],
              ),
            ),
            if (records.isEmpty)
              Padding(
                padding: EdgeInsets.all(36),
                child: Text(
                  '完成第一轮专注后，在这里回顾你的时间。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.muted),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: records.length,
                  itemBuilder: (context, i) {
                    final r = records[i];
                    final time = hhmm(TimeOfDay.fromDateTime(r.at));
                    return ListTile(
                      leading: Icon(
                        r.completed
                            ? Icons.check_circle_rounded
                            : Icons.timelapse_rounded,
                        color: r.project.isEmpty
                            ? context.teal
                            : ProjectTheme.color(context, r.project),
                      ),
                      title: Text(
                        r.completed
                            ? '已完成'
                            : r.reason.isEmpty
                            ? '提前结束'
                            : '提前结束 · ${r.reason}',
                      ),
                      subtitle: Text(
                        '${r.project.isEmpty ? "" : "${r.project} · "}${r.title.isEmpty ? "" : "${r.title} · "}${r.at.year}/${two(r.at.month)}/${two(r.at.day)}  $time',
                      ),
                      trailing: Text(
                        clockText(r.seconds),
                        style: TextStyle(fontSize: 18, color: context.ink),
                      ),
                    );
                  },
                ),
              ),
            Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '显示最近 100 轮 · 仅存于本机',
                style: TextStyle(color: context.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
