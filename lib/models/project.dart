import 'task.dart';

String projectName(String? raw) =>
    (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
String projectKey(String? raw) => projectName(raw).toLowerCase();

class ProjectGroup {
  ProjectGroup(this.name);
  final String name;
  String get key => projectKey(name);
  String get label => name.isEmpty ? '未分组' : name;
  final tasks = <Task>[];
  int get completed => tasks.where((t) => t.done).length;
  int get remaining => tasks
      .where((t) => !t.done)
      .fold(0, (n, t) => n + (t.expectedMinutes ?? 0));

  /// Preserve the order of projects and put completed tasks last within each.
  static List<ProjectGroup> collect(Iterable<Task> tasks) {
    final groups = <String, ProjectGroup>{};
    for (final task in tasks) {
      final name = projectName(task.project);
      (groups[projectKey(name)] ??= ProjectGroup(name)).tasks.add(task);
    }
    final unassigned = groups.remove('');
    final ordered = [...groups.values, if (unassigned != null) unassigned];
    for (final group in ordered) {
      final done = group.tasks.where((t) => t.done).toList();
      group.tasks.removeWhere((t) => t.done);
      group.tasks.addAll(done);
    }
    return ordered;
  }
}

class ProjectWeek {
  ProjectWeek(this.name);
  final String name;
  int planned = 0, delays = 0, seconds = 0, total = 0, completed = 0;

  static List<ProjectWeek> summarize(
    List<Map<String, Object?>> plans,
    List<Map<String, Object?>> sessions,
  ) {
    final rows = <String, ProjectWeek>{};
    ProjectWeek row(Map<String, Object?> data) {
      final name = projectName(data['project'] as String?);
      return rows.putIfAbsent(projectKey(name), () => ProjectWeek(name));
    }

    for (final plan in plans) {
      final group = row(plan);
      group.planned += plan['planned'] as int? ?? 0;
      group.delays += plan['delays'] as int? ?? 0;
      group.total += (plan['total'] as int);
      group.completed += (plan['done'] as int);
    }
    for (final session in sessions) {
      row(session).seconds += session['seconds'] as int;
    }
    return rows.values.toList()..sort((a, b) {
      final time = b.seconds.compareTo(a.seconds);
      return time != 0 ? time : b.total.compareTo(a.total);
    });
  }
}
