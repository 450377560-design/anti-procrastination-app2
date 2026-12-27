import 'dart:convert';

import 'package:anti_procrastination_app2/db/dao_task.dart';
import 'package:anti_procrastination_app2/db/app_db.dart';
import 'package:anti_procrastination_app2/db/backups.dart';
import 'package:anti_procrastination_app2/db/dao_template.dart';
import 'package:anti_procrastination_app2/models/task.dart';
import 'package:anti_procrastination_app2/pages/plan_editor.dart';
import 'package:anti_procrastination_app2/pages/projects.dart';
import 'package:anti_procrastination_app2/skin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_test.dart'
    show setupDb, launch, settle, FakeAndroid, tapText, close;

void main() {
  setupDb();
  const date = '2027-01-31';
  Task task(String name) => Task(
    date: date,
    title: name,
    project: '论文',
    expectedMinutes: 30,
    note: '原文',
    steps: [
      {'title': '整理', 'done': true},
    ],
  );
  test('每日最多三项，排序、改期、模板不污染原计划', () async {
    final list = [for (int i = 1; i <= 4; i++) task('任务$i')];
    for (final t in list) {
      t.id = await TaskDao.insert(t);
    }
    for (final t in list.take(3)) {
      expect(await TaskDao.markStar(t), true);
    }
    expect(await TaskDao.markStar(list.last), false);
    await TaskDao.reorder(list.reversed.toList());
    expect((await TaskDao.listByDate(date, sort: 'manual')).first.title, '任务4');
    await TaskDao.moveUnfinishedToTomorrow(date);
    final moved = (await TaskDao.listByDate('2027-02-01')).first;
    expect(moved.original, date);
    expect(moved.star, false);
    expect(moved.delays, 1);
    expect(moved.rank, isNull);
    moved.date = '2027-02-05';
    await TaskDao.update(moved);
    final edited = (await TaskDao.listByDate(moved.date)).single;
    expect(edited.delays, 2);
    expect(edited.shiftedDays, 5);
    final template = await TemplateDao.saveTemplate('步骤', edited);
    final copy = await TemplateDao.apply(template, date);
    expect(copy.delays, 0);
    expect(copy.finishedSteps, 0);
  });
  test('项目改名、归档和颜色；丢失内容可恢复，错误备份回滚', () async {
    await TaskDao.insert(task('写作'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('projectColor.论文', '藤紫');
    await prefs.setString('review.2027-01-25', '本周回顾');
    final p = ProjectInfo('论文修订')
      ..goal = '交稿'
      ..deadline = date;
    await p.save('论文');
    expect((await ProjectInfo.all()).single.name, '论文修订');
    expect(prefs.getString('projectColor.论文修订'), '藤紫');
    p.archived = true;
    await p.save(p.name);
    expect(await TaskDao.projectNames(), isEmpty);
    final snapshot = await Backups.snapshot();
    await (await AppDb.db).delete('tasks');
    await prefs.remove('review.2027-01-25');
    await Backups.restore(snapshot);
    expect(prefs.getString('review.2027-01-25'), '本周回顾');
    final restored = (await TaskDao.listByDate(date)).single;
    expect(restored.note, '原文');
    expect(restored.finishedSteps, 1);
    final broken = jsonDecode(snapshot);
    broken['tables']['projects'].first['bad_column'] = 'no';
    await expectLater(
      Backups.restore(jsonEncode(broken)),
      throwsFormatException,
    );
    expect((await TaskDao.listByDate(date)).single.title, '写作');
    expect((await ProjectInfo.all()).single.archived, true);
  });

  test('十二款皮肤支持明暗切换，自定义保存并恢复', () async {
    expect(skins.map((s) => s.name).toSet().length, greaterThanOrEqualTo(12));
    for (final s in skins) {
      for (final dark in [true, false]) {
        final colors = s.theme(dark).colorScheme;
        expect(colors.brightness, dark ? Brightness.dark : Brightness.light);
        expect(colors.surface, isNot(colors.onSurface));
      }
    }
    final wardrobe = Wardrobe();
    await wardrobe.apply(
      save: const Skin('我的配色', 0x2154aa, 0xffffff, 1),
      brightness: ThemeMode.dark,
    );
    final next = Wardrobe();
    await next.load();
    expect(next.mode, ThemeMode.dark);
    expect(next.current.name, '我的配色');
    expect(next.current.seed, const Color(0xff2154aa));
  });

  testWidgets('五分钟启动、完成后续时不等同于完成任务', (t) async {
    final day = dayKey(DateTime.now());
    await t.runAsync(() => TaskDao.insert(task('短启动')..date = day));
    final fake = FakeAndroid();
    await launch(t, fake, plan: true);
    await tapText(t, '先做 5 分钟');
    expect(fake.data['minutes'], 5);
    expect(fake.data['phase'], 'running');
    await tapText(t, '结束');
    await tapText(t, '本轮目标已提前达成');
    await tapText(t, '继续 25 分钟');
    expect(fake.data['minutes'], 25);
    expect(fake.data['phase'], 'running');
    await t.runAsync(
      () async => expect((await TaskDao.listByDate(day)).single.done, false),
    );
    await close(t);
  });

  testWidgets('从皮肤库选择深色并自定义颜色', (t) async {
    await launch(t, FakeAndroid(), plan: true);
    await tapText(t, '设置');
    await tapText(t, '皮肤与外观');
    await tapText(t, '深色');
    await tapText(t, '自定义皮肤');
    await t.enterText(find.byType(TextFormField).first, '落日余晖');
    await t.tap(find.byType(CircleAvatar).at(3));
    await settle(t);
    await tapText(t, '保存并应用');
    expect(find.text('落日余晖'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('skin.name'), '落日余晖');
    expect(prefs.getInt('skin.mode'), ThemeMode.dark.index);
    expect(
      jsonDecode(prefs.getString('skin.list')!).first['primary'],
      skins[3].primary,
    );
    await close(t);
  });
}
