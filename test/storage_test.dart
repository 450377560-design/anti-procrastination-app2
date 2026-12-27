import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:anti_procrastination_app2/db/app_db.dart';
import 'package:anti_procrastination_app2/db/dao_task.dart';
import 'package:anti_procrastination_app2/db/dao_focus.dart';
import 'package:anti_procrastination_app2/db/dao_template.dart';
import 'package:anti_procrastination_app2/focus_bridge.dart';
import 'package:anti_procrastination_app2/models/task.dart';

void main() {
  late Directory temp;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    temp = await Directory.systemTemp.createTemp('antipro-test');
    await databaseFactory.setDatabasesPath(temp.path);
  });
  tearDown(() async {
    await AppDb.close();
    await temp.delete(recursive: true);
  });

  test('升级 v2，保留历史和旧计划，补建模板', () async {
    final db = await openDatabase(
      '${temp.path}/anti_procrastination_app2.db',
      version: 2,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE tasks(id INTEGER PRIMARY KEY, title TEXT, date TEXT)',
        );
        await db.execute("INSERT INTO tasks VALUES (1,'原计划','2026-03-05')");
        await db.execute(
          'CREATE TABLE focus_sessions(id INTEGER PRIMARY KEY,start_ts INTEGER,end_ts INTEGER,planned_minutes INTEGER,actual_minutes INTEGER,completed INTEGER,task_id INTEGER)',
        );
        await db.execute(
          'INSERT INTO focus_sessions VALUES(1,1000,61000,25,1,0,1)',
        );
        await db.execute(
          'INSERT INTO focus_sessions VALUES(2,61000,NULL,25,NULL,0,NULL)',
        );
      },
    );
    await db.close();
    expect((await TaskDao.listByDate('2026-03-05')).single.title, '原计划');
    expect(await TemplateDao.list(), isEmpty);
    expect(await FocusDao.minutesAll(), 1);
    expect((await FocusDao.recent()).single.seconds, 60);
  });

  test('升级 v3，将旧专注关联到当时的任务项目，缺失任务不丢记录', () async {
    final db = await openDatabase(
      '${temp.path}/anti_procrastination_app2.db',
      version: 3,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE tasks(id INTEGER PRIMARY KEY, title TEXT, date TEXT, project TEXT, note TEXT)',
        );
        await db.execute(
          "INSERT INTO tasks VALUES (1,'实验','2026-03-05','催化实验','原笔记')",
        );
        await db.execute(
          'CREATE TABLE focus_sessions(id INTEGER PRIMARY KEY,start_ts INTEGER,end_ts INTEGER,planned_minutes INTEGER,actual_minutes INTEGER,completed INTEGER,task_id INTEGER)',
        );
        await db.execute(
          'INSERT INTO focus_sessions VALUES(1,1000,61000,25,1,0,1),(2,61000,121000,25,1,0,9)',
        );
      },
    );
    await db.close();
    final task = (await TaskDao.listByDate('2026-03-05')).single;
    expect(task.note, '原笔记');
    expect(task.project, '催化实验');
    await TaskDao.assignProject([1], '写作');
    await AppDb.close();
    final records = await FocusDao.recent();
    expect(records.map((r) => r.project), ['', '催化实验']);
    expect(await FocusDao.minutesAll(), 2);
  });

  test('模板、跨年改期、清掉时段、保存笔记与批量操作', () async {
    await TemplateDao.seedDefaults('2026-12-31');
    final row = (await TemplateDao.list()).firstWhere(
      (r) => r['name'] == '阅读 20min',
    );
    final task = await TemplateDao.apply(row['id'] as int, '2026-12-31');
    expect(task.expectedMinutes, 20);
    task.startTime = '14:00';
    task.id = await TaskDao.insert(task);
    await TaskDao.saveNote(task.id!, '笔记');
    task.startTime = null;
    await TaskDao.update(task);
    await TaskDao.moveUnfinishedToTomorrow(task.date);
    await AppDb.close();
    final after = (await TaskDao.listByDate('2027-01-01')).single;
    expect(after.note, '笔记');
    expect(after.startTime, isNull);
    await TaskDao.setDoneMany([task.id!], true);
    expect((await TaskDao.listByDate(after.date)).single.done, isTrue);
    await TaskDao.deleteMany([task.id!]);
    expect(await TaskDao.listByDate(after.date), isEmpty);
  });

  test('专注去重、暂停、中断不算整轮，跨午夜不重复计入', () async {
    final task = Task(title: '复习', date: '2026-07-31');
    final id = await TaskDao.insert(task);
    final end = DateTime(2026, 8, 1, 0, 2).millisecondsSinceEpoch;
    FocusRecord record(bool done) => FocusRecord({
      'at': end,
      'start': end - 180000,
      'planned': 25,
      'taskId': id,
      'title': task.title,
      'token': 's$done',
      'rest': 30,
      'seconds': done ? 150 : 12,
      'completed': done,
      'reason': done ? '' : '消息提醒',
    });
    final records = [record(true), record(false)];
    expect(await FocusDao.sync(records), isTrue);
    expect(await FocusDao.sync(records), isFalse);
    expect(await FocusDao.minutesAll(), 2);
    expect((await FocusDao.recent()).length, 2);
    expect((await TaskDao.listByDate(task.date)).single.actualPomos, 1);
    expect(await FocusDao.pointsTotal(), 10);
    expect(
      await FocusDao.restSecondsBetween(DateTime(2026), DateTime(2027)),
      60,
    );
    expect(
      await FocusDao.loadSessionsBetween(DateTime(2026, 7), DateTime(2026, 8)),
      isEmpty,
    );
    expect(
      (await FocusDao.loadInterruptionsBetween(
        DateTime(2026),
        DateTime(2027),
      )).single['reason'],
      '消息提醒',
    );
  });
}
