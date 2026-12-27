import '../models/task.dart';
import '../models/project.dart';
import 'app_db.dart';

class TaskDao {
  static Future<int> insert(Task t) async {
    final db = await AppDb.db;
    return db.insert('tasks', t.toMap());
  }

  static Future<void> update(Task t) async {
    final db = await AppDb.db;
    await db.update(
      'tasks',
      t.toMap()
        ..remove('initial_day')
        ..remove('rank_day')
        ..remove('star')
        ..remove('delays')
        ..remove('actual_pomos')
        ..remove('note')
        ..remove('done'),
      where: 'id=?',
      whereArgs: [t.id],
    );
  }

  static Future<List<String>> projectNames() async {
    final db = await AppDb.db;
    final rows = await db.rawQuery('''
      SELECT project FROM tasks WHERE project IS NOT NULL AND project<>''
      GROUP BY project ORDER BY MAX(id) DESC
    ''');
    final names = <String, String>{};
    for (final row in rows) {
      final name = projectName(row['project'] as String?);
      if (name.isNotEmpty) names.putIfAbsent(projectKey(name), () => name);
    }
    for (final p in await db.query('projects')) {
      final key = p['key'] as String;
      if (p['archived'] == 1) {
        names.remove(key);
      } else {
        names[key] = p['name'] as String;
      }
    }
    return names.values.toList();
  }

  static Future<void> assignProject(List<int> ids, String name) async {
    if (ids.isEmpty) return;
    final db = await AppDb.db;
    await db.update(
      'tasks',
      {'project': projectName(name)},
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
  }

  static Future<List<Map<String, Object?>>> projectCounts(
    String start,
    String end,
  ) async {
    final db = await AppDb.db;
    return db.rawQuery(
      '''
      SELECT project,COUNT(*) AS total,SUM(COALESCE(expected_minutes,0)) AS planned,SUM(delays) AS delays, SUM(CASE WHEN done=1 THEN 1 ELSE 0 END) AS done
      FROM tasks WHERE date BETWEEN ? AND ? GROUP BY project
    ''',
      [start, end],
    );
  }

  static Future<void> saveNote(int id, String value) async {
    await (await AppDb.db).update(
      'tasks',
      {'note': value},
      where: 'id=?',
      whereArgs: [id],
    );
  }

  static Future<void> deleteMany(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await AppDb.db;
    final q =
        'DELETE FROM tasks WHERE id IN (${List.filled(ids.length, '?').join(',')})';
    await db.rawDelete(q, ids);
  }

  static Future<void> setDoneMany(List<int> ids, bool done) async {
    if (ids.isEmpty) return;
    final db = await AppDb.db;
    final q =
        'UPDATE tasks SET done=? WHERE id IN (${List.filled(ids.length, '?').join(',')})';
    await db.rawUpdate(q, [done ? 1 : 0, ...ids]);
  }

  static Future<void> toggleDone(Task t) async {
    final db = await AppDb.db;
    await db.update(
      'tasks',
      {'done': t.done ? 0 : 1},
      where: 'id=?',
      whereArgs: [t.id],
    );
  }

  static Future<List<Task>> listByDate(
    String date, {
    String sort = 'priority',
  }) async {
    final db = await AppDb.db;
    String orderBy = 'done, priority, start_time IS NULL, start_time, id';
    if (sort == 'time')
      orderBy = 'done, start_time IS NULL, start_time, priority, id';
    if (sort == 'manual')
      orderBy =
          'done, rank_day IS NULL, rank_day, start_time IS NULL,start_time,id';
    final rows = await db.query(
      'tasks',
      where: 'date=?',
      whereArgs: [date],
      orderBy: orderBy,
    );
    return rows.map(Task.fromMap).toList();
  }

  static Future<bool> markStar(Task task) async {
    final db = await AppDb.db;
    return await db.rawUpdate(
          """
      UPDATE tasks SET star=1-star WHERE id=? AND date=? AND
      (star=1 OR (SELECT COUNT(*) FROM tasks WHERE date=? AND star=1)<3)
    """,
          [task.id, task.date, task.date],
        ) ==
        1;
  }

  static Future<void> reorder(List<Task> ordered) async {
    final db = await AppDb.db;
    final batch = db.batch();
    for (int i = 0; i < ordered.length; i++) {
      batch.update(
        'tasks',
        {'rank_day': i},
        where: 'id=? AND date=?',
        whereArgs: [ordered[i].id, ordered[i].date],
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<void> moveOne(Task t, String date) async {
    await (await AppDb.db).update(
      'tasks',
      {'date': date},
      where: 'id=?',
      whereArgs: [t.id],
    );
  }

  static Future<int> moveUnfinishedToTomorrow(String date) async {
    final db = await AppDb.db;
    final today = DateTime.parse(date);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    return db.rawUpdate('UPDATE tasks SET date=? WHERE date=? AND done=0', [
      '${tomorrow.year.toString().padLeft(4, '0')}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}',
      date,
    ]);
  }

  static Future<Map<String, int>> completionByDay(int days) async {
    final db = await AppDb.db;
    final start = DateTime.now().subtract(Duration(days: days - 1));
    final startStr =
        '${start.year.toString().padLeft(4, '0')}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}';
    final rows = await db.rawQuery(
      '''
      SELECT date,
             SUM(CASE WHEN done=1 THEN 1 ELSE 0 END)*100/COUNT(*) AS rate
      FROM tasks
      WHERE date>=?
      GROUP BY date
      ORDER BY date
    ''',
      [startStr],
    );
    final map = <String, int>{};
    for (final r in rows) {
      map[r['date'] as String] = (r['rate'] as num).round();
    }
    return map;
  }

  static Future<Map<String, Map<String, int>>> countsByDateRange(
    String startDate,
    String endDate,
  ) async {
    final db = await AppDb.db;
    final rows = await db.rawQuery(
      '''
      SELECT date,
             COUNT(*) AS total,
             SUM(CASE WHEN done=1 THEN 1 ELSE 0 END) AS done
      FROM tasks
      WHERE date>=? AND date<=?
      GROUP BY date
      ORDER BY date
    ''',
      [startDate, endDate],
    );
    final map = <String, Map<String, int>>{};
    for (final r in rows) {
      map[r['date'] as String] = {
        'total': (r['total'] as int?) ?? 0,
        'done': (r['done'] as int?) ?? 0,
      };
    }
    return map;
  }

  // 导出：在日期范围内所有“已完成”的任务
  static Future<List<Task>> completedInRange(DateTime from, DateTime to) async {
    final db = await AppDb.db;
    String d(DateTime x) =>
        '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    final rows = await db.query(
      'tasks',
      where: 'date>=? AND date<=? AND done=1',
      whereArgs: [d(from), d(to)],
      orderBy: 'date ASC, priority ASC, start_time ASC',
    );
    return rows.map(Task.fromMap).toList();
  }
}
