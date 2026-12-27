import '../skin.dart';

import 'package:material_ui/material_ui.dart';

import '../models/project.dart';
import '../utils/color_hash.dart';

class ProjectSummary extends StatelessWidget {
  const ProjectSummary({super.key, required this.items});
  final List<ProjectWeek> items;

  @override
  Widget build(BuildContext context) {
    final total = items.fold(0, (n, row) => n + row.seconds);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '本周项目',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 4),
            Text(
              '计划完成数 / 总数 · 实际专注占比',
              style: TextStyle(color: context.muted, fontSize: 13),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '预计 ${items.fold<int>(0, (a, p) => a + p.planned)} 分 · 实际 ${total ~/ 60} 分 · 延期 ${items.fold<int>(0, (a, p) => a + p.delays)} 次',
              ),
            ),
            if (total > 0)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    children: [
                      for (final p in items)
                        if (p.seconds > 0)
                          Expanded(
                            flex: p.seconds,
                            child: Container(
                              height: 10,
                              color: ProjectTheme.color(context, p.name),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            for (final p in items)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_rounded,
                      color: ProjectTheme.color(context, p.name),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name.isEmpty ? '未分组' : p.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '预计 ${p.planned} 分 · ${total > 0 ? (p.seconds / total * 100).round() : 0}%',
                            style: TextStyle(
                              color: context.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${p.completed}/${p.total}',
                      style: TextStyle(color: context.muted),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      p.seconds < 60
                          ? '${p.seconds} 秒'
                          : '${p.seconds ~/ 60} 分',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
