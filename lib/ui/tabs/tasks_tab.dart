import 'dart:math' as math;

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/lunar.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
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
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
    final viewMode = state.uiPrefs.tasksViewMode;

    final allTasks = state.workspace.tasks;
    final activeTasks = allTasks.where((e) => e.isActive).toList();
    final activeProjects = state.workspace.projects.where((p) => p.isActive).toList();
    final projectById = {for (final p in activeProjects) p.id: p};

    final todayAll = activeTasks.where((e) => e.due == state.today).toList();
    final todayDone = todayAll.where((e) => e.done).length;
    final lunar = getLunarDate(state.today);
    final parsedToday = parseLocalDate(state.today);
    final dayNum = parsedToday?.day.toString() ?? state.today.substring(8);
    final monthStr = state.uiPrefs.lang == 'zh'
        ? (lunar?.month ?? '${parsedToday?.month ?? ''}月')
        : '${parsedToday?.month ?? ''}';

    return Stack(
      children: [
        Column(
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

            // Full-width 3-segment glass switcher (列表 / 状态看板 / 项目看板)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: t.bgCardSolid,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: t.hairlineSoft),
                ),
                child: Row(
                  children: [
                    ('list', s.t('列表', 'List')),
                    ('status', s.t('状态看板', 'Status')),
                    ('project', s.t('项目看板', 'Projects')),
                  ].map((m) {
                    final sel = viewMode == m.$1;
                    return Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => notifier.updateUiPrefs((p) => p.copyWith(tasksViewMode: m.$1)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: sel ? t.bgMuted : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: sel ? Border.all(color: t.hairline) : null,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            m.$2,
                            style: TextStyle(
                              color: sel ? t.text1 : t.text3,
                              fontSize: 13,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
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
                child: _buildStatusBoard(
                  context: context,
                  activeTasks: activeTasks,
                  projectById: projectById,
                  today: state.today,
                  s: s,
                  notifier: notifier,
                ),
              )
            else
              Expanded(
                child: _buildProjectBoard(
                  context: context,
                  activeTasks: activeTasks,
                  activeProjects: activeProjects,
                  today: state.today,
                  s: s,
                  notifier: notifier,
                ),
              ),
          ],
        ),

        Positioned(
          right: 18,
          bottom: 94,
          child: FloatingActionButton(
            heroTag: 'fab_tasks',
            onPressed: () => showAnchorSheet<void>(
              context: context,
              builder: (_) => TaskEditorSheet(
                initialDue: _filter == _TaskFilter.today ? state.today : '',
                initialProjectId: _projectId,
              ),
            ),
            child: const Icon(LucideIcons.plus, size: 22),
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
              ? AnchorEmptyState(icon: LucideIcons.circleCheck, message: s.noTasks)
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final task = visible[i];
                    return _TaskRowCard(
                      task: task,
                      project: projectById[task.projectId],
                      today: today,
                      strings: s,
                      onToggle: () => notifier.toggleTaskDone(task.id),
                      onLongPress: () => _showQuickReschedule(task, today, s),
                      onTap: () => showAnchorSheet<void>(
                        context: context,
                        builder: (_) => TaskEditorSheet(initialTask: task),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildStatusBoard({
    required BuildContext context,
    required List<Task> activeTasks,
    required Map<String, Project> projectById,
    required String today,
    required AnchorStrings s,
    required WorkbenchNotifier notifier,
  }) {
    final t = context.tokens;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 104),
      itemCount: kTaskStatusOrder.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, colIdx) {
        final st = kTaskStatusOrder[colIdx];
        final colTasks = activeTasks.where((e) => e.status == st).toList();
        final nextStatus = colIdx + 1 < kTaskStatusOrder.length
            ? kTaskStatusOrder[colIdx + 1]
            : null;
        return Container(
          width: 264,
          decoration: BoxDecoration(
            color: t.bgCardSolid,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.hairlineSoft),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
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
                child: ListView.separated(
                  padding: const EdgeInsets.all(10),
                  itemCount: colTasks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final task = colTasks[i];
                    final proj = projectById[task.projectId];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => showAnchorSheet<void>(
                        context: context,
                        builder: (_) => TaskEditorSheet(initialTask: task),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.hairlineSoft),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              task.title,
                              style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  'P${task.prio}${proj != null ? ' · ${proj.name}' : ''}',
                                  style: TextStyle(color: t.text3, fontSize: 11),
                                ),
                                const Spacer(),
                                if (nextStatus != null)
                                  InkWell(
                                    onTap: () => notifier.setTaskStatus(task.id, nextStatus),
                                    child: Text(
                                      '→ ${s.statusLabel(nextStatus)}',
                                      style: TextStyle(color: t.accent, fontSize: 11, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                              ],
                            ),
                          ],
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

  Widget _buildProjectBoard({
    required BuildContext context,
    required List<Task> activeTasks,
    required List<Project> activeProjects,
    required String today,
    required AnchorStrings s,
    required WorkbenchNotifier notifier,
  }) {
    final t = context.tokens;
    if (activeProjects.isEmpty) {
      return AnchorEmptyState(
        icon: LucideIcons.folderKanban,
        message: s.t('暂无项目，可在新建待办时快速创建项目', 'No projects yet. Create one inside Task Editor.'),
      );
    }

    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 104),
      itemCount: activeProjects.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, idx) {
        final proj = activeProjects[idx];
        final pColor = projectColorToFlutter(proj.color);
        final colTasks = activeTasks.where((e) => e.projectId == proj.id).toList();
        final doneCount = colTasks.where((e) => e.done).length;
        final ratio = colTasks.isEmpty ? 0.0 : doneCount / colTasks.length;

        return Container(
          width: 264,
          decoration: BoxDecoration(
            color: t.bgCardSolid,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.hairlineSoft),
          ),
          child: Column(
            children: [
              Container(
                height: 3,
                decoration: BoxDecoration(
                  color: pColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                child: Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: pColor, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        proj.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.text1, fontSize: 14.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('$doneCount/${colTasks.length}', style: TextStyle(color: t.text3, fontSize: 12)),
                    IconButton(
                      icon: Icon(LucideIcons.trash2, size: 14, color: t.text4),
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
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 4,
                    backgroundColor: t.bgSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(pColor),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  itemCount: colTasks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final task = colTasks[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => showAnchorSheet<void>(
                        context: context,
                        builder: (_) => TaskEditorSheet(initialTask: task),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.hairlineSoft),
                        ),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => notifier.toggleTaskDone(task.id),
                              child: Icon(
                                task.done ? LucideIcons.circleCheck : LucideIcons.circle,
                                size: 17,
                                color: task.done ? t.accent : prioColor(task.prio, t),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                task.title,
                                style: TextStyle(
                                  color: task.done ? t.text3 : t.text1,
                                  fontSize: 13.5,
                                  decoration: task.done ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              TextButton.icon(
                onPressed: () => showAnchorSheet<void>(
                  context: context,
                  builder: (_) => TaskEditorSheet(initialProjectId: proj.id),
                ),
                icon: Icon(LucideIcons.plus, size: 15, color: t.accent),
                label: Text(s.newTask, style: TextStyle(color: t.accent, fontSize: 12.5)),
              ),
            ],
          ),
        );
      },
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
    required this.onLongPress,
  });

  final Task task;
  final Project? project;
  final String today;
  final AnchorStrings strings;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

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

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: t.bgCardSolid,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.hairlineSoft),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: onToggle,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(top: 1, right: 12, bottom: 4),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: task.done ? t.accent : Colors.transparent,
                    border: Border.all(
                      color: task.done ? t.accent : pColor,
                      width: 2,
                    ),
                  ),
                  child: task.done
                      ? Icon(LucideIcons.check, size: 13, color: t.accentInk)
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
                            color: task.done ? t.text3 : t.text1,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            height: 1.45,
                            decoration: task.done ? TextDecoration.lineThrough : null,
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
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _MetaBadge(
                        text: 'P${task.prio}',
                        fg: pColor,
                        bg: pColor.withValues(alpha: 0.14),
                      ),
                      if (task.status != 'todo' && !task.done)
                        _MetaBadge(
                          text: strings.statusLabel(task.status),
                          fg: t.accent,
                          bg: t.accentSoft,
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
                      if (project != null)
                        _MetaBadge(
                          text: project!.name,
                          fg: projectColorToFlutter(project!.color),
                          bg: projectColorToFlutter(project!.color).withValues(alpha: 0.14),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.text, required this.fg, required this.bg, this.icon});

  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10.5, color: fg),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
