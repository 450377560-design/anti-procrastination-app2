import 'package:material_ui/material_ui.dart';

import '../db/dao_task.dart';
import '../models/project.dart';
import '../utils/color_hash.dart';
import '../focus_widgets.dart';

Future<String?> chooseProject(
  BuildContext context, {
  String initial = '',
  int? count,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (c) => _ProjectChooser(initial: initial, count: count),
);

class _ProjectChooser extends StatefulWidget {
  final String initial;
  final int? count;
  const _ProjectChooser({required this.initial, this.count});
  @override
  State<_ProjectChooser> createState() => _ProjectChooserState();
}

class _ProjectChooserState extends State<_ProjectChooser> {
  final _query = TextEditingController();
  late final projects = TaskDao.projectNames();
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = projectName(_query.text);
    final key = projectKey(query);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              Text(
                widget.count == null ? '选择项目' : '将 ${widget.count} 项计划移至',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('project-query'),
                controller: _query,
                decoration: const InputDecoration(
                  hintText: '查找或输入新项目名',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              FutureBuilder(
                future: projects,
                builder: (c, snap) {
                  final names = snap.data ?? <String>[];
                  final matching = names.where(
                    (e) => projectKey(e).contains(key),
                  );
                  final exact = names.any((e) => projectKey(e) == key);
                  return Column(
                    children: [
                      if (key.isNotEmpty && !exact)
                        ListTile(
                          leading: const Icon(
                            Icons.create_new_folder_outlined,
                            color: teal,
                          ),
                          title: Text('新建「$query」'),
                          onTap: () => Navigator.pop(context, query),
                        ),
                      if (key.isEmpty)
                        ListTile(
                          leading: const Icon(Icons.folder_off_outlined),
                          title: const Text('未分组'),
                          onTap: () => Navigator.pop(context, ''),
                        ),
                      for (final name in matching)
                        ListTile(
                          leading: Icon(
                            Icons.folder_rounded,
                            color: ProjectTheme.color(context, name),
                          ),
                          title: Text(name),
                          trailing:
                              projectKey(widget.initial) == projectKey(name)
                              ? const Icon(Icons.check, color: teal)
                              : null,
                          onTap: () => Navigator.pop(context, name),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> chooseColor(BuildContext context, String project) async {
  final palette = ProjectTheme.read(context);
  final color = palette.of(project);
  final result = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '项目颜色 · $project',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text('同一项目在所有日期使用相同颜色。', style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final entry in projectPalette.entries)
                  Semantics(
                    selected: entry.value == color,
                    button: true,
                    label: entry.key,
                    child: InkWell(
                      key: ValueKey('color-${entry.key}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.pop(c, entry.key),
                      child: SizedBox(
                        width: 72,
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Column(
                            children: [
                              CircleAvatar(
                                backgroundColor: entry.value,
                                child: entry.value == color
                                    ? const Icon(
                                        Icons.check,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(entry.key),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextButton.icon(
              onPressed: () => Navigator.pop(c, ''),
              icon: const Icon(Icons.restart_alt),
              label: const Text('恢复自动配色'),
            ),
          ],
        ),
      ),
    ),
  );
  if (result != null && context.mounted)
    await palette.set(project, result.isEmpty ? null : result);
}
