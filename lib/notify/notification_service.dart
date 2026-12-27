import '../focus_bridge.dart';
import '../models/task.dart';

class NotificationService {
  static Future<bool> update(Task task, {bool remove = false}) async {
    final date = task.done || task.startTime == null || remove
        ? null
        : '${task.date} ${task.startTime}';
    if (date != null && DateTime.parse(date).isAfter(DateTime.now())) {
      final current = await FocusBridge.send('state');
      if (!current.notifications) await FocusBridge.send('permission');
    }
    return await FocusBridge.channel.invokeMethod<bool>('remind', {
          'id': task.id,
          'when': date,
          'title': task.title,
        }) ??
        false;
  }
}
