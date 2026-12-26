import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';

class ScheduleSpan {
  const ScheduleSpan({
    required this.task,
    required this.startYmd,
    required this.endYmd,
  });

  final Task task;
  final String startYmd;
  final String endYmd;

  bool get isMultiDay => startYmd != endYmd;

  bool covers(String ymd) =>
      ymd.compareTo(startYmd) >= 0 && ymd.compareTo(endYmd) <= 0;
}

/// Resolves the effective `[startYmd, endYmd]` span for a task, or null if unscheduled.
ScheduleSpan? resolveTaskSpan(Task task) {
  if (!task.isActive) return null;
  final start = (task.startDate != null && parseLocalDate(task.startDate!) != null)
      ? task.startDate!
      : null;
  final due = (task.due.isNotEmpty && parseLocalDate(task.due) != null)
      ? task.due
      : null;
  if (start == null && due == null) return null;
  if (start != null && due != null) {
    return start.compareTo(due) <= 0
        ? ScheduleSpan(task: task, startYmd: start, endYmd: due)
        : ScheduleSpan(task: task, startYmd: due, endYmd: start);
  }
  final single = start ?? due!;
  return ScheduleSpan(task: task, startYmd: single, endYmd: single);
}

/// Returns the 7 dates (`YYYY-MM-DD`) of the week containing [anchorYmd], starting on Sunday.
List<String> buildWeekDates(String anchorYmd) {
  final d = parseLocalDate(anchorYmd) ?? DateTime.now();
  // DateTime.sunday == 7; Sunday offset is 0, Monday is 1, ..., Saturday is 6.
  final sundayOffset = d.weekday % 7;
  final sunday = DateTime(d.year, d.month, d.day - sundayOffset);
  return List<String>.generate(
    7,
    (i) => formatDate(DateTime(sunday.year, sunday.month, sunday.day + i)),
  );
}

/// 返回覆盖 [anchorYmd] 所在月份的月历日期（周日为首列，每周 7 天）。
///
/// 只保留「与本月有交集」的周：首周若整周都落在上月则去掉，末周若整周都落在下月则去掉，
/// 因此结果长度为 28~42（最少 4 周、最多 6 周），避免月历底部出现整行灰色空格。
List<String> buildMonthGridDates(String anchorYmd) {
  final d = parseLocalDate(anchorYmd) ?? DateTime.now();
  final monthPrefix = '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  final firstOfMonth = DateTime(d.year, d.month, 1);
  final sundayOffset = firstOfMonth.weekday % 7;
  final start = DateTime(d.year, d.month, 1 - sundayOffset);
  final dates = List<String>.generate(
    42,
    (i) => formatDate(DateTime(start.year, start.month, start.day + i)),
  );
  // 逐周判断是否与本月有交集（首周整周在上月 / 末周整周在下月时剔除）
  bool weekInMonth(int weekIndex) {
    for (var i = weekIndex * 7; i < weekIndex * 7 + 7; i++) {
      if (dates[i].startsWith(monthPrefix)) return true;
    }
    return false;
  }

  var firstWeek = 0;
  var lastWeek = 5;
  while (firstWeek < lastWeek && !weekInMonth(firstWeek)) {
    firstWeek++;
  }
  while (lastWeek > firstWeek && !weekInMonth(lastWeek)) {
    lastWeek--;
  }
  return dates.sublist(firstWeek * 7, (lastWeek + 1) * 7);
}

/// Returns all tasks whose date span intersects [ymd], sorted by done status, startTime, prio.
List<Task> tasksForDate(List<Task> tasks, String ymd) {
  final hits = <Task>[];
  for (final t in tasks) {
    final span = resolveTaskSpan(t);
    if (span != null && span.covers(ymd)) {
      hits.add(t);
    }
  }
  hits.sort((a, b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    final at = a.startTime ?? '99:99';
    final bt = b.startTime ?? '99:99';
    final tc = at.compareTo(bt);
    if (tc != 0) return tc;
    final pc = a.prio.compareTo(b.prio);
    if (pc != 0) return pc;
    return b.updatedAt.compareTo(a.updatedAt);
  });
  return hits;
}

/// Returns active undone tasks with neither `due` nor `startDate`.
List<Task> unscheduledTasks(List<Task> tasks) {
  final list = tasks
      .where((t) => t.isActive && !t.done && resolveTaskSpan(t) == null)
      .toList();
  list.sort((a, b) {
    final pc = a.prio.compareTo(b.prio);
    if (pc != 0) return pc;
    return b.updatedAt.compareTo(a.updatedAt);
  });
  return list;
}

/// Counts active tasks per date for a list of visible calendar cells.
Map<String, ({int total, int done})> countTasksByDates(
  List<Task> tasks,
  List<String> dates,
) {
  final spans = <ScheduleSpan>[];
  for (final t in tasks) {
    final s = resolveTaskSpan(t);
    if (s != null) spans.add(s);
  }
  final map = <String, ({int total, int done})>{};
  for (final d in dates) {
    var total = 0;
    var done = 0;
    for (final s in spans) {
      if (s.covers(d)) {
        total++;
        if (s.task.done) done++;
      }
    }
    if (total > 0) {
      map[d] = (total: total, done: done);
    }
  }
  return map;
}
