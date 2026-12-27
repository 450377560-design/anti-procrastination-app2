import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:anti_procrastination_app2/db/app_db.dart';

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:anti_procrastination_app2/main.dart';
import 'package:anti_procrastination_app2/focus_bridge.dart';

class FakeAndroid {
  final data = <String, Object>{
    'minutes': 25,
    'phase': 'idle',
    'lock': false,
    'hour': 21,
    'minute': 30,
    'plannerOn': false,
    'notifications': true,
    'outcome': '',
    'history': '[]',
    'remaining': 0,
  };
  final calls = <MethodCall>[];
  VoidCallback? onPermission;
  bool fail = false;

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    if (fail) throw PlatformException(code: 'failed', message: '模拟错误');
    switch (call.method) {
      case 'destination':
        return null;
      case 'remind':
        return true;
      case 'permission':
        onPermission?.call();
      case 'configure':
        data.addAll(Map<String, Object>.from(call.arguments));
      case 'startFocus':
        data.addAll(Map<String, Object>.from(call.arguments));
        data['phase'] = 'running';
        data['remaining'] = (data['minutes'] as int) * 60000;
      case 'pauseFocus':
        data['phase'] = 'paused';
      case 'resumeFocus':
        data['phase'] = 'running';
      case 'stopFocus':
        data['phase'] = 'idle';
        final done = call.arguments['success'] == true;
        data['outcome'] = done ? 'completed' : 'stopped';
        data['history'] = jsonEncode([
          {
            'at': DateTime.now().millisecondsSinceEpoch,
            'token': 'test-01',
            'title': data['title'],
            'project': data['project'],
            'taskId': data['taskId'],
            'start': DateTime.now().millisecondsSinceEpoch - 125000,
            'seconds': 125,
            'completed': done,
            'reason': call.arguments['reason'],
          },
        ]);
      case 'planner':
        data['hour'] = call.arguments['hour'];
        data['minute'] = call.arguments['minute'];
        data['plannerOn'] = call.arguments['enabled'];
    }
    return data;
  }
}

Future<void> launch(
  WidgetTester t,
  FakeAndroid fake, {
  bool plan = false,
  double width = 390,
  double height = 844,
  double scale = 1,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, height);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(FocusBridge.channel, fake.handle);
  await t.pumpWidget(
    const RepaintBoundary(key: Key('capture'), child: MyApp()),
  );
  await t.pumpAndSettle();
  for (int i = 0; i < 12 && find.text('新建计划').evaluate().isEmpty; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
  if (!plan) await tapText(t, fake.data['phase'] == 'idle' ? '专注' : '计时中');
}

Future<void> tapText(WidgetTester t, String label) async {
  final item = find.text(label);
  await settle(t);
  if (item.evaluate().isEmpty && find.byType(ListView).evaluate().isNotEmpty) {
    await t.drag(find.byType(ListView).first, const Offset(0, -290));
    await settle(t);
  }
  expect(item, findsOneWidget, reason: label);
  if (item.hitTestable().evaluate().isEmpty) await t.ensureVisible(item);
  await t.pumpAndSettle();
  await t.tap(item);
  await settle(t);
}

Future<void> settle(WidgetTester t) async {
  for (int i = 0; i < 20; i++) {
    if (i >= 3 && find.byType(CircularProgressIndicator).evaluate().isEmpty)
      break;
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 180));
  }
  await t.pumpAndSettle();
}

Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
}

void setupDb() {
  late Directory temp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    temp = await Directory.systemTemp.createTemp('antipro-ui');
    await databaseFactory.setDatabasesPath(temp.path);
    await AppDb.db;
  });
  tearDown(() async {
    await AppDb.close();
    await temp.delete(recursive: true);
  });
}

void main() {
  setupDb();
  testWidgets('完成专注和勾选计划是独立操作', (t) async {
    await launch(t, FakeAndroid(), plan: true);
    await tapText(t, '新建计划');
    await tapText(t, '阅读 20min');
    await tapText(t, '保存计划');
    await tapText(t, '去专注');
    await tapText(t, '开始专注');
    await tapText(t, '结束');
    await tapText(t, '本轮目标已提前达成');
    await tapText(t, '计划');
    expect(find.text('去专注'), findsOneWidget);
    await tapText(t, '专注');
    await tapText(t, '同时标记计划为已完成');
    await tapText(t, '计划');
    expect(find.text('全部完成'), findsOneWidget);
    await close(t);
  });
  testWidgets('明天定时提醒，校验时段，勾选后撤销提醒', (t) async {
    final fake = FakeAndroid();
    await launch(t, fake, plan: true);
    await tapText(t, '明天');
    await tapText(t, '新建计划');
    await t.enterText(find.byKey(const Key('title')), '图书馆');
    Future<void> pick(String label, int hour) async {
      await tapText(t, label);
      Navigator.of(t.element(find.byType(TimePickerDialog)))
          .pop(TimeOfDay(hour: hour, minute: 0));
      await settle(t);
    }

    await pick('开始时间', 10);
    await pick('结束时间', 9);
    await tapText(t, '保存计划');
    expect(find.textContaining('须晚于'), findsOneWidget);
    await pick('09:00', 11);
    await tapText(t, '保存计划');
    expect(fake.calls.last.arguments['when'], endsWith(' 10:00'));
    expect(find.textContaining('60 分钟'), findsWidgets);
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(fake.calls.last.arguments['when'], isNull);
    await close(t);
  });
  testWidgets('计划首页、必填校验、模板选时、专注与统计', (t) async {
    final fake = FakeAndroid();
    await launch(t, fake, plan: true);
    expect(find.text('我的计划'), findsOneWidget);
    await tapText(t, '新建计划');
    await tapText(t, '保存计划');
    expect(find.text('请填写计划名称'), findsOneWidget);
    await tapText(t, '阅读 20min');
    await tapText(t, '保存计划');
    await tapText(t, '去专注');
    expect(find.text('20:00'), findsOneWidget);
    await tapText(t, '开始专注');
    expect(fake.data['title'], '阅读');
    await tapText(t, '计划');
    await tapText(t, '计时中');
    expect(find.text('专注中'), findsOneWidget);
    await tapText(t, '结束');
    await tapText(t, '确认结束');
    await tapText(t, '统计');
    expect(find.text('2 分钟'), findsNWidgets(2));
    await close(t);
  });
  testWidgets('明天新计划、笔记、勾选完成、换日、长按多选', (t) async {
    await launch(t, FakeAndroid(), plan: true);
    await tapText(t, '明天');
    await tapText(t, '新建计划');
    await t.enterText(find.byKey(const Key('title')), '整理笔记');
    await tapText(t, '保存计划');
    await tapText(t, '笔记');
    await t.enterText(find.byType(TextField), '# 本周进展');
    await tapText(t, '保存');
    expect(find.text('查看笔记'), findsOneWidget);
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(find.text('全部完成'), findsOneWidget);
    await tapText(t, '今天');
    expect(find.text('整理笔记'), findsNothing);
    await tapText(t, '明天');
    await tapText(t, '已完成 · 1');
    await t.longPress(find.text('整理笔记'));
    await t.pumpAndSettle();
    expect(find.text('已选 1'), findsOneWidget);
    await close(t);
  });
  testWidgets('常用时长、暂停、继续、取消结束、记录原因', (t) async {
    final fake = FakeAndroid();
    await launch(t, fake);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('结束'), findsNothing);
    await tapText(t, '5 分钟');
    expect(find.text('05:00'), findsOneWidget);
    await tapText(t, '开始专注');
    expect(find.text('专注中'), findsOneWidget);
    expect(find.text('自定义'), findsNothing);
    fake.data['remaining'] = 175000;
    await tapText(t, '暂停');
    expect(find.text('02:55'), findsOneWidget);
    await tapText(t, '继续专注');
    await tapText(t, '结束');
    await tapText(t, '返回计时页');
    expect(find.text('专注中'), findsOneWidget);
    await tapText(t, '结束');
    await tapText(t, '消息提醒');
    await tapText(t, '确认结束');
    await tapText(t, '专注记录');
    expect(find.text('提前结束 · 消息提醒'), findsOneWidget);
    expect(find.text('02:05'), findsOneWidget);
    await close(t);
  });
  testWidgets('自定义时长校验及上限', (t) async {
    await launch(t, FakeAndroid());
    await tapText(t, '自定义');
    await t.enterText(find.byType(TextField), '181');
    await tapText(t, '确定');
    expect(find.textContaining('请输入'), findsOneWidget);
    await t.enterText(find.byType(TextField), '180');
    await tapText(t, '确定');
    expect(find.text('180:00'), findsOneWidget);
    await close(t);
  });
  testWidgets('时间流逝、后台恢复、到点刷新只记一次', (t) async {
    final fake = FakeAndroid()
      ..data.addAll({'phase': 'running', 'remaining': 60000});
    await launch(t, fake);
    await t.pump(const Duration(seconds: 10));
    expect(find.textContaining(RegExp('^00:(4[6-9]|50)')), findsOneWidget);
    fake.data.addAll({'phase': 'idle', 'remaining': 0, 'outcome': 'completed'});
    await t.pump(const Duration(seconds: 51));
    await settle(t);
    expect(find.text('00:00'), findsOneWidget);
    expect(fake.calls.where((c) => c.method == 'state'), hasLength(2));
    await close(t);
  });
  testWidgets('申请权限时回到前台不丢失启动命令', (t) async {
    final fake = FakeAndroid()..data['notifications'] = false;
    fake.onPermission = () {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      fake.data['notifications'] = true;
    };
    await launch(t, fake);
    await tapText(t, '开始专注');
    expect(fake.calls.where((c) => c.method == 'startFocus'), hasLength(1));
    expect(find.text('专注中'), findsOneWidget);
    await close(t);
  });
  testWidgets('修改已开启的提醒时间后重新发送排程', (t) async {
    final fake = FakeAndroid()..data['plannerOn'] = true;
    await launch(t, fake);
    await tapText(t, '晚间计划');
    final picker = t.element(find.byType(TimePickerDialog));
    Navigator.of(picker).pop(const TimeOfDay(hour: 20, minute: 15));
    await t.pumpAndSettle();
    expect(fake.calls.last.method, 'planner');
    expect(fake.calls.last.arguments, {
      'enabled': true,
      'hour': 20,
      'minute': 15,
    });
    expect(find.textContaining('20:15'), findsOneWidget);
    await t.ensureVisible(find.text('晚间计划'));
    await t.ensureVisible(find.byType(Switch).last);
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch).last);
    await t.pumpAndSettle();
    expect(fake.data['plannerOn'], false);
    await close(t);
  });
  testWidgets('拒绝通知权限，不能误报提醒已开启，仍能专注', (t) async {
    final fake = FakeAndroid()..data['notifications'] = false;
    await launch(t, fake);
    await t.ensureVisible(find.text('晚间计划'));
    await t.ensureVisible(find.byType(Switch).last);
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch).last);
    await t.pumpAndSettle();
    expect(fake.data['plannerOn'], isFalse);
    expect(find.text('打开设置'), findsOneWidget);
    await tapText(t, '开始专注');
    expect(find.text('专注中'), findsOneWidget);
    await close(t);
  });
  testWidgets('重开时恢复计时并接收原生完成事件', (t) async {
    final fake = FakeAndroid()
      ..data.addAll({'phase': 'running', 'remaining': 74200});
    await launch(t, fake);
    expect(find.textContaining(RegExp('^01:1[1-5]')), findsOneWidget);
    fake.data.addAll({'phase': 'idle', 'remaining': 0, 'outcome': 'completed'});
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('本轮已完成'), findsOneWidget);
    await tapText(t, '再来一轮');
    expect(find.text('专注中'), findsOneWidget);
    await close(t);
  });
  testWidgets('小屏大字号、横屏及计时失败后重试', (t) async {
    final fake = FakeAndroid()..fail = true;
    await launch(t, fake, width: 320, height: 568, scale: 1.7);
    fake.fail = false;
    await tapText(t, '读取计时失败，点此重试');
    await tapText(t, '开始专注');
    expect(t.takeException(), isNull);
    t.view.physicalSize = const Size(800, 380);
    await t.pumpAndSettle();
    await tapText(t, '暂停');
    expect(t.takeException(), isNull);
    await close(t);
  });
}
