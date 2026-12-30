import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Pure planning helper for upcoming task reminders (next 30 days, default 09:00).
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.taskId,
    required this.title,
    required this.fireAt,
  });

  final int id;
  final String taskId;
  final String title;
  final DateTime fireAt;
}

List<PlannedReminder> planTaskReminders(
  List<Task> tasks, {
  DateTime? now,
  int windowDays = 30,
}) {
  final current = now ?? DateTime.now();
  final horizon = current.add(Duration(days: windowDays));
  final plans = <PlannedReminder>[];

  for (final task in tasks) {
    if (!task.isActive || task.done || task.due.isEmpty) continue;
    final date = parseLocalDate(task.due);
    if (date == null) continue;

    var hour = 9;
    var minute = 0;
    if (task.startTime != null && task.startTime!.contains(':')) {
      final parts = task.startTime!.split(':');
      final h = int.tryParse(parts[0]);
      final m = parts.length > 1 ? int.tryParse(parts[1]) : 0;
      if (h != null && h >= 0 && h <= 23 && m != null && m >= 0 && m <= 59) {
        hour = h;
        minute = m;
      }
    }

    final fireAt = DateTime(date.year, date.month, date.day, hour, minute);
    if (fireAt.isAfter(current) && fireAt.isBefore(horizon)) {
      plans.add(PlannedReminder(
        id: task.id.hashCode & 0x7FFFFFFF,
        taskId: task.id,
        title: task.title,
        fireAt: fireAt,
      ));
    }
  }
  plans.sort((a, b) => a.fireAt.compareTo(b.fireAt));
  return plans.take(64).toList();
}

class ReminderService {
  ReminderService._();
  static final ReminderService instance = ReminderService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      tzdata.initializeTimeZones();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: android,
          iOS: darwin,
          macOS: darwin,
        ),
      );
      _initialized = true;
    } catch (_) {
      // Safe no-op in headless/test environments.
    }
  }

  Future<bool> requestPermission() async {
    await ensureInitialized();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? true;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return await ios.requestPermissions(alert: true, badge: true, sound: true) ??
            true;
      }
    } catch (_) {}
    return true;
  }

  Future<int> rescheduleAll(List<Task> tasks, {required bool enabled}) async {
    await ensureInitialized();
    if (!_initialized) return 0;
    try {
      await _plugin.cancelAll();
      if (!enabled) return 0;
      final plans = planTaskReminders(tasks);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'anchor_reminders',
          'Anchor Task Reminders',
          channelDescription: 'Scheduled reminders for due tasks',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );
      for (var i = 0; i < plans.length; i++) {
        final plan = plans[i];
        final tzTime = tz.TZDateTime.from(plan.fireAt, tz.local);
        await _plugin.zonedSchedule(
          id: plan.id,
          // 通知标题跟随当前界面语言（无 BuildContext，读全局语言上下文）
          title: AppLang.strings.t('锚点待办提醒', 'Anchor Task Reminder'),
          body: plan.title,
          scheduledDate: tzTime,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
        // 每 4 条让出一次事件循环，避免 Android 主线程连续执行 AlarmManager/SP 写入导致掉帧
        if ((i + 1) % 4 == 0 && i + 1 < plans.length) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      return plans.length;
    } catch (_) {
      return 0;
    }
  }
}
