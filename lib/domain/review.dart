import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';

class ReviewPeriod {
  const ReviewPeriod({
    required this.granularity,
    required this.startDate,
    required this.endDate,
    required this.periodKey,
    required this.label,
    required this.daySpan,
  });

  final String granularity; // 'day' | 'week' | 'month' | 'year' | 'custom'
  final String startDate;
  final String endDate;
  final String periodKey;
  final String label;
  final int daySpan;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'granularity': granularity,
        'startDate': startDate,
        'endDate': endDate,
        'periodKey': periodKey,
        'label': label,
        'daySpan': daySpan,
      };
}

class ProjectEffortItem {
  const ProjectEffortItem({
    required this.projectId,
    required this.name,
    required this.count,
    required this.share,
  });

  final String projectId;
  final String name;
  final int count;
  final int share;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'projectId': projectId,
        'name': name,
        'count': count,
        'share': share,
      };
}

class ReviewPersonalStats {
  const ReviewPersonalStats({
    required this.doneCount,
    required this.createdCount,
    required this.completionRate,
    required this.notesCount,
    required this.docsCount,
    required this.bestDay,
    required this.prioDist,
    required this.p1Share,
    required this.effortByProject,
    required this.doneTasks,
    required this.createdTasks,
    required this.notes,
    required this.docs,
    required this.flowCounts,
  });

  final int doneCount;
  final int createdCount;
  final int completionRate;
  final int notesCount;
  final int docsCount;
  final ({String date, int count})? bestDay;
  final Map<int, int> prioDist;
  final int p1Share;
  final List<ProjectEffortItem> effortByProject;
  final List<Task> doneTasks;
  final List<Task> createdTasks;
  final List<Note> notes;
  final List<DocEntry> docs;
  final Map<String, int> flowCounts;
}

class ReviewSnapshot {
  const ReviewSnapshot({required this.period, required this.personal});

  final ReviewPeriod period;
  final ReviewPersonalStats personal;
}

ReviewPeriod resolveReviewPeriod({
  required String granularity,
  required String today,
  int offset = 0,
  String? customStart,
  String? customEnd,
  String lang = 'zh',
}) {
  if (granularity == 'day') {
    final target = shiftDate(today, offset);
    final wk = weekdayLabel(target, lang: lang);
    return ReviewPeriod(
      granularity: 'day',
      startDate: target,
      endDate: target,
      periodKey: target,
      label: '${target.replaceAll('-', '/')} · $wk',
      daySpan: 1,
    );
  }
  if (granularity == 'month') {
    final shifted = shiftMonth(today, offset);
    final dt = parseLocalDate(shifted)!;
    final start = formatDate(DateTime(dt.year, dt.month, 1));
    final end = formatDate(DateTime(dt.year, dt.month + 1, 0));
    final ym = start.substring(0, 7);
    final label = lang == 'en' ? ym : '${dt.year}年${dt.month}月';
    return ReviewPeriod(
      granularity: 'month',
      startDate: start,
      endDate: end,
      periodKey: ym,
      label: label,
      daySpan: dayDiff(start, end) + 1,
    );
  }
  if (granularity == 'year') {
    final shifted = shiftYear(today, offset);
    final y = parseLocalDate(shifted)!.year;
    final start = '$y-01-01';
    final end = '$y-12-31';
    return ReviewPeriod(
      granularity: 'year',
      startDate: start,
      endDate: end,
      periodKey: '$y',
      label: lang == 'en' ? '$y' : '$y年',
      daySpan: dayDiff(start, end) + 1,
    );
  }
  if (granularity == 'custom') {
    var start = (customStart != null && parseLocalDate(customStart) != null) ? customStart : today;
    var end = (customEnd != null && parseLocalDate(customEnd) != null) ? customEnd : start;
    if (start.compareTo(end) > 0) {
      final tmp = start;
      start = end;
      end = tmp;
    }
    return ReviewPeriod(
      granularity: 'custom',
      startDate: start,
      endDate: end,
      periodKey: '${start}_to_$end',
      label: lang == 'en' ? 'Custom Range' : '自定义范围',
      daySpan: dayDiff(start, end) + 1,
    );
  }

  // Default: week
  final mon = weekStart(shiftDate(today, offset * 7));
  final sun = shiftDate(mon, 6);
  final wkKey = isoWeekKey(mon);
  return ReviewPeriod(
    granularity: 'week',
    startDate: mon,
    endDate: sun,
    periodKey: wkKey,
    label: wkKey,
    daySpan: 7,
  );
}

bool _inRange(String ymd, ReviewPeriod p) =>
    ymd.compareTo(p.startDate) >= 0 && ymd.compareTo(p.endDate) <= 0;

/// 复盘归档自动生成的文档（`复盘/` 或 `Reviews/` 前缀）不计入复盘「文档」统计，
/// 避免归档行为本身抬高计数与明细，口径对齐 PWA `isGeneratedReviewDoc`。
bool _isGeneratedReviewDoc(String relPath) =>
    relPath.startsWith('复盘/') || relPath.startsWith('Reviews/');

ReviewSnapshot computeReview(
  WorkspaceData data,
  ReviewPeriod period,
  String today, {
  List<DocEntry> docEntries = const <DocEntry>[],
}) {
  final activeTasks = data.tasks.where((t) => t.isActive).toList();
  final activeNotes = data.notes.where((n) => n.isActive).toList();
  final projNames = <String, String>{
    for (final p in data.projects.where((p) => p.isActive)) p.id: p.name,
  };

  final doneTasks = <Task>[];
  final createdTasks = <Task>[];
  final dayCounts = <String, int>{};
  final prioDist = <int, int>{1: 0, 2: 0, 3: 0, 4: 0};
  final projCounts = <String, int>{};
  final flowCounts = <String, int>{'todo': 0, 'doing': 0, 'confirm': 0, 'done': 0};

  for (final t in activeTasks) {
    flowCounts[t.status] = (flowCounts[t.status] ?? 0) + 1;
    final createdYmd = formatDate(DateTime.fromMillisecondsSinceEpoch(t.createdAt));
    if (_inRange(createdYmd, period)) {
      createdTasks.add(t);
    }
    if (t.done && t.doneAt != null) {
      final doneYmd = formatDate(DateTime.fromMillisecondsSinceEpoch(t.doneAt!));
      if (_inRange(doneYmd, period)) {
        doneTasks.add(t);
        dayCounts[doneYmd] = (dayCounts[doneYmd] ?? 0) + 1;
        prioDist[t.prio] = (prioDist[t.prio] ?? 0) + 1;
        final pid = t.projectId;
        projCounts[pid] = (projCounts[pid] ?? 0) + 1;
      }
    }
  }

  final notes = activeNotes.where((n) {
    final ymd = formatDate(DateTime.fromMillisecondsSinceEpoch(n.createdAt));
    return _inRange(ymd, period);
  }).toList();

  final docs = docEntries.where((d) {
    if (d.isDir || d.updatedAt <= 0) return false;
    if (_isGeneratedReviewDoc(d.relPath)) return false;
    final ymd = formatDate(DateTime.fromMillisecondsSinceEpoch(d.updatedAt));
    return _inRange(ymd, period);
  }).toList();

  // 三卡明细排序对齐 PC（anchor/src/domain/review.ts）：最近变更在前；
  // 文档同时间戳时按路径升序兜底，保证同一提交内批量文档的展示顺序确定
  doneTasks.sort((a, b) => (b.doneAt ?? b.updatedAt).compareTo(a.doneAt ?? a.updatedAt));
  createdTasks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  docs.sort((a, b) {
    final byTime = b.updatedAt.compareTo(a.updatedAt);
    return byTime != 0 ? byTime : a.relPath.compareTo(b.relPath);
  });

  ({String date, int count})? bestDay;
  for (final e in dayCounts.entries) {
    if (bestDay == null || e.value > bestDay.count || (e.value == bestDay.count && e.key.compareTo(bestDay.date) > 0)) {
      bestDay = (date: e.key, count: e.value);
    }
  }

  final doneCount = doneTasks.length;
  final createdCount = createdTasks.length;
  final completionRate = createdCount > 0 ? ((doneCount / createdCount) * 100).round().clamp(0, 100) : (doneCount > 0 ? 100 : 0);
  final p1Share = doneCount > 0 ? (((prioDist[1] ?? 0) / doneCount) * 100).round() : 0;

  final effortByProject = projCounts.entries.map((e) {
    final name = e.key.isEmpty ? '' : (projNames[e.key] ?? '');
    final share = doneCount > 0 ? ((e.value / doneCount) * 100).round() : 0;
    return ProjectEffortItem(projectId: e.key, name: name, count: e.value, share: share);
  }).toList()
    ..sort((a, b) => b.count.compareTo(a.count));

  return ReviewSnapshot(
    period: period,
    personal: ReviewPersonalStats(
      doneCount: doneCount,
      createdCount: createdCount,
      completionRate: completionRate,
      notesCount: notes.length,
      docsCount: docs.length,
      bestDay: bestDay,
      prioDist: prioDist,
      p1Share: p1Share,
      effortByProject: effortByProject,
      doneTasks: doneTasks,
      createdTasks: createdTasks,
      notes: notes,
      docs: docs,
      flowCounts: flowCounts,
    ),
  );
}

({String folderRelPath, String baseTitle}) resolveReviewDocTarget(ReviewPeriod period, {String lang = 'zh'}) {
  final zh = lang != 'en';
  final folder = switch (period.granularity) {
    'day' => zh ? '复盘/日复盘' : 'Reviews/Daily',
    'week' => zh ? '复盘/周复盘' : 'Reviews/Weekly',
    'month' => zh ? '复盘/月复盘' : 'Reviews/Monthly',
    'year' => zh ? '复盘/年复盘' : 'Reviews/Yearly',
    _ => zh ? '复盘/自定义' : 'Reviews/Custom',
  };
  return (folderRelPath: folder, baseTitle: period.periodKey);
}
