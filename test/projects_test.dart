import 'package:anti_procrastination_app2/db/dao_task.dart';
import 'package:anti_procrastination_app2/db/dao_focus.dart';
import 'package:anti_procrastination_app2/models/project.dart';
import 'package:anti_procrastination_app2/models/task.dart';
import 'package:anti_procrastination_app2/pages/plan_editor.dart';
import 'package:anti_procrastination_app2/utils/color_hash.dart';
import 'package:anti_procrastination_app2/widgets/plan_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_test.dart'
    show setupDb, launch, FakeAndroid, settle, tapText, close;

void main() {
  setupDb();
  final now = DateTime.now();
  final today = dayKey(now);
  final tomorrow = dayKey(DateTime(now.year, now.month, now.day + 1));
  test('分组保留原始顺序，完成项收在本项目后面；颜色跨大小写、空格和重启一致', () async {
    final groups = ProjectGroup.collect([
      Task(title: '零散', date: today),
      Task(
        title: '结束',
        project: '  MO  X',
        date: today,
        done: true,
        expectedMinutes: 70,
      ),
      Task(title: '其他', project: 'Mo', date: today),
      Task(title: '继续', project: 'mo X ', date: today, expectedMinutes: 35),
    ]);
    expect(groups.map((g) => g.label), ['MO X', 'Mo', '未分组']);
    expect(groups.first.tasks.map((t) => t.title), ['继续', '结束']);
    expect(groups.first.completed, 1);
    expect(groups.first.remaining, 35);
    final colors = ProjectColors();
    await colors.load();
    await colors.set(' mo X ', '松绿');
    final next = ProjectColors();
    await next.load();
    expect(next.of('MO   x'), projectPalette['松绿']);
    await next.set('Mo X', null);
    expect(next.of('   Mo X '), colorFromString('mo X'));
    colors.dispose();
    next.dispose();
  });

  testWidgets('交错任务按项目聚拢，折叠、设色、组内新建和记住视图', (t) async {
    await t.runAsync(() async {
      for (final task in [
        Task(title: '实验甲', date: today, project: '课题组', startTime: '09:00'),
        Task(title: '写作', date: today, project: '论文', startTime: '10:00'),
        Task(
          title: '实验乙',
          date: today,
          project: ' 课题组  ',
          startTime: '11:00',
          done: true,
        ),
      ]) {
        await TaskDao.insert(task);
      }
    });
    await launch(t, FakeAndroid(), plan: true);
    final group = find.byKey(const ValueKey('group-课题组'));
    expect(find.text('实验乙'), findsNothing);
    await tapText(t, '已完成 · 1');
    expect(
      find.descendant(of: group, matching: find.byType(Checkbox)),
      findsNWidgets(2),
    );
    await tapText(t, '课题组');
    expect(find.text('实验乙'), findsNothing);
    await t.tap(find.byTooltip('更改课题组颜色'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('color-藤紫')));
    await settle(t);
    expect(t.widget<Text>(find.text('课题组')).style?.color, projectPalette['藤紫']);
    await t.tap(find.byTooltip('在课题组中新建计划'));
    await settle(t);
    expect(
      t.widget<TextField>(find.byKey(const Key('project'))).controller!.text,
      '课题组',
    );
    await t.enterText(find.byKey(const Key('title')), '实验丙');
    await tapText(t, '保存计划');
    expect(find.text('实验丙'), findsOneWidget);
    await tapText(t, '时间');
    expect(group, findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getString('plan.view'),
      'time',
    );
    await close(t);
    await launch(t, FakeAndroid(), plan: true);
    expect(group, findsNothing);
    await tapText(t, '项目');
    expect(group, findsOneWidget);
    await close(t);
  });

  testWidgets('多选归组只修改选中任务，不覆盖笔记和状态', (t) async {
    await t.runAsync(() async {
      await TaskDao.insert(
        Task(title: '记录结果', date: today, note: '温度', project: '初稿'),
      );
      await TaskDao.insert(Task(title: '校对数据', date: today, done: true));
      await TaskDao.insert(Task(title: '跨天', date: tomorrow, project: '初稿'));
    });
    await launch(t, FakeAndroid(), plan: true);
    await t.longPress(find.text('记录结果'));
    await settle(t);
    await tapText(t, '校对数据');
    expect(find.text('已选 2'), findsOneWidget);
    await t.tap(find.byTooltip('移至项目'));
    await settle(t);
    await t.enterText(find.byKey(const Key('project-query')), ' 小论文 ');
    await tapText(t, '新建「小论文」');
    expect(find.text('小论文'), findsOneWidget);
    await t.runAsync(() async {
      final list = await TaskDao.listByDate(today);
      expect(list.every((t) => t.project == '小论文'), isTrue);
      expect(list.first.note, '温度');
      expect(list.last.done, isTrue);
      expect((await TaskDao.listByDate(tomorrow)).single.project, '初稿');
    });
    await close(t);
  });

  testWidgets('月历可看当天完成与待办，点击查看详情，更新后从统计页返回', (t) async {
    await t.runAsync(() async {
      await TaskDao.insert(
        Task(title: '已读', date: today, done: true, project: '论文'),
      );
      await TaskDao.insert(Task(title: '待写', date: today, project: '论文'));
    });
    await launch(t, FakeAndroid(), plan: true);
    await t.tap(find.byType(ActionChip).first);
    await settle(t);
    final day = find.byKey(ValueKey('calendar-$today'));
    expect(find.text('已完成 1'), findsOneWidget);
    expect(find.text('今日待办 1'), findsOneWidget);
    expect(
      find.descendant(of: day, matching: find.text('1')),
      findsNWidgets(now.day == 1 ? 3 : 2),
    );
    await t.tap(day);
    await settle(t);
    await tapText(t, '已完成 · 1');
    expect(find.text('已读'), findsOneWidget);
    await t.tap(find.byType(Checkbox).first);
    await settle(t);
    await tapText(t, '统计');
    expect(find.text('已完成 2'), findsOneWidget);
    expect(find.text('今日待办 0'), findsOneWidget);
    await t.ensureVisible(day);
    await settle(t);
    await t.tap(day);
    await settle(t);
    expect(find.text('全部完成'), findsOneWidget);
    expect(find.text('待写'), findsNothing);
    await tapText(t, '已完成 · 2');
    expect(find.text('待写'), findsOneWidget);
    await close(t);
  });

  testWidgets('月历跨年、闰日、两位数和小屏大字号', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 740);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.runAsync(() async {
      for (int i = 0; i < 22; i++) {
        await TaskDao.insert(
          Task(title: '闰年$i', date: '2024-02-29', done: i < 12),
        );
      }
      await TaskDao.insert(Task(title: '跨月', date: '2024-03-01'));
    });
    DateTime? selected;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: SingleChildScrollView(
              child: PlanCalendar(
                initialDate: DateTime(2023, 12, 31),
                onDate: (day) => selected = day,
              ),
            ),
          ),
        ),
      ),
    );
    await settle(t);
    for (final m in [1, 2]) {
      await t.tap(find.byTooltip('下个月'));
      await settle(t);
      expect(find.text('2024年$m月'), findsOneWidget);
    }
    expect(find.text('已完成 12'), findsOneWidget);
    expect(find.text('逾期 10'), findsOneWidget);
    final leap = find.byKey(const ValueKey('calendar-2024-02-29'));
    await t.ensureVisible(leap);
    await settle(t);
    await t.tap(leap);
    await settle(t);
    expect(selected, DateTime(2024, 2, 29));
    await close(t);
  });

  testWidgets('开始时记录项目，调整任务归属不改写已发生的专注', (t) async {
    final id = await t.runAsync(
      () => TaskDao.insert(Task(title: '测试曲线', date: today, project: '项目 A')),
    );
    final fake = FakeAndroid();
    await launch(t, fake, plan: true);
    await tapText(t, '去专注');
    await tapText(t, '开始专注');
    expect(fake.data['project'], '项目 A');
    await tapText(t, '结束');
    await tapText(t, '确认结束');
    await t.runAsync(() async {
      await TaskDao.assignProject([id!], '项目 B');
      expect((await FocusDao.recent()).single.project, '项目 A');
      final at = DateTime.now();
      final rows = ProjectWeek.summarize(
        await TaskDao.projectCounts(today, today),
        await FocusDao.loadSessionsBetween(
          at.subtract(const Duration(hours: 1)),
          at,
        ),
      );
      expect(rows.first.name, '项目 A');
      expect(rows.first.seconds, 125);
      expect(rows.last.name, '项目 B');
      expect(rows.last.total, 1);
    });
    await close(t);
  });
}
