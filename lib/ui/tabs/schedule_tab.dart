import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/lunar.dart';
import 'package:anchor_mobile/domain/schedule.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class ScheduleTab extends ConsumerStatefulWidget {
  const ScheduleTab({super.key});

  @override
  ConsumerState<ScheduleTab> createState() => _ScheduleTabState();
}

class _ScheduleTabState extends ConsumerState<ScheduleTab> {
  late String _selectedDate;
  bool _showUnscheduled = false;

  @override
  void initState() {
    super.initState();
    _selectedDate = todayStr();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final compactWeek = state.uiPrefs.compactWeek;

    final dates = compactWeek
        ? buildWeekDates(_selectedDate)
        : buildMonthGridDates(_selectedDate);
    final counts = countTasksByDates(state.workspace.tasks, dates);
    final dayTasks = tasksForDate(state.workspace.tasks, _selectedDate);
    final unscheduled = unscheduledTasks(state.workspace.tasks);
    final projectById = {
      for (final p in state.workspace.projects.where((p) => p.isActive)) p.id: p,
    };

    final anchorMonth = _selectedDate.substring(0, 7);
    final weekHeaders = state.uiPrefs.lang == 'en'
        ? const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
        : const ['日', '一', '二', '三', '四', '五', '六'];

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
        // Calendar Header
        Row(
          children: [
            IconButton(
              icon: Icon(LucideIcons.chevronLeft, size: 18, color: t.text2),
              onPressed: () => setState(() {
                _selectedDate = compactWeek
                    ? shiftDate(_selectedDate, -7)
                    : shiftMonth(_selectedDate, -1);
              }),
            ),
            Text(
              anchorMonth,
              style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            IconButton(
              icon: Icon(LucideIcons.chevronRight, size: 18, color: t.text2),
              onPressed: () => setState(() {
                _selectedDate = compactWeek
                    ? shiftDate(_selectedDate, 7)
                    : shiftMonth(_selectedDate, 1);
              }),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() => _selectedDate = state.today),
              child: Text(s.today, style: TextStyle(color: t.accent, fontSize: 13)),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => notifier.updateUiPrefs(
                (p) => p.copyWith(compactWeek: !p.compactWeek),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: t.bgCardSolid,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.hairline),
                ),
                child: Text(
                  compactWeek ? s.monthView : s.weekView,
                  style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),

        // Weekday row
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: weekHeaders
                .map((h) => Expanded(
                      child: Center(
                        child: Text(
                          h,
                          style: TextStyle(color: t.text3, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ))
                .toList(),
          ),
        ),

        // Calendar grid（更紧凑：格高约为格宽的 1/1.35，间距收窄到 2，周视图下方能露出更多任务）
        Container(
          padding: const EdgeInsets.all(4),
          decoration: anchorCardDecoration(context, radius: 16),
          child: GridView.builder(
            shrinkWrap: true,
            // 嵌套在 ListView 里：必须清空 padding，否则会继承外层 Scaffold 的
            // MediaQuery.padding.top（AnchorShell 开了 extendBodyBehindAppBar，值等于顶栏高度），
            // 卡片顶部出现一整块空白（v1.9.3 修复）
            padding: EdgeInsets.zero,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1.35,
            ),
            itemCount: dates.length,
            itemBuilder: (_, i) {
              final d = dates[i];
              final isSelected = d == _selectedDate;
              final isToday = d == state.today;
              final inMonth = compactWeek || d.startsWith(anchorMonth);
              final lunar = getLunarDate(d);
              final stat = counts[d];
              final dayNum = d.substring(8);

              // 日历格子状态点（v1.9.7）：有未完成 → 红点；全部完成 → 绿点；无任务 → 不画点。
              // 当天：日期数字用绿色圆底 + 反白字（与 PWA 一致）；选中格用细描边 + 淡底表达。
              final bool allDone = stat != null && stat.done == stat.total;
              final Color? dotColor = stat == null
                  ? null
                  : (allDone ? t.statusGreen : t.statusRed);
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _selectedDate = d),
                child: Container(
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: isSelected ? t.sel : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: isSelected
                        ? Border.all(color: t.accent, width: 1)
                        : (isToday ? Border.all(color: t.statusGreen, width: 1) : null),
                  ),
                  // 格子压矮后用 FittedBox 兜底：极端小屏/大字号下自动等比缩小，不溢出
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isToday ? t.statusGreen : Colors.transparent,
                            ),
                            child: Text(
                              dayNum.startsWith('0') ? dayNum.substring(1) : dayNum,
                              style: TextStyle(
                                color: isToday
                                    ? t.statusGreenInk
                                    : (isSelected
                                        ? t.accent
                                        : (inMonth ? t.text1 : t.text4)),
                                fontSize: 13,
                                height: 1.15,
                                fontWeight: (isSelected || isToday) ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (state.uiPrefs.lang == 'zh' && lunar != null)
                            Text(
                              lunar.shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isToday
                                    ? t.statusGreen
                                    : (isSelected
                                        ? t.accent
                                        : (inMonth ? t.text3 : t.text4)),
                                fontSize: 9,
                                height: 1.15,
                              ),
                            ),
                          if (dotColor != null) ...[
                            const SizedBox(height: 2),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 16),

        // Selected day header（「排入新任务」按钮已改为右下角 FAB，v1.9.4）
        Row(
          children: [
            Text(
              '$_selectedDate · ${weekdayLabel(_selectedDate, lang: state.uiPrefs.lang)}',
              style: TextStyle(color: t.text1, fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),

        if (dayTasks.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.bgSubtle,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(s.noDayTasks, style: TextStyle(color: t.text3, fontSize: 13)),
          )
        else
          ...dayTasks.map((task) {
            final proj = projectById[task.projectId];
            final pColor = prioColor(task.prio, t);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showAnchorPage<void>(
                  context: context,
                  builder: (_) => TaskEditorSheet(initialTask: task),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: anchorCardDecoration(context, radius: 14),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => notifier.toggleTaskDone(task.id),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: task.done ? t.accent : Colors.transparent,
                            border: Border.all(color: task.done ? t.accent : pColor, width: 2),
                          ),
                          child: task.done
                              ? Icon(LucideIcons.check, size: 12, color: t.accentInk)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              task.title,
                              style: TextStyle(
                                color: task.done ? t.text3 : t.text1,
                                fontSize: 14.5,
                                decoration: task.done ? TextDecoration.lineThrough : null,
                              ),
                            ),
                            if (task.startTime != null || proj != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  [
                                    if (task.startTime != null)
                                      '${task.startTime}${task.endTime != null ? '–${task.endTime}' : ''}',
                                    if (proj != null) proj.name,
                                  ].join(' · '),
                                  style: TextStyle(color: t.text3, fontSize: 11.5),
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
          }),

        // Unscheduled collapsible pool
        if (unscheduled.isNotEmpty) ...[
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _showUnscheduled = !_showUnscheduled),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(
                    _showUnscheduled ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: 16,
                    color: t.text3,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${s.unscheduled} (${unscheduled.length})',
                    style: TextStyle(color: t.text2, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          if (_showUnscheduled)
            ...unscheduled.map((task) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: t.bgSubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            task.title,
                            style: TextStyle(color: t.text1, fontSize: 13.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => notifier.updateTaskDue(task.id, _selectedDate),
                          child: Text(s.scheduleToDay, style: TextStyle(color: t.accent, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                )),
          ],
        ],
        ),

        // 统一 44 直径正圆 FAB（与待办 / 知识库 / 随手记位置尺寸一致）：
        // 带入当前选中日期新建任务，替代原来日期标题右侧的「排入新任务」按钮（v1.9.4）
        Positioned(
          right: 18,
          bottom: 94,
          child: ScaleOnPress(
            pressedScale: 0.90,
            child: SizedBox(
              width: 44,
              height: 44,
              child: FloatingActionButton(
                heroTag: 'fab_schedule',
                tooltip: s.addToDay,
                shape: const CircleBorder(),
                elevation: 3,
                onPressed: () => showAnchorPage<void>(
                  context: context,
                  builder: (_) => TaskEditorSheet(initialDue: _selectedDate),
                ),
                child: const Icon(LucideIcons.plus, size: 21),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
