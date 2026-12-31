import 'dart:async';
import 'dart:math' as math;

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/lunar.dart';
import 'package:anchor_mobile/domain/task_content.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/swipeable_task_row.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

enum _TaskFilter { today, overdue, week, month, all, done }

class TasksTab extends ConsumerStatefulWidget {
  const TasksTab({super.key});

  @override
  ConsumerState<TasksTab> createState() => _TasksTabState();
}

class _TasksTabState extends ConsumerState<TasksTab> {
  _TaskFilter _filter = _TaskFilter.today;
  String _projectId = '';
  String? _localViewMode;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _fabReceded = false;
  Timer? _fabRestoreTimer;

  @override
  void dispose() {
    _fabRestoreTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification &&
        (notification.scrollDelta?.abs() ?? 0) > 0.5) {
      _fabRestoreTimer?.cancel();
      if (!_fabReceded) {
        setState(() => _fabReceded = true);
      }
      _fabRestoreTimer = Timer(const Duration(milliseconds: 320), () {
        if (!mounted) return;
        if (_fabReceded) setState(() => _fabReceded = false);
      });
    } else if (notification is ScrollEndNotification && _fabReceded) {
      _fabRestoreTimer?.cancel();
      _fabRestoreTimer = Timer(const Duration(milliseconds: 320), () {
        if (!mounted) return;
        if (_fabReceded) setState(() => _fabReceded = false);
      });
    }
    return false;
  }

  List<Task> _filterTasks(List<Task> all, _TaskFilter f, String today) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final active = all.where((t) => t.isActive);
    final wStart = weekStart(today);
    final wEnd = shiftDate(wStart, 6);
    final monthPrefix = today.substring(0, 7);

    final list = active.where((t) {
      if (_projectId.isNotEmpty && t.projectId != _projectId) return false;
      if (q.isNotEmpty &&
          !t.title.toLowerCase().contains(q) &&
          !t.note.toLowerCase().contains(q)) {
        return false;
      }
      return switch (f) {
        _TaskFilter.today => !t.done && t.due == today,
        _TaskFilter.overdue => !t.done && t.due.isNotEmpty && t.due.compareTo(today) < 0,
        _TaskFilter.week =>
          !t.done && t.due.isNotEmpty && t.due.compareTo(wStart) >= 0 && t.due.compareTo(wEnd) <= 0,
        _TaskFilter.month => !t.done && t.due.startsWith(monthPrefix),
        _TaskFilter.all => !t.done,
        _TaskFilter.done => t.done,
      };
    }).toList();

    list.sort((a, b) {
      if (f == _TaskFilter.done) {
        final da = a.doneAt ?? a.updatedAt;
        final db = b.doneAt ?? b.updatedAt;
        return db.compareTo(da);
      }
      if (a.done != b.done) return a.done ? 1 : -1;
      final pc = a.prio.compareTo(b.prio);
      if (pc != 0) return pc;
      if (a.due != b.due) {
        if (a.due.isEmpty) return 1;
        if (b.due.isEmpty) return -1;
        return a.due.compareTo(b.due);
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  Future<void> _showQuickReschedule(Task task, String today, AnchorStrings s) async {
    final notifier = ref.read(workbenchProvider.notifier);
    final t = context.tokens;
    final wStart = weekStart(today);
    final weekend = shiftDate(wStart, 5);
    final nextMon = shiftDate(wStart, 7);

    await showAnchorSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(
                s.t('快速改期：${task.title}', 'Quick Reschedule: ${task.title}'),
                style: TextStyle(color: t.text2, fontSize: 13.5, fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: Icon(LucideIcons.sun, size: 18, color: t.accent),
              title: Text('${s.today} ($today)'),
              onTap: () {
                Navigator.of(ctx).pop();
                notifier.updateTaskDue(task.id, today);
              },
            ),
            ListTile(
              leading: Icon(LucideIcons.sunrise, size: 18, color: t.statusOrange),
              title: Text('${s.tomorrow} (${shiftDate(today, 1)})'),
              onTap: () {
                Navigator.of(ctx).pop();
                notifier.updateTaskDue(task.id, shiftDate(today, 1));
              },
            ),
            ListTile(
              leading: Icon(LucideIcons.calendar, size: 18, color: t.statusSky),
              title: Text(s.t('本周末 ($weekend)', 'This Weekend ($weekend)')),
              onTap: () {
                Navigator.of(ctx).pop();
                notifier.updateTaskDue(task.id, weekend);
              },
            ),
            ListTile(
              leading: Icon(LucideIcons.calendarArrowUp, size: 18, color: t.statusGreen),
              title: Text(s.t('下周一 ($nextMon)', 'Next Monday ($nextMon)')),
              onTap: () {
                Navigator.of(ctx).pop();
                notifier.updateTaskDue(task.id, nextMon);
              },
            ),
            if (task.due.isNotEmpty)
              ListTile(
                leading: Icon(LucideIcons.calendarOff, size: 18, color: t.text3),
                title: Text(s.clearDate),
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.updateTaskDue(task.id, '');
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final viewMode = _localViewMode ?? state.uiPrefs.tasksViewMode;

    final allTasks = state.workspace.tasks;
    final activeTasks = allTasks.where((e) => e.isActive).toList();
    final activeProjects = state.workspace.projects.where((p) => p.isActive).toList();
    final projectById = {for (final p in activeProjects) p.id: p};

    final todayAll = activeTasks.where((e) => e.due == state.today).toList();
    final todayDone = todayAll.where((e) => e.done).length;
    final lunar = getLunarDate(state.today);
    final parsedToday = parseLocalDate(state.today);
    final dayNum = parsedToday?.day.toString() ?? state.today.substring(8);
    // 中文显示农历月（无农历则显示「N月」），英文只显示月份数字
    final monthStr = state.uiPrefs.lang == 'zh'
        ? (lunar?.month ?? '${parsedToday?.month ?? ''}月')
        : '${parsedToday?.month ?? ''}';

    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            // Today Compass Hero (24-tick radial ring + big day + progress track — matches PWA!)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  _TodayCompassDial(
                    done: todayDone,
                    total: todayAll.length,
                    accent: t.accent,
                    track: t.text4.withValues(alpha: 0.35),
                    textColor: t.text1,
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayNum,
                        style: TextStyle(
                          color: t.text1,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${weekdayLabel(state.today, lang: state.uiPrefs.lang)} · $monthStr',
                        style: TextStyle(color: t.text3, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(s.filterToday, style: TextStyle(color: t.text3, fontSize: 11.5)),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: todayAll.isEmpty ? 0.0 : todayDone / todayAll.length,
                                minHeight: 4,
                                backgroundColor: t.bgSubtle,
                                valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 3 段全圆角液态胶囊切换条（列表 / 状态看板 / 项目看板）：本地即时切换 + 静默持久化，不广播重建后台 4 个页签
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: LiquidSegmentedBar<String>(
                key: const ValueKey<String>('tasks_view_segmented_bar'),
                value: viewMode,
                height: 42,
                options: [
                  (key: 'list', label: s.t('列表', 'List')),
                  (key: 'status', label: s.t('状态看板', 'Status')),
                  (key: 'project', label: s.t('项目看板', 'Projects')),
                ],
                onChanged: (v) {
                  setState(() => _localViewMode = v);
                  // 静默写盘持久化，避免触发全局 workbenchProvider 广播唤醒后台复盘/日程/知识库重算
                  PrefsStore().saveUiPrefs(state.uiPrefs.copyWith(tasksViewMode: v));
                },
              ),
            ),

            if (viewMode == 'list')
              Expanded(
                child: _buildListView(
                  context: context,
                  allTasks: allTasks,
                  activeProjects: activeProjects,
                  projectById: projectById,
                  today: state.today,
                  s: s,
                  notifier: notifier,
                ),
              )
            else if (viewMode == 'status')
              Expanded(
                child: _StatusBoardPager(
                  activeTasks: activeTasks,
                  projectById: projectById,
                  today: state.today,
                  s: s,
                  notifier: notifier,
                  onReschedule: (task) => _showQuickReschedule(task, state.today, s),
                ),
              )
            else
              Expanded(
                child: _ProjectBoardPager(
                  activeTasks: activeTasks,
                  activeProjects: activeProjects,
                  s: s,
                  notifier: notifier,
                  onReschedule: (task) => _showQuickReschedule(task, state.today, s),
                ),
              ),
          ],
        ),
        ),

        Positioned(
          right: 18,
          bottom: navBarFabBottomOffset(context, state.uiPrefs.navStyle),
          child: AnimatedOpacity(
            opacity: _fabReceded ? 0.36 : 1.0,
            duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedScale(
              scale: _fabReceded ? 0.84 : 1.0,
              duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: ScaleOnPress(
                pressedScale: 0.90,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: FloatingActionButton(
                    heroTag: 'fab_tasks',
                    shape: const CircleBorder(),
                    elevation: 3,
                    onPressed: () => showAnchorPage<void>(
                      context: context,
                      builder: (_) => TaskEditorSheet(
                        initialDue: _filter == _TaskFilter.today ? state.today : '',
                        initialProjectId: _projectId,
                      ),
                    ),
                    child: const Icon(LucideIcons.plus, size: 21),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildListView({
    required BuildContext context,
    required List<Task> allTasks,
    required List<Project> activeProjects,
    required Map<String, Project> projectById,
    required String today,
    required AnchorStrings s,
    required WorkbenchNotifier notifier,
  }) {
    final t = context.tokens;
    final visible = _filterTasks(allTasks, _filter, today);
    final overdueCount = _filterTasks(allTasks, _TaskFilter.overdue, today).length;
    final filterSpecs = [
      (_TaskFilter.today, s.filterToday),
      (_TaskFilter.overdue, s.filterOverdue),
      (_TaskFilter.week, s.filterWeek),
      (_TaskFilter.month, s.filterMonth),
      (_TaskFilter.all, s.filterAll),
      (_TaskFilter.done, s.filterDone),
    ];

    return Column(
      children: [
        // Inline task filter input ("筛选待办..." — matches PWA!)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: s.t('筛选待办…', 'Filter tasks…'),
              prefixIcon: Icon(LucideIcons.search, size: 17, color: t.text3),
              isDense: true,
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(LucideIcons.x, size: 16, color: t.text3),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
        ),

        // Compact solid-accent active filter pills (matches PWA!)
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            itemCount: filterSpecs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 7),
            itemBuilder: (_, i) {
              final spec = filterSpecs[i];
              final count = _filterTasks(allTasks, spec.$1, today).length;
              final sel = _filter == spec.$1;
              final isAlert = spec.$1 == _TaskFilter.overdue && count > 0;
              return InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _filter = spec.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: sel ? t.accent : t.bgSubtle,
                    borderRadius: BorderRadius.circular(18),
                    border: isAlert && !sel
                        ? Border.all(color: t.statusRed.withValues(alpha: 0.5))
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        spec.$2,
                        style: TextStyle(
                          color: sel ? t.accentInk : (isAlert ? t.statusRed : t.text2),
                          fontSize: 12.5,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$count',
                        style: TextStyle(
                          color: sel
                              ? t.accentInk.withValues(alpha: 0.85)
                              : (isAlert ? t.statusRed : t.text3),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        if (activeProjects.isNotEmpty)
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              itemCount: activeProjects.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                if (i == 0) {
                  return _ProjectPill(
                    label: s.all,
                    selected: _projectId.isEmpty,
                    onTap: () => setState(() => _projectId = ''),
                  );
                }
                final p = activeProjects[i - 1];
                return _ProjectPill(
                  label: p.name,
                  dotColor: projectColorToFlutter(p.color),
                  selected: _projectId == p.id,
                  onTap: () => setState(() => _projectId = p.id),
                );
              },
            ),
          ),

        if (_filter == _TaskFilter.overdue && overdueCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => notifier.postponeOverdueTasks(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: t.statusOrangeSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.calendarArrowUp, size: 16, color: t.statusOrange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.postponeOverdue,
                        style: TextStyle(color: t.statusOrange, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(LucideIcons.chevronRight, size: 15, color: t.statusOrange),
                  ],
                ),
              ),
            ),
          ),

        Expanded(
          child: visible.isEmpty
              ? (_filter == _TaskFilter.today &&
                      _searchCtrl.text.trim().isEmpty &&
                      _filterTasks(allTasks, _TaskFilter.done, today).isNotEmpty
                  ? _buildTodayClearedCard(
                      context: context,
                      doneCount: _filterTasks(allTasks, _TaskFilter.done, today).length,
                      today: today,
                      s: s,
                    )
                  : AnchorEmptyState(icon: LucideIcons.circleCheck, message: s.noTasks))
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    MediaQuery.paddingOf(context).bottom + 148,
                  ),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final task = visible[i];
                    return SwipeableTaskRow(
                      key: ValueKey<String>('swipe_task_${task.id}'),
                      done: task.done,
                      completeLabel: s.t('完成', 'Done'),
                      reopenLabel: s.t('重开', 'Reopen'),
                      rescheduleLabel: s.t('改期', 'Reschedule'),
                      borderRadius: 15,
                      onToggleDone: () => notifier.toggleTaskDone(task.id),
                      onReschedule: () => _showQuickReschedule(task, today, s),
                      child: _TaskRowCard(
                        task: task,
                        project: projectById[task.projectId],
                        today: today,
                        strings: s,
                        onToggle: () => notifier.toggleTaskDone(task.id),
                        onLongPress: () => _showQuickReschedule(task, today, s),
                        onTap: () => showAnchorPage<void>(
                          context: context,
                          builder: (_) => TaskEditorSheet(initialTask: task),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 「今日」待办清空且存在历史已完成待办时的温暖总结引导卡（对齐 PWA）。
  Widget _buildTodayClearedCard({
    required BuildContext context,
    required int doneCount,
    required String today,
    required AnchorStrings s,
  }) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 20, 16, MediaQuery.paddingOf(context).bottom + 148),
      child: Container(
        key: const ValueKey<String>('tasks_today_cleared_card'),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: anchorCardDecoration(context, radius: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: t.statusGreenSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(LucideIcons.circleCheck, size: 24, color: t.statusGreen),
            ),
            const SizedBox(height: 12),
            Text(
              s.t('今日待办已清空 · 最近已完成 $doneCount 项', 'All clear today · $doneCount completed'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: t.text1,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.t(
                '今天节奏很稳，随时可以补一条新待办或回看已完成记录。',
                'Steady pace today — add a new task or review completed ones.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.text3, fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.accent,
                    foregroundColor: t.accentInk,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => showAnchorPage<void>(
                    context: context,
                    builder: (_) => TaskEditorSheet(
                      initialDue: today,
                      initialProjectId: _projectId,
                    ),
                  ),
                  icon: const Icon(LucideIcons.plus, size: 15),
                  label: Text(s.newTask, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.text1,
                    side: BorderSide(color: t.hairline),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    HapticTap.tap();
                    setState(() => _filter = _TaskFilter.done);
                  },
                  child: Text(
                    s.t('查看已完成', 'View Completed'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 24-tick radial compass dial matching `anchor-pwa` TodayGauge.
class _TodayCompassDial extends StatelessWidget {
  const _TodayCompassDial({
    required this.done,
    required this.total,
    required this.accent,
    required this.track,
    required this.textColor,
  });

  final int done;
  final int total;
  final Color accent;
  final Color track;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final ratio = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    return SizedBox(
      width: 52,
      height: 52,
      child: CustomPaint(
        painter: _CompassTickPainter(ratio: ratio, accent: accent, track: track),
        child: Center(
          child: Text(
            '$done/$total',
            style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

class _CompassTickPainter extends CustomPainter {
  _CompassTickPainter({required this.ratio, required this.accent, required this.track});

  final double ratio;
  final Color accent;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const ticks = 24;
    final lit = (ticks * ratio).round();
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2 - 1;
    final innerR = outerR - 6;

    for (var i = 0; i < ticks; i++) {
      final angle = -math.pi / 2 + (i * 2 * math.pi / ticks);
      final isMajor = i % 6 == 0;
      final paint = Paint()
        ..color = i < lit ? accent : track
        ..strokeWidth = isMajor ? 1.8 : 1.1
        ..strokeCap = StrokeCap.round;
      final p1 = Offset(
        center.dx + (innerR - (isMajor ? 1.5 : 0)) * math.cos(angle),
        center.dy + (innerR - (isMajor ? 1.5 : 0)) * math.sin(angle),
      );
      final p2 = Offset(
        center.dx + outerR * math.cos(angle),
        center.dy + outerR * math.sin(angle),
      );
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CompassTickPainter old) =>
      old.ratio != ratio || old.accent != accent || old.track != track;
}

class _ProjectPill extends StatelessWidget {
  const _ProjectPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? t.accentSoft : t.bgSubtle,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? t.accent : t.hairlineSoft),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? t.accent : t.text3,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskRowCard extends StatelessWidget {
  const _TaskRowCard({
    required this.task,
    required this.project,
    required this.today,
    required this.strings,
    required this.onToggle,
    required this.onTap,
    this.onLongPress,
    this.showFlowBtn = false,
    this.onSetStatus,
  });

  final Task task;
  final Project? project;
  final String today;
  final AnchorStrings strings;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  /// 长按快捷改期（仅列表视图接线；看板列内不挂长按）
  final VoidCallback? onLongPress;

  /// 是否渲染卡底「状态流转按钮组」（状态看板列内为 true，列表视图为 false）
  final bool showFlowBtn;

  /// 流转到目标状态；为空时按钮不显示（避免看板列里出现点不动的按钮）
  final ValueChanged<String>? onSetStatus;

  String _formatShortDue(String due, String? startTime) {
    final shortDate = due.length >= 10 ? due.substring(5) : due;
    if (startTime != null && startTime.isNotEmpty) {
      return '$shortDate $startTime';
    }
    return shortDate;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pColor = prioColor(task.prio, t);
    final isOverdue = !task.done && task.due.isNotEmpty && task.due.compareTo(today) < 0;
    // 正文摘要：首行与标题重复时自动跳过，空串则不渲染副标题行
    final secondary = taskSecondaryPreview(title: task.title, note: task.note);
    final st = task.status.isEmpty ? (task.done ? 'done' : 'todo') : task.status;
    final projColor = project != null ? projectColorToFlutter(project!.color) : null;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Opacity(
        opacity: task.done ? 0.72 : 1,
        child: Container(
          // 对齐 PWA `renderTaskRow`：扁平卡面（--surface + 0.5px --line），圆角 12，padding 10/12
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.line, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // 逾期左侧 2px 红条（PWA 同款）
              if (isOverdue)
                Positioned(
                  left: 0,
                  top: 8,
                  bottom: 8,
                  child: Container(
                    width: 2,
                    decoration: BoxDecoration(
                      color: t.statusRed,
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(999)),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 勾选环：未完成 = 优先级色 1.6px 描边 + 10% 底色；完成 = 绿色实底 + 反白勾
                    // （对齐 PWA `renderTaskRow` 的 done ? status-green : color-mix(prio 10%)）
                    GestureDetector(
                      onTap: onToggle,
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1, right: 8, bottom: 4),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: task.done
                                ? t.statusGreen
                                : pColor.withValues(alpha: 0.10),
                            border: Border.all(
                              color: task.done ? t.statusGreen : pColor,
                              width: 1.6,
                            ),
                          ),
                          child: task.done
                              ? Icon(LucideIcons.check, size: 12, color: t.statusGreenInk)
                              : null,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  task.title,
                                  style: TextStyle(
                                    color: t.text1,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                    height: 1.4,
                                    decoration: task.done ? TextDecoration.lineThrough : null,
                                    decorationColor: t.text1,
                                  ),
                                ),
                              ),
                              if (task.rolls > 0) ...[
                                const SizedBox(width: 6),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(LucideIcons.rotateCw, size: 11, color: t.statusOrange),
                                    const SizedBox(width: 2),
                                    Text(
                                      '${task.rolls}',
                                      style: TextStyle(
                                        color: t.statusOrange,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                          if (secondary.isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(
                              secondary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: t.text3, fontSize: 12.5, height: 1.4),
                            ),
                          ],
                          const SizedBox(height: 6),
                          // 标签顺序对齐 PWA：P → 项目 → 日期 → 状态
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _MetaBadge(
                                text: 'P${task.prio}',
                                fg: pColor,
                                bg: t.bgSubtle,
                              ),
                              if (project != null && projColor != null)
                                _MetaBadge(
                                  text: project!.name,
                                  fg: projColor,
                                  bg: projColor.withValues(alpha: 0.14),
                                  dot: projColor,
                                ),
                              if (task.due.isNotEmpty)
                                _MetaBadge(
                                  icon: LucideIcons.calendar,
                                  text: task.due == today
                                      ? strings.today
                                      : _formatShortDue(task.due, task.startTime),
                                  fg: isOverdue ? t.statusRed : t.text2,
                                  bg: isOverdue ? t.statusRedSoft : t.bgSubtle,
                                ),
                              if (!showFlowBtn && st != 'todo' && st != 'done')
                                _MetaBadge(
                                  text: strings.statusLabel(st),
                                  fg: t.accent,
                                  bg: t.accentSoft,
                                ),
                            ],
                          ),
                          // 看板视图：卡底状态流转按钮组（对齐 PWA showFlowBtn 分支）
                          if (showFlowBtn && onSetStatus != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.only(top: 8),
                              decoration: BoxDecoration(
                                border: Border(top: BorderSide(color: t.hairlineSoft, width: 0.5)),
                              ),
                              child: Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: kTaskStatusOrder.where((target) => target != st).map((target) {
                                  final idx = kTaskStatusOrder.indexOf(st);
                                  final next = idx >= 0 && idx + 1 < kTaskStatusOrder.length
                                      ? kTaskStatusOrder[idx + 1]
                                      : null;
                                  final isNext = target == next;
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(7),
                                    onTap: () => onSetStatus!(target),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isNext ? t.accentSoft : t.bgSubtle,
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isNext) ...[
                                            Icon(LucideIcons.arrowRight, size: 11, color: t.accent),
                                            const SizedBox(width: 2),
                                          ],
                                          Text(
                                            strings.statusLabel(target),
                                            style: TextStyle(
                                              color: isNext ? t.accent : t.text3,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.text, required this.fg, required this.bg, this.icon, this.dot});

  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;

  /// 项目前缀色点（对齐 PWA 项目胶囊：色点 + 名称）
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 4),
          ] else if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// 看板分页容器：整屏横向 [PageView]，每页一列（`viewportFraction: 0.88`），
/// 邻页通过 `Transform.scale` + `Opacity` 做风琴过渡，底部页码圆点（当前页为加长胶囊，可点击跳转）。
class _BoardPager extends StatefulWidget {
  const _BoardPager({
    required this.itemCount,
    required this.pageBuilder,
    this.labels,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index) pageBuilder;

  /// 可选分页文字标签（如状态看板的 `待办 / 进行中 / 待确认 / 已完成`），展示在分页圆点旁并支持点击直达。
  final List<String>? labels;

  @override
  State<_BoardPager> createState() => _BoardPagerState();
}

class _BoardPagerState extends State<_BoardPager> {
  // 对齐 PWA 看板分页器：每页 100% 宽（flex: 0 0 100% + padding 0 16px），
  // 不再用 0.88 露出邻页（Playwright 对比中 Flutter 列宽比 PWA 窄一圈即为该差异）
  late final PageController _controller = PageController(viewportFraction: 1.0);
  int _current = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _controller,
            padEnds: true,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            itemCount: widget.itemCount,
            onPageChanged: (i) => setState(() => _current = i),
            itemBuilder: (context, i) {
              return AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  // 按滚动进度计算与当前页的距离，驱动邻页风琴缩放与淡出
                  var page = _current.toDouble();
                  if (_controller.hasClients && _controller.position.haveDimensions) {
                    page = _controller.page ?? page;
                  }
                  final delta = (page - i).abs().clamp(0.0, 1.0);
                  final scale = 1.0 - 0.06 * delta;
                  final opacity = 1.0 - 0.38 * delta;
                  return Opacity(
                    opacity: opacity,
                    child: Transform.scale(scale: scale, child: child),
                  );
                },
                child: Padding(
                  // 与列表 / TAB 栏同宽：左右 16（对齐 PWA 页容器 padding: '0 16px'）
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: widget.pageBuilder(context, i),
                ),
              );
            },
          ),
        ),
        // 底部页码圆点（状态看板附带可点击状态文字标签，点击可 animateToPage 跳转）
        Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 84),
          child: widget.labels != null && widget.labels!.length == widget.itemCount
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(widget.itemCount, (i) {
                      final active = i == _current;
                      return PressableScale(
                        pressedScale: 0.94,
                        haptics: false,
                        onTap: () {
                          HapticTap.tap();
                          _controller.animateToPage(
                            i,
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        },
                        child: AnimatedContainer(
                          key: ValueKey<String>('board_pager_label_$i'),
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                          decoration: BoxDecoration(
                            color: active ? t.accentSoft : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: active ? t.accent.withValues(alpha: 0.45) : Colors.transparent,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                width: active ? 12 : 5.5,
                                height: 5.5,
                                decoration: BoxDecoration(
                                  color: active ? t.accent : t.text4.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.labels![i],
                                style: TextStyle(
                                  color: active ? t.accent : t.text3,
                                  fontSize: 11.5,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(widget.itemCount, (i) {
                    final active = i == _current;
                    return PressableScale(
                      pressedScale: 0.9,
                      haptics: false,
                      onTap: () => _controller.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          width: active ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: active ? t.accent : t.text4.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
        ),
      ],
    );
  }
}

/// 状态看板：4 个状态（待办 / 进行中 / 待确认 / 已完成）各占一页，整屏一列、左右滑动切换。
///
/// 列内卡片与列表视图共用 [_TaskRowCard]（勾选环 / 标签胶囊 / 状态流转按钮组一致），
/// 排序与空态文案对齐 PWA `renderStatusColumn`（prio 升序 + updatedAt 降序，空态「暂无任务」）。
class _StatusBoardPager extends StatelessWidget {
  const _StatusBoardPager({
    required this.activeTasks,
    required this.projectById,
    required this.today,
    required this.s,
    required this.notifier,
    required this.onReschedule,
  });

  final List<Task> activeTasks;
  final Map<String, Project> projectById;
  final String today;
  final AnchorStrings s;
  final WorkbenchNotifier notifier;
  final ValueChanged<Task> onReschedule;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _BoardPager(
      itemCount: kTaskStatusOrder.length,
      labels: kTaskStatusOrder.map(s.statusLabel).toList(growable: false),
      pageBuilder: (context, colIdx) {
        final st = kTaskStatusOrder[colIdx];
        // 对齐 PWA：先按状态过滤，再按 prio 升序 / updatedAt 降序排（列表视图的排序口径不能直接套用，
        // 这里显式重排，避免看板列内出现优先级乱序）
        final colTasks = activeTasks.where((e) => e.status == st).toList()
          ..sort((a, b) {
            final pc = a.prio.compareTo(b.prio);
            if (pc != 0) return pc;
            return b.updatedAt.compareTo(a.updatedAt);
          });
        return Container(
          decoration: BoxDecoration(
            color: t.bgCardSolid,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.hairlineSoft),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 9),
                child: Row(
                  children: [
                    Text(
                      s.statusLabel(st),
                      style: TextStyle(color: t.text1, fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 6),
                    Text('${colTasks.length}', style: TextStyle(color: t.text3, fontSize: 12)),
                  ],
                ),
              ),
              Divider(height: 1, color: t.hairlineSoft),
              Expanded(
                child: colTasks.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 36),
                        child: Center(
                          child: Text(
                            s.t('暂无任务', 'No tasks'),
                            style: TextStyle(color: t.text4, fontSize: 12.5),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                        itemCount: colTasks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final task = colTasks[i];
                          return SwipeableTaskRow(
                            key: ValueKey<String>('swipe_status_${task.id}'),
                            done: task.done,
                            completeLabel: s.t('完成', 'Done'),
                            reopenLabel: s.t('重开', 'Reopen'),
                            rescheduleLabel: s.t('改期', 'Reschedule'),
                            borderRadius: 15,
                            onToggleDone: () => notifier.toggleTaskDone(task.id),
                            onReschedule: () => onReschedule(task),
                            child: _TaskRowCard(
                              task: task,
                              project: projectById[task.projectId],
                              today: today,
                              strings: s,
                              showFlowBtn: true,
                              onSetStatus: (target) => notifier.setTaskStatus(task.id, target),
                              onToggle: () => notifier.toggleTaskDone(task.id),
                              onLongPress: () => onReschedule(task),
                              onTap: () => showAnchorPage<void>(
                                context: context,
                                builder: (_) => TaskEditorSheet(initialTask: task),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 项目看板：每个项目一列（无归属任务归入末尾「未分组」列），整屏一列、左右滑动切换。
class _ProjectBoardPager extends StatelessWidget {
  const _ProjectBoardPager({
    required this.activeTasks,
    required this.activeProjects,
    required this.s,
    required this.notifier,
    required this.onReschedule,
  });

  final List<Task> activeTasks;
  final List<Project> activeProjects;
  final AnchorStrings s;
  final WorkbenchNotifier notifier;
  final ValueChanged<Task> onReschedule;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (activeProjects.isEmpty) {
      return AnchorEmptyState(
        icon: LucideIcons.folderKanban,
        message: s.t('暂无项目，可在新建待办时快速创建项目', 'No projects yet. Create one inside Task Editor.'),
      );
    }
    final projectIds = activeProjects.map((p) => p.id).toSet();
    // 未绑定项目（或项目已删除）的活跃任务单独作为「未分组」列
    final ungrouped = activeTasks.where((e) => e.projectId.isEmpty || !projectIds.contains(e.projectId)).toList();
    final columnCount = activeProjects.length + (ungrouped.isEmpty ? 0 : 1);

    return _BoardPager(
      itemCount: columnCount,
      pageBuilder: (context, idx) {
        if (idx < activeProjects.length) {
          final proj = activeProjects[idx];
          return _buildProjectColumn(context, proj, activeTasks.where((e) => e.projectId == proj.id).toList());
        }
        // 未分组列
        final c = t.statusGray;
        return Container(
          decoration: BoxDecoration(
            color: t.bgCardSolid,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.hairlineSoft),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Container(
                height: 2,
                decoration: BoxDecoration(
                  color: c,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.t('未分组', 'Ungrouped'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.text1, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${ungrouped.length}',
                      style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildTaskList(context, ungrouped, c, showStatusChip: false)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProjectColumn(BuildContext context, Project proj, List<Task> colTasks) {
    final t = context.tokens;
    final pColor = projectColorToFlutter(proj.color);
    final doneCount = colTasks.where((e) => e.done).length;
    final ratio = colTasks.isEmpty ? 0.0 : doneCount / colTasks.length;

    // 排序对齐 PWA：未完成在前 → 优先级升序 → 截止日期升序
    final sorted = [...colTasks]..sort((a, b) {
        final ad = a.done ? 1 : 0;
        final bd = b.done ? 1 : 0;
        if (ad != bd) return ad - bd;
        final pc = a.prio.compareTo(b.prio);
        if (pc != 0) return pc;
        final adue = a.due.isEmpty ? '9999-99-99' : a.due;
        final bdue = b.due.isEmpty ? '9999-99-99' : b.due;
        return adue.compareTo(bdue);
      });

    return Container(
      decoration: BoxDecoration(
        color: t.bgCardSolid,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.hairlineSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // 2px 项目色纯色顶线（对齐 PWA 项目看板列头）
          Container(
            height: 2,
            decoration: BoxDecoration(
              color: pColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: pColor, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    proj.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.text1, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '$doneCount/${colTasks.length}',
                  style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w700),
                ),
                IconButton(
                  icon: Icon(LucideIcons.trash2, size: 14, color: t.statusRed),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () async {
                    final ok = await showAnchorConfirm(
                      context: context,
                      title: s.delete,
                      message: s.t('删除项目「${proj.name}」？（任务将保留并解除绑定）', 'Delete project "${proj.name}"? Tasks will be kept.'),
                      confirmLabel: s.delete,
                      cancelLabel: s.cancel,
                      destructive: true,
                    );
                    if (ok) await notifier.softDeleteProject(proj.id);
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 3,
                backgroundColor: t.line,
                // 对齐 PWA：完成即全绿，否则用项目色
                valueColor: AlwaysStoppedAnimation<Color>(
                  ratio >= 1.0 && colTasks.isNotEmpty ? t.statusGreen : pColor,
                ),
              ),
            ),
          ),
          Expanded(child: _buildTaskList(context, sorted, pColor)),
          // 列底：在该项目下新建待办（按钮文字取项目色，对齐 PWA）
          InkWell(
            onTap: () => showAnchorPage<void>(
              context: context,
              builder: (_) => TaskEditorSheet(initialProjectId: proj.id),
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: t.hairlineSoft, width: 0.5)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(LucideIcons.plus, size: 14, color: pColor),
                  const SizedBox(width: 4),
                  Text(s.newTask, style: TextStyle(color: pColor, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 列内纵向滚动紧凑任务行（对齐 PWA `renderProjectColumn` 内联行）：
  /// 勾选环用**项目色**（而非优先级色），背景 bgSubtle，圆角 9，非待办态显示状态胶囊。
  Widget _buildTaskList(BuildContext context, List<Task> colTasks, Color pColor, {bool showStatusChip = true}) {
    final t = context.tokens;
    if (colTasks.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 18),
            decoration: BoxDecoration(
              color: t.bgSubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              s.t('暂无关联待办，点下方「新建待办」添加', 'No tasks yet. Tap "New Task" below.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.text3, fontSize: 12),
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      itemCount: colTasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final task = colTasks[i];
        final st = task.status.isEmpty ? (task.done ? 'done' : 'todo') : task.status;
        return SwipeableTaskRow(
          key: ValueKey<String>('swipe_proj_${task.id}'),
          done: task.done,
          completeLabel: s.t('完成', 'Done'),
          reopenLabel: s.t('重开', 'Reopen'),
          rescheduleLabel: s.t('改期', 'Reschedule'),
          borderRadius: 9,
          onToggleDone: () => notifier.toggleTaskDone(task.id),
          onReschedule: () => onReschedule(task),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onLongPress: () => onReschedule(task),
            onTap: () => showAnchorPage<void>(
              context: context,
              builder: (_) => TaskEditorSheet(initialTask: task),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: t.bgSubtle,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => notifier.toggleTaskDone(task.id),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: task.done ? pColor : Colors.transparent,
                          border: Border.all(color: pColor, width: 1.5),
                        ),
                        child: task.done
                            ? Icon(LucideIcons.check, size: 10, color: t.statusGreenInk)
                            : null,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.text1,
                        fontSize: 13,
                        height: 1.35,
                        decoration: task.done ? TextDecoration.lineThrough : null,
                        decorationColor: t.text1,
                      ),
                    ),
                  ),
                  // 对齐 PWA：项目看板紧凑行不显示状态胶囊，未分组列也不显示
                  if (showStatusChip && !task.done && st != 'todo') ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: t.accentSoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        s.statusLabel(st),
                        style: TextStyle(color: t.accent, fontSize: 10.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
