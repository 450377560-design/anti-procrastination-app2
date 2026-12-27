import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

String two(int n) => n.toString().padLeft(2, '0');
String hhmm(TimeOfDay time) => '${two(time.hour)}:${two(time.minute)}';
String clockText(int seconds) => '${two(seconds ~/ 60)}:${two(seconds % 60)}';

class FocusRecord {
  final DateTime at;
  final int seconds;
  final bool completed;
  final String reason;

  final String token, title, project;
  final int? taskId;
  final int planned, rest, start;
  FocusRecord(Map<String, Object?> data)
    : token = data['token'] as String? ?? '',
      project = data['project'] as String? ?? '',
      title = data['title'] as String? ?? '',
      taskId = (data['taskId'] ?? 0) == 0 ? null : data['taskId'] as int,
      planned = data['planned'] as int? ?? 0,
      rest = data['rest'] as int? ?? 0,
      start = data['start'] as int? ?? 0,
      at = DateTime.fromMillisecondsSinceEpoch(data['at'] as int),
      seconds = data['seconds'] as int,
      completed = data['completed'] == true || data['completed'] == 1,
      reason = data['reason'] as String;
}

class FocusState {
  final int taskId;
  final String title, project;
  final int minutes;
  final bool lock;
  final bool plannerOn;
  final bool notifications;
  final TimeOfDay reminder;
  final String phase;
  final String outcome;
  final int remainingMs;
  final List<FocusRecord> records;

  FocusState(Map<Object?, Object?> data)
    : taskId = data['taskId'] as int? ?? 0,
      project = data['project'] as String? ?? '',
      title = data['title'] as String? ?? '',
      minutes = data['minutes'] as int,
      lock = data['lock'] as bool,
      plannerOn = data['plannerOn'] as bool,
      notifications = data['notifications'] as bool,
      reminder = TimeOfDay(
        hour: data['hour'] as int,
        minute: data['minute'] as int,
      ),
      phase = data['phase'] as String,
      outcome = data['outcome'] as String,
      remainingMs = data['remaining'] as int,
      records = (jsonDecode(data['history'] as String) as List)
          .cast<Map<String, dynamic>>()
          .reversed
          .map(FocusRecord.new)
          .toList();

  bool get idle => phase == 'idle';
  bool get running => phase == 'running';
  bool get paused => phase == 'paused';
  int get seconds => idle ? minutes * 60 : (remainingMs + 999) ~/ 1000;
}

class FocusBridge {
  static const channel = MethodChannel('focus_service');

  static Future<FocusState> send(
    String operation, [
    Map<String, Object>? args,
  ]) async {
    final data = await channel.invokeMapMethod<Object?, Object?>(
      operation,
      args,
    );
    if (data == null) throw const FormatException('没有返回计时状态');
    return FocusState(data);
  }
}
