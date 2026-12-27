import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

import 'app_db.dart';
import '../models/task.dart';
import '../skin.dart';

class Backups {
  static const channel = MethodChannel('plan_files');
  static const tables = [
    'tasks',
    'projects',
    'templates',
    'focus_sessions',
    'interruptions',
    'focus_rest',
  ];
  static const maxSize = 24 * 1024 * 1024;
  static bool allowed(String k) =>
      k.startsWith('projectColor.') ||
      k.startsWith('review.') ||
      const [
        'templatesSeeded',
        'eq_units_v1',
        'skin.list',
        'skin.mode',
        'skin.name',
        'plan.view',
      ].contains(k);
  static Future<String> snapshot() async {
    final db = await AppDb.db;
    final prefs = await SharedPreferences.getInstance();
    final data = await db.transaction(
      (tx) async => <String, dynamic>{
        for (final t in tables) t: await tx.query(t),
      },
    );
    final raw = jsonEncode({
      'format': 'anti-pro/5',
      'created': DateTime.now().toIso8601String(),
      'tables': data,
      'settings': {
        for (final k in prefs.getKeys())
          if (allowed(k)) k: prefs.get(k),
      },
    });
    if (utf8.encode(raw).length > maxSize)
      throw const FormatException('备份超过 24 MB');
    return raw;
  }

  static Map<String, dynamic> parse(String raw) {
    final obj = jsonDecode(raw) as Map<String, dynamic>;
    if (obj['format'] != 'anti-pro/5' ||
        obj['tables'] is! Map ||
        obj['settings'] is! Map)
      throw const FormatException('不支持此文件');
    final data = obj['tables'] as Map;
    final stars = <String, int>{};
    for (final t in tables) {
      final rows = data[t] as List;
      for (final row in rows.cast<Map<String, dynamic>>()) {
        if (t != 'projects' &&
            ((row['id'] as int) <= 0 || row['id'] > 2147483647))
          throw const FormatException('记录编号无效');
        if (row.values.any((v) => v != null && v is! String && v is! int))
          throw const FormatException('格式无效');
        for (final entry in row.entries) {
          if (entry.value == null) continue;
          const textColumns = {
            'key',
            'name',
            'deadline',
            'goal',
            'payload',
            'title',
            'date',
            'description',
            'start_time',
            'end_time',
            'labels',
            'project',
            'note',
            'initial_day',
            'steps',
            'token',
            'task_title',
            'reason',
          };
          if (textColumns.contains(entry.key)
              ? entry.value is! String
              : entry.value is! int)
            throw const FormatException('数据类型不匹配');
        }
        if (t == 'tasks' || t == 'templates') {
          final m = t == 'tasks'
              ? row
              : jsonDecode(row['payload']) as Map<String, dynamic>;
          final task = Task.fromMap(m);
          if (t == 'tasks' &&
              task.star &&
              stars.update(task.date, (n) => n + 1, ifAbsent: () => 1) > 3)
            throw const FormatException('要事过多');
          if (task.title.trim().isEmpty ||
              !dayValid(task.date) ||
              !dayValid(task.original ?? task.date) ||
              task.steps.any(
                (e) => e['done'] is! bool || e['title'] is! String,
              ) ||
              [task.startTime, task.endTime].any(
                (v) =>
                    v != null &&
                    !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v),
              ))
            throw const FormatException('计划无效');
        }
        if (t == 'projects' &&
            (row['name'] is! String ||
                row['key'] is! String ||
                row['deadline'] != null && !dayValid(row['deadline'])))
          throw const FormatException('项目无效');
      }
    }
    final prefs = obj['settings'] as Map<String, dynamic>;
    for (final key in prefs.keys) {
      if (!allowed(key) ||
          !(key == 'skin.mode'
              ? prefs[key] is int
              : key == 'templatesSeeded'
              ? prefs[key] is bool
              : prefs[key] is String))
        throw const FormatException('设置无效');
    }
    for (final s in jsonDecode(prefs['skin.list'] ?? '[]') as List) {
      Skin.parse(s);
    }
    return obj;
  }

  static bool dayValid(String date) {
    final d = DateTime.tryParse(date);
    return d != null &&
        d.year >= 2000 &&
        d.year <= 2100 &&
        d.toIso8601String().split('T').first == date;
  }

  static Future<void> restore(String raw) async {
    final obj = parse(raw);
    final db = await AppDb.db;
    final prefs = await SharedPreferences.getInstance();
    final old = {
      for (final k in prefs.getKeys())
        if (allowed(k)) k: prefs.get(k),
    };
    Future<void> set(Map<String, dynamic> settings) async {
      for (final key in prefs.getKeys().where(allowed).toList()) {
        if (!settings.containsKey(key) && !await prefs.remove(key))
          throw const FormatException('无法保存设置');
      }
      for (final entry in settings.entries) {
        final v = entry.value, k = entry.key;
        final ok = v is int
            ? await prefs.setInt(k, v)
            : v is bool
            ? await prefs.setBool(k, v)
            : await prefs.setString(k, v);
        if (!ok) throw const FormatException('无法保存设置');
      }
    }

    try {
      await db.transaction((tx) async {
        for (final t in tables) {
          final cols = (await tx.rawQuery('PRAGMA table_info($t)'))
              .map((r) => r['name'])
              .toSet();
          await tx.delete(t);
          final batch = tx.batch();
          for (final row
              in (obj['tables'][t] as List).cast<Map<String, dynamic>>()) {
            if (!cols.containsAll(row.keys))
              throw const FormatException('不支持的数据列');
            batch.insert(t, row);
          }
          await batch.commit(noResult: true);
        }
        await set(obj['settings']);
      });
    } catch (_) {
      await set(old);
      rethrow;
    }
  }

  static Future<Directory> get dir async =>
      Directory('${(await getApplicationSupportDirectory()).path}/snapshots')
          .create(recursive: true);
  static Future<List<File>> files() async {
    final folder = await dir;
    return (await folder
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList())
      ..sort((a, b) => b.path.compareTo(a.path));
  }

  static Future<void> local(String reason) async {
    final folder = await dir;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File('${folder.path}/${stamp}_$reason.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(await snapshot(), flush: true);
    await tmp.rename(file.path);
    if (reason == '每日') {
      for (final old
          in (await files())
              .where((e) => e.path.endsWith('_每日.json'))
              .skip(7)) {
        await old.delete();
      }
    }
  }

  static bool writing = false;
  static Future<void> automatic() async {
    if (writing || !Platform.isAndroid) return;
    writing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final day = DateTime.now().toIso8601String().split('T').first;
      if (prefs.getBool('backup.enabled') == true &&
          prefs.getString('backup.day') != day) {
        await local('每日');
        await prefs.setString('backup.day', day);
        await prefs.remove('backup.error');
      }
    } catch (_) {
      await (await SharedPreferences.getInstance()).setBool(
        'backup.error',
        true,
      );
    } finally {
      writing = false;
    }
  }
}
