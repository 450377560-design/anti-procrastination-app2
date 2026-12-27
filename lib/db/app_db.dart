import 'package:sqflite/sqflite.dart';

class AppDb {
  static Future<Database>? _opening;

  static Future<Database> get db => _opening ??= _open();

  static Future<Database> _open() async {
    try {
      return await openDatabase(
        '${await getDatabasesPath()}/anti_procrastination_app2.db',
        version: 5,
        onCreate: (d, _) => migrate(d),
        onUpgrade: (d, _, _) => migrate(d),
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  static Future<void> close() async {
    final open = _opening;
    _opening = null;
    if (open != null) await (await open).close();
  }

  static Future<void> migrate(Database d) async {
    // Version 2 sometimes contains only the timer tables.
    await d.execute('''CREATE TABLE IF NOT EXISTS tasks(
      id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, date TEXT NOT NULL,
      priority INTEGER DEFAULT 2, done INTEGER DEFAULT 0, description TEXT,
      start_time TEXT, end_time TEXT, expected_minutes INTEGER, labels TEXT,
      project TEXT, estimate_pomos INTEGER, actual_pomos INTEGER DEFAULT 0, note TEXT
    )''');
    await d.execute('''CREATE TABLE IF NOT EXISTS templates(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, payload TEXT NOT NULL
    )''');

    await d.execute('''
          CREATE TABLE IF NOT EXISTS focus_sessions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start_ts INTEGER,
            end_ts INTEGER,
            planned_minutes INTEGER,
            actual_minutes INTEGER,
            completed INTEGER,
            task_id INTEGER
          )
        ''');

    // 打断记录表
    await d.execute('''
          CREATE TABLE IF NOT EXISTS interruptions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER,
            ts INTEGER,
            reason TEXT
          )
        ''');

    // 休息时长表（暂停累加）
    await d.execute('''
          CREATE TABLE IF NOT EXISTS focus_rest(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER,
            ts INTEGER,
            seconds INTEGER
          )
        ''');

    Future<void> extend(String table, Map<String, String> fields) async {
      final cols = await d.rawQuery('PRAGMA table_info($table)');
      for (final f in fields.entries) {
        if (!cols.any((c) => c['name'] == f.key)) {
          await d.execute('ALTER TABLE $table ADD COLUMN ${f.key} ${f.value}');
        }
      }
    }

    await extend('tasks', {
      'initial_day': 'TEXT',
      'delays': 'INTEGER NOT NULL DEFAULT 0',
      'star': 'INTEGER NOT NULL DEFAULT 0',
      'rank_day': 'INTEGER',
      'steps': "TEXT NOT NULL DEFAULT '[]'",
      'estimate_pomos': 'INTEGER',
      'actual_pomos': 'INTEGER DEFAULT 0',
      'note': 'TEXT',
      'project': 'TEXT',
      'labels': 'TEXT',
      'description': 'TEXT',
      'expected_minutes': 'INTEGER',
      'start_time': 'TEXT',
      'end_time': 'TEXT',
      'priority': 'INTEGER DEFAULT 2',
      'done': 'INTEGER DEFAULT 0',
    });
    await d.execute(
      'UPDATE tasks SET initial_day=date WHERE initial_day IS NULL',
    );
    await d.execute("""CREATE TABLE IF NOT EXISTS projects(
      key TEXT PRIMARY KEY,name TEXT NOT NULL,goal TEXT NOT NULL DEFAULT '',
      deadline TEXT,archived INTEGER NOT NULL DEFAULT 0,position INTEGER)""");
    // All date edits (including a whole-day move) use the same rule. A star belongs to one day.
    await d.execute(
      """CREATE TRIGGER IF NOT EXISTS track_move AFTER UPDATE OF date ON tasks
      WHEN NEW.date<>OLD.date BEGIN
        UPDATE tasks SET delays=OLD.delays+(NEW.date>OLD.date),rank_day=NULL,star=0 WHERE id=OLD.id;
      END""",
    );
    await extend('focus_sessions', {
      'token': 'TEXT',
      'actual_seconds': 'INTEGER',
      'task_title': 'TEXT',
      'project': 'TEXT',
      'actual_minutes': 'INTEGER',
      'completed': 'INTEGER',
      'task_id': 'INTEGER',
    });
    // Preserve the project at the time of the session, even after task deletion.
    await d.execute("""
      UPDATE focus_sessions SET project = COALESCE(
        (SELECT project FROM tasks WHERE id=focus_sessions.task_id), '')
      WHERE project IS NULL
    """);
    await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS by_token ON focus_sessions(token)',
    );
    await d.execute('CREATE INDEX IF NOT EXISTS by_day ON tasks(date)');
    await d.execute(
      'CREATE INDEX IF NOT EXISTS by_end ON focus_sessions(end_ts)',
    );
  }
}
