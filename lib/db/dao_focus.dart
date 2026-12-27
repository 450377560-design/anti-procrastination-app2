import 'app_db.dart';
import '../focus_bridge.dart';

class FocusDao {
  // The Android service owns live sessions, including those finished while
  // Flutter was closed. Import each completed entry exactly once.
  static Future<bool> sync(List<FocusRecord> records) async {
    if (records.isEmpty) return false;
    final db = await AppDb.db;
    return db.transaction((tx) async {
      final known = (await tx.query(
        'focus_sessions',
        columns: ['token'],
        where: 'token IN (${List.filled(records.length, '?').join(',')})',
        whereArgs: records.map((r) => r.token).toList(),
      )).map((v) => v['token']).toSet();
      bool changed = false;
      for (final r in records.reversed) {
        if (r.token.isEmpty || !known.add(r.token)) continue;
        changed = true;
        final at = r.at.millisecondsSinceEpoch;
        final id = await tx.insert('focus_sessions', {
          'start_ts': r.start,
          'end_ts': at,
          'token': r.token,
          'actual_seconds': r.seconds,
          'actual_minutes': r.seconds ~/ 60,
          'planned_minutes': r.planned,
          'task_id': r.taskId,
          'task_title': r.title,
          'project': r.project,
          'completed': r.completed ? 1 : 0,
        });
        if (r.completed && r.taskId != null) {
          await tx.rawUpdate(
            'UPDATE tasks SET actual_pomos=coalesce(actual_pomos,0)+1 WHERE id=?',
            [r.taskId],
          );
        }
        if (!r.completed)
          await tx.insert('interruptions', {
            'session_id': id,
            'ts': at,
            'reason': r.reason,
          });
        if (r.rest > 0)
          await tx.insert('focus_rest', {
            'session_id': id,
            'ts': at,
            'seconds': r.rest,
          });
      }
      return changed;
    });
  }

  static const secondsSql =
      'COALESCE(actual_seconds,actual_minutes*60,CAST(MAX(0,(end_ts-start_ts)/1000) AS INTEGER),0)';

  static Future<List<FocusRecord>> recent() async {
    final db = await AppDb.db;
    final rows = await db.rawQuery(
      '''
      SELECT end_ts AS at, $secondsSql AS seconds, completed, project, task_id AS taskId,
        COALESCE(task_title,(SELECT title FROM tasks WHERE id=f.task_id),'') AS title,
        COALESCE((SELECT reason FROM interruptions WHERE session_id=f.id LIMIT 1),'') AS reason
      FROM focus_sessions f WHERE end_ts IS NOT NULL ORDER BY end_ts DESC,id DESC LIMIT 100''',
    );
    return rows.map(FocusRecord.new).toList();
  }

  static Future<List<Map<String, Object?>>> loadSessionsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final db = await AppDb.db;
    return db.rawQuery(
      'SELECT *, $secondsSql AS seconds FROM focus_sessions WHERE end_ts BETWEEN ? AND ?',
      [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
  }

  static Future<List<Map<String, Object?>>> loadInterruptionsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final db = await AppDb.db;

    final f = from.millisecondsSinceEpoch;
    final t = to.millisecondsSinceEpoch;
    return await db.query(
      'interruptions',
      where: 'ts BETWEEN ? AND ?',
      whereArgs: [f, t],
      orderBy: 'ts ASC',
    );
  }

  /// 区间内休息秒数
  static Future<int> restSecondsBetween(DateTime from, DateTime to) async {
    final db = await AppDb.db;

    final f = from.millisecondsSinceEpoch;
    final t = to.millisecondsSinceEpoch;
    try {
      final r = await db.rawQuery(
        'SELECT COALESCE(SUM(seconds),0) AS s FROM focus_rest WHERE ts BETWEEN ? AND ?',
        [f, t],
      );
      return (r.first['s'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// 连续达成天数（当日有完成会话记 1）
  static Future<int> streakDays() async {
    final db = await AppDb.db;

    int streak = 0;
    DateTime cursor = DateTime.now();
    while (true) {
      final dayStart = DateTime(cursor.year, cursor.month, cursor.day);
      final dayEnd = dayStart
          .add(const Duration(days: 1))
          .subtract(const Duration(milliseconds: 1));
      final f = dayStart.millisecondsSinceEpoch;
      final t = dayEnd.millisecondsSinceEpoch;

      int cnt = 0;
      try {
        final r = await db.rawQuery(
          'SELECT COUNT(*) AS c FROM focus_sessions WHERE completed=1 AND end_ts BETWEEN ? AND ?',
          [f, t],
        );
        cnt = (r.first['c'] as int?) ?? 0;
      } catch (_) {
        final r = await db.rawQuery(
          'SELECT COUNT(*) AS c FROM focus_sessions WHERE end_ts IS NOT NULL AND end_ts BETWEEN ? AND ?',
          [f, t],
        );
        cnt = (r.first['c'] as int?) ?? 0;
      }

      if (cnt > 0) {
        streak += 1;
        cursor = dayStart.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return streak;
  }

  /// 积分总计：每完成一次会话 +10 分
  static Future<int> pointsTotal() async {
    final db = await AppDb.db;

    try {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM focus_sessions WHERE completed=1',
      );
      final c = (r.first['c'] as int?) ?? 0;
      return c * 10;
    } catch (_) {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM focus_sessions WHERE end_ts IS NOT NULL',
      );
      final c = (r.first['c'] as int?) ?? 0;
      return c * 10;
    }
  }

  static Future<int> minutesThisMonth() async {
    final now = DateTime.now();
    return minutesAll(DateTime(now.year, now.month));
  }

  static Future<int> minutesAll([DateTime? start]) async {
    final db = await AppDb.db;
    final result = await db.rawQuery(
      'SELECT SUM($secondsSql) AS total FROM focus_sessions WHERE end_ts >= ?',
      [start?.millisecondsSinceEpoch ?? 0],
    );
    return (result.first['total'] as num? ?? 0) ~/ 60;
  }
}
