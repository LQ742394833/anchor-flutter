import 'dart:async';
import 'dart:math' as math;

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/lunar.dart';
import 'package:anchor_mobile/domain/schedule.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/swipeable_task_row.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter/scheduler.dart';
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
  bool _hideCompleted = false;
  bool _fabReceded = false;
  Timer? _fabRestoreTimer;

  // 日历任务计数记忆缓存：避免后台页签因无关 uiPrefs 重建时重复遍历全量任务
  List<Task>? _cacheTasks;
  String? _cacheDatesSig;
  Map<String, ({int total, int done})>? _cacheCounts;

  @override
  void initState() {
    super.initState();
    _selectedDate = todayStr();
  }

  @override
  void dispose() {
    _fabRestoreTimer?.cancel();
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
    final compactWeek = state.uiPrefs.compactWeek;

    final dates = compactWeek
        ? buildWeekDates(_selectedDate)
        : buildMonthGridDates(_selectedDate);
    final datesSig = dates.isEmpty
        ? '$compactWeek:empty'
        : '$compactWeek:${dates.first}:${dates.last}:${dates.length}';
    final Map<String, ({int total, int done})> counts;
    if (_cacheCounts != null &&
        identical(_cacheTasks, state.workspace.tasks) &&
        _cacheDatesSig == datesSig) {
      counts = _cacheCounts!;
    } else {
      counts = countTasksByDates(state.workspace.tasks, dates);
      _cacheTasks = state.workspace.tasks;
      _cacheDatesSig = datesSig;
      _cacheCounts = counts;
    }
    final dayTasks = tasksForDate(state.workspace.tasks, _selectedDate);
    final unscheduled = unscheduledTasks(state.workspace.tasks);
    final projectById = {
      for (final p in state.workspace.projects.where((p) => p.isActive)) p.id: p,
    };

    final completedDayCount = dayTasks.where((e) => e.done).length;
    final visibleDayTasks = _hideCompleted
        ? dayTasks.where((e) => !e.done).toList()
        : dayTasks;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final anchorMonth = _selectedDate.substring(0, 7);
    final weekHeaders = state.uiPrefs.lang == 'en'
        ? const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
        : const ['日', '一', '二', '三', '四', '五', '六'];

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.paddingOf(context).bottom + 148,
            ),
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
            // 对齐 PWA：选中的不是今天才显示「今天」胶囊（灰底 + 强调色字）
            if (_selectedDate != state.today)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _selectedDate = state.today),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: t.accentSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    s.today,
                    style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            const SizedBox(width: 6),
            // 折叠按钮对齐 PWA：bgSubtle 底、文案「展开月历 / 收起周历」+ Chevron 图标
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => notifier.updateUiPrefs(
                (p) => p.copyWith(compactWeek: !p.compactWeek),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: t.bgSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      compactWeek ? s.t('展开月历', 'Expand month') : s.t('收起周历', 'Collapse week'),
                      style: TextStyle(color: t.text2, fontSize: 12),
                    ),
                    Icon(
                      compactWeek ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                      size: 14,
                      color: t.text2,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        // Weekday row
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(
            children: weekHeaders
                .map((h) => Expanded(
                      child: Center(
                        child: Text(
                          h,
                          style: TextStyle(color: t.text3, fontSize: 10.5, height: 1.3, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ))
                .toList(),
          ),
        ),

        // Calendar grid：2D 临界阻尼弹簧圆润方囊（14dp）液态玻璃滑块 + 7 列等宽网格
        Container(
          padding: const EdgeInsets.all(4),
          decoration: anchorCardDecoration(context, radius: 16),
          child: _CalendarSpringGrid(
            dates: dates,
            selectedDate: _selectedDate,
            today: state.today,
            anchorMonth: anchorMonth,
            compactWeek: compactWeek,
            lang: state.uiPrefs.lang,
            counts: counts,
            onSelectDate: (d) {
              if (_selectedDate == d) return;
              HapticTap.tap();
              setState(() => _selectedDate = d);
            },
          ),
        ),

        const SizedBox(height: 16),

        // Selected day header：日期 + 星期 + 「共 N 项」计数角标 + 「隐藏/显示已完成」胶囊
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        '$_selectedDate · ${weekdayLabel(_selectedDate, lang: state.uiPrefs.lang)}',
                        style: TextStyle(color: t.text1, fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                      Container(
                        key: const ValueKey<String>('schedule_day_count_badge'),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: t.bgSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          s.t('共 ${dayTasks.length} 项', '${dayTasks.length} total'),
                          style: TextStyle(
                            color: t.text2,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (state.uiPrefs.lang == 'zh' && getLunarDate(_selectedDate) != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        getLunarDate(_selectedDate)!.fullLabel,
                        style: TextStyle(color: t.text3, fontSize: 11.5),
                      ),
                    ),
                ],
              ),
            ),
            if (completedDayCount > 0) ...[
              const SizedBox(width: 8),
              InkWell(
                key: const ValueKey<String>('schedule_toggle_completed'),
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  HapticTap.tap();
                  setState(() => _hideCompleted = !_hideCompleted);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: _hideCompleted ? t.accentSoft : t.bgSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _hideCompleted
                        ? s.t('显示已完成', 'Show done')
                        : s.t('隐藏已完成', 'Hide done'),
                    style: TextStyle(
                      color: _hideCompleted ? t.accent : t.text2,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),

        if (dayTasks.isEmpty)
          // 空态对齐 PWA：虚线描边 + bgCard 底，文案「这一天暂无排期任务」
          Container(
            padding: const EdgeInsets.symmetric(vertical: 40),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.bgCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.hairline),
            ),
            child: Text(
              s.t('这一天暂无排期任务', 'No tasks scheduled for this day'),
              style: TextStyle(color: t.text3, fontSize: 13),
            ),
          )
        else if (visibleDayTasks.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.bgCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.hairline),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.t(
                    '当日 $completedDayCount 项任务均已完成并已隐藏',
                    'All $completedDayCount tasks completed and hidden',
                  ),
                  style: TextStyle(color: t.text3, fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () {
                    HapticTap.tap();
                    setState(() => _hideCompleted = false);
                  },
                  child: Text(
                    s.t('显示已完成', 'Show done'),
                    style: TextStyle(color: t.accent, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          )
        else
          ...visibleDayTasks.map((task) {
            final proj = projectById[task.projectId];
            // 对齐 PWA：任务卡以**项目色**为主色（左 3px 色条 + 8% 底色），无项目时回落强调色
            final projColor = proj != null ? projectColorToFlutter(proj.color) : t.accent;
            final timeStr = (task.startTime ?? '').isNotEmpty
                ? '${task.startTime}${(task.endTime ?? '').isNotEmpty ? '–${task.endTime}' : ''}'
                : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SwipeableTaskRow(
                key: ValueKey<String>('swipe_schedule_${task.id}'),
                done: task.done,
                completeLabel: s.t('完成', 'Done'),
                reopenLabel: s.t('重开', 'Reopen'),
                rescheduleLabel: s.t('改期', 'Reschedule'),
                borderRadius: 12,
                onToggleDone: () => notifier.toggleTaskDone(task.id),
                onReschedule: () => _showQuickReschedule(task, state.today, s),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onLongPress: () => _showQuickReschedule(task, state.today, s),
                  onTap: () => showAnchorPage<void>(
                    context: context,
                    builder: (_) => TaskEditorSheet(initialTask: task),
                  ),
                  child: Container(
                    // 对齐 PWA 日程卡：padding 10/12/10/14（左侧多 2 给色条），圆角 12，扁平 0.5px 描边
                    decoration: BoxDecoration(
                      color: Color.lerp(t.surface, projColor, 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.line, width: 0.5),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        // 左侧 3px 项目色竖条
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: Container(width: 3, color: projColor),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: () => notifier.toggleTaskDone(task.id),
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 1, right: 10),
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: task.done ? t.statusGreen : Colors.transparent,
                                      border: Border.all(
                                        color: task.done ? t.statusGreen : t.text3,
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
                                    Text(
                                      task.title,
                                      style: TextStyle(
                                        color: t.text1,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        decoration: task.done ? TextDecoration.lineThrough : null,
                                        decorationColor: t.text1,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        if (timeStr.isNotEmpty)
                                          _ScheduleTag(
                                            icon: LucideIcons.clock,
                                            text: timeStr,
                                            fg: t.accent,
                                            bg: t.accentSoft,
                                          )
                                        else
                                          _ScheduleTag(
                                            text: s.t('全天', 'All day'),
                                            fg: t.text3,
                                            bg: t.bgSubtle,
                                          ),
                                        if (proj != null)
                                          _ScheduleTag(
                                            text: proj.name,
                                            fg: projColor,
                                            bg: projColor.withValues(alpha: 0.14),
                                          ),
                                      ],
                                    ),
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
        ),

        // 统一 44 直径正圆 FAB（滚动时平滑半透明缩小避让，停滚 320ms 恢复）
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
          ),
        ),
      ],
    );
  }
}

/// 日程任务卡的小标签（时间 / 全天 / 项目名），对齐 PWA 日程卡 `.meta` 胶囊样式。
class _ScheduleTag extends StatelessWidget {
  const _ScheduleTag({required this.text, required this.fg, required this.bg, this.icon});

  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// 日程周历/月历 2D 临界阻尼弹簧圆润方囊（14dp）液态玻璃滑块网格（v1.12.1）。
///
/// 性能与交互要点：
/// - 底层渲染 1 个独立 14dp 圆润方囊液态玻璃滑块，由单一 `Ticker` 同步推进 X/Y 临界阻尼弹簧
///   （`omega = 13.5`，零超调），通过 `ValueListenableBuilder` + `RepaintBoundary` 局部重绘；
/// - 滑行中按速度叠加方向性果冻拉伸 `sx = 1 + min(0.055, |vx| / 4200)`、`sy = 1 + min(0.055, |vy| / 4200)`；
/// - 切月/切周、首次布局或网格宽度变化时直接瞬移到位（防跨月乱飞）；选中日期不在当前展示格内时隐藏滑块；
/// - 视觉 100% 对齐 `LiquidSegmentedBar` 深浅玻璃质感，兼容 5 档强调色、11 套皮肤与 `pure-print` 退化。
class _CalendarSpringGrid extends StatefulWidget {
  const _CalendarSpringGrid({
    required this.dates,
    required this.selectedDate,
    required this.today,
    required this.anchorMonth,
    required this.compactWeek,
    required this.lang,
    required this.counts,
    required this.onSelectDate,
  });

  final List<String> dates;
  final String selectedDate;
  final String today;
  final String anchorMonth;
  final bool compactWeek;
  final String lang;
  final Map<String, ({int total, int done})> counts;
  final ValueChanged<String> onSelectDate;

  @override
  State<_CalendarSpringGrid> createState() => _CalendarSpringGridState();
}

class _CalendarSpringGridState extends State<_CalendarSpringGrid>
    with SingleTickerProviderStateMixin {
  static const int _columns = 7;
  static const double _springOmega = 11.5;

  late final Ticker _ticker;
  late final ValueNotifier<({double x, double y, double vx, double vy, bool visible})>
      _lensMotion;

  CriticallyDampedSpring? _springX;
  CriticallyDampedSpring? _springY;
  Duration _springStartElapsed = Duration.zero;
  bool _hasStartedElapsed = false;
  double _lastGridWidth = 0.0;
  String _lastGridSignature = '';
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _lensMotion = ValueNotifier<({double x, double y, double vx, double vy, bool visible})>(
      (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0, visible: false),
    );
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lensMotion.dispose();
    super.dispose();
  }

  double get _spacing => 3.0;
  double get _cellHeight => 48.0;

  String get _gridSignature => widget.dates.isEmpty
      ? '${widget.compactWeek}:empty'
      : '${widget.compactWeek}:${widget.dates.first}:${widget.dates.last}:${widget.dates.length}';

  int _selectedIndex() => widget.dates.indexOf(widget.selectedDate);

  ({double x, double y, double w, double h}) _cellRectForIndex(int index, double gridWidth) {
    final cellW = math.max(0.0, (gridWidth - _spacing * (_columns - 1)) / _columns);
    final cellH = _cellHeight;
    final side = math.min(cellW, cellH);
    final col = index % _columns;
    final row = index ~/ _columns;
    return (
      x: col * (cellW + _spacing) + (cellW - side) / 2,
      y: row * (cellH + _spacing) + (cellH - side) / 2,
      w: side,
      h: side,
    );
  }

  void _stopSpring() {
    _ticker.stop();
    _springX = null;
    _springY = null;
  }

  void _snapToSelected(double gridWidth) {
    _stopSpring();
    final idx = _selectedIndex();
    if (idx < 0 || gridWidth <= 0) {
      _lensMotion.value = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0, visible: false);
      return;
    }
    final rect = _cellRectForIndex(idx, gridWidth);
    _lensMotion.value = (x: rect.x, y: rect.y, vx: 0.0, vy: 0.0, visible: true);
  }

  void _animateToSelected(double gridWidth) {
    final idx = _selectedIndex();
    if (idx < 0 || gridWidth <= 0) {
      _stopSpring();
      _lensMotion.value = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0, visible: false);
      return;
    }
    final target = _cellRectForIndex(idx, gridWidth);
    final cur = _lensMotion.value;
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations ||
        !cur.visible ||
        ((target.x - cur.x).abs() < 0.05 && (target.y - cur.y).abs() < 0.05)) {
      _stopSpring();
      _lensMotion.value = (x: target.x, y: target.y, vx: 0.0, vy: 0.0, visible: true);
      return;
    }

    _springX = CriticallyDampedSpring(
      start: cur.x,
      target: target.x,
      initialVelocity: cur.vx,
      omega: _springOmega,
    );
    _springY = CriticallyDampedSpring(
      start: cur.y,
      target: target.y,
      initialVelocity: cur.vy,
      omega: _springOmega,
    );
    if (!_ticker.isActive) {
      // 新启动的 Ticker 从 Duration.zero 起算，第 1 帧即刻推进无首帧起跑延迟
      _springStartElapsed = Duration.zero;
      _hasStartedElapsed = true;
      _ticker.start();
    } else {
      // 滑行中途被打断：在下一帧以当前 elapsed 重置起点，速度无缝衔接
      _hasStartedElapsed = false;
    }
  }

  void _onTick(Duration elapsed) {
    final sx = _springX;
    final sy = _springY;
    if (sx == null || sy == null) {
      _ticker.stop();
      return;
    }
    if (!_hasStartedElapsed) {
      _springStartElapsed = elapsed;
      _hasStartedElapsed = true;
    }
    final dtSec = (elapsed - _springStartElapsed).inMicroseconds / 1e6;
    if (sx.isSettled(dtSec) && sy.isSettled(dtSec)) {
      _lensMotion.value = (
        x: sx.target,
        y: sy.target,
        vx: 0.0,
        vy: 0.0,
        visible: true,
      );
      _stopSpring();
      return;
    }
    _lensMotion.value = (
      x: sx.positionAt(dtSec),
      y: sy.positionAt(dtSec),
      vx: sx.velocityAt(dtSec),
      vy: sy.velocityAt(dtSec),
      visible: true,
    );
  }

  @override
  void didUpdateWidget(_CalendarSpringGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_initialized || _lastGridWidth <= 0) return;

    final nextSig = _gridSignature;
    if (nextSig != _lastGridSignature) {
      // 切月 / 切周 / 展开收起：直接瞬移到位，绝不跨月乱飞
      _lastGridSignature = nextSig;
      _snapToSelected(_lastGridWidth);
    } else if (oldWidget.selectedDate != widget.selectedDate) {
      // 同月（或同周）内切换日期 / 点击「今天」回到同月今天：2D 临界阻尼弹簧丝滑滑行
      _animateToSelected(_lastGridWidth);
    }
  }

  void _syncLayout(double gridWidth) {
    if (gridWidth <= 0) return;
    final sig = _gridSignature;
    if (!_initialized) {
      _initialized = true;
      _lastGridWidth = gridWidth;
      _lastGridSignature = sig;
      _snapToSelected(gridWidth);
      return;
    }
    if ((gridWidth - _lastGridWidth).abs() > 0.5 || sig != _lastGridSignature) {
      _lastGridWidth = gridWidth;
      _lastGridSignature = sig;
      _snapToSelected(gridWidth);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFlat = context.cardTokens.flat;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final gridWidth = constraints.maxWidth;
        _syncLayout(gridWidth);
        final cellWidth = math.max(0.0, (gridWidth - _spacing * (_columns - 1)) / _columns);
        final lensSide = math.min(cellWidth, _cellHeight);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 1. 底层独立 14dp 圆润方囊液态玻璃滑块（2D 弹簧 + 方向果冻拉伸，零父级重建）
            ValueListenableBuilder<({double x, double y, double vx, double vy, bool visible})>(
              valueListenable: _lensMotion,
              builder: (context, motion, child) {
                if (!motion.visible || lensSide <= 0) {
                  return const SizedBox.shrink();
                }
                final sx = disableAnimations
                    ? 1.0
                    : 1.0 + math.min(0.06, motion.vx.abs() / 3800.0);
                final sy = disableAnimations
                    ? 1.0
                    : 1.0 + math.min(0.06, motion.vy.abs() / 3800.0);
                return Positioned(
                  left: motion.x,
                  top: motion.y,
                  width: lensSide,
                  height: lensSide,
                  child: IgnorePointer(
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                      child: child,
                    ),
                  ),
                );
              },
              child: RepaintBoundary(
                child: _CalendarGlassLens(
                  key: const ValueKey<String>('schedule_calendar_spring_lens'),
                  flat: isFlat,
                  isDark: isDark,
                ),
              ),
            ),

            // 2. 7 列等宽日期网格（保留 GridView.builder，清空顶部继承 padding）
            GridView.builder(
              shrinkWrap: true,
              // 嵌套在 ListView 里：必须清空 padding，否则会继承外层 Scaffold 的
              // MediaQuery.padding.top（AnchorShell 开了 extendBodyBehindAppBar，值等于顶栏高度），
              // 卡片顶部出现一整块空白（v1.9.3 修复）
              padding: EdgeInsets.zero,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _columns,
                mainAxisSpacing: _spacing,
                crossAxisSpacing: _spacing,
                mainAxisExtent: _cellHeight,
              ),
              itemCount: widget.dates.length,
              itemBuilder: (_, i) {
                final d = widget.dates[i];
                final isSelected = d == widget.selectedDate;
                final isToday = d == widget.today;
                final inMonth = widget.compactWeek || d.startsWith(widget.anchorMonth);
                final lunar = getLunarDate(d);
                final stat = widget.counts[d];
                final dayNum = d.substring(8);

                // 日历格子状态点（v1.9.7）：有未完成 → 红点；全部完成 → 绿点；无任务 → 透明占位。
                final bool allDone = stat != null && stat.done == stat.total;
                final Color? dotColor = stat == null
                    ? null
                    : (allDone ? t.statusGreen : t.statusRed);

                // 「今天」未选中时保留柔和强调色圆润方囊底框；选中时交给底层 2D 弹簧液态玻璃滑块
                final BoxDecoration? todayUnselectedDecoration = (isToday && !isSelected)
                    ? BoxDecoration(
                        color: isFlat
                            ? t.accentSoft
                            : t.accent.withValues(alpha: isDark ? 0.16 : 0.11),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: t.accent.withValues(alpha: isFlat ? 0.72 : 0.36),
                          width: 1.0,
                        ),
                      )
                    : null;

                final Color dayTextColor = (isSelected || isToday)
                    ? t.accent
                    : (inMonth ? t.text1 : t.text4);
                final Color lunarTextColor = (isSelected || isToday)
                    ? (isSelected ? t.accent : t.accent.withValues(alpha: 0.85))
                    : t.text3;

                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => widget.onSelectDate(d),
                  child: Container(
                    margin: const EdgeInsets.all(1),
                    decoration: todayUnselectedDecoration,
                    // 格子压矮后用 FittedBox 兜底：极端小屏/大字号下自动等比缩小，不溢出
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 28,
                              height: 22,
                              child: Center(
                                child: Text(
                                  dayNum.startsWith('0') ? dayNum.substring(1) : dayNum,
                                  style: TextStyle(
                                    color: dayTextColor,
                                    fontSize: 15.5,
                                    height: 1.0,
                                    fontWeight: (isSelected || isToday)
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            if (widget.lang == 'zh' && lunar != null)
                              Opacity(
                                opacity: isSelected ? 0.92 : (inMonth ? 0.8 : 0.45),
                                child: Text(
                                  lunar.shortLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: lunarTextColor,
                                    fontSize: 9,
                                    height: widget.compactWeek ? 1.15 : 1.05,
                                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                ),
                              ),
                            // 状态点始终占位（对齐 PWA：无任务时透明圆点，避免行高跳动）
                            Container(
                              width: 5,
                              height: 5,
                              margin: EdgeInsets.only(top: widget.compactWeek ? 2 : 1),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor ?? Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// 日历 14dp 圆润方囊液态玻璃滑块（100% 对齐 `LiquidSegmentedBar` 深浅玻璃质感）。
class _CalendarGlassLens extends StatelessWidget {
  const _CalendarGlassLens({
    super.key,
    required this.flat,
    required this.isDark,
  });

  final bool flat;
  final bool isDark;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    // 对齐 LiquidSegmentedBar：深色模式使用深邃暗调玻璃基底（绝不放大 t.lens alpha），
    // 浅色模式使用洁净浅纸白玻璃基底，pure-print 退化为扁平实线框。
    final Color lensBase = isDark
        ? Color.lerp(t.glass, const Color(0xFF080D13), 0.42)!.withValues(alpha: 0.95)
        : t.surface;
    final Color lensPeak = isDark
        ? Color.lerp(t.surface, t.text1, 0.09)!.withValues(alpha: 0.94)
        : Color.lerp(t.surface, Colors.white, 0.65)!;
    final Color lensBorder = flat
        ? t.accent
        : (isDark
            ? Color.lerp(t.accent, t.hairline, 0.46)!.withValues(alpha: 0.84)
            : Color.lerp(t.accent, t.hairline, 0.56)!);

    return Container(
      margin: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        borderRadius: _radius,
        color: flat ? t.surface : null,
        gradient: flat
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [lensPeak, lensBase],
              ),
        border: Border.all(
          color: lensBorder,
          width: flat ? 1.15 : 1.0,
        ),
        boxShadow: flat
            ? null
            : [
                BoxShadow(
                  color: t.accent.withValues(alpha: isDark ? 0.20 : 0.14),
                  blurRadius: 10,
                  offset: const Offset(0, 1.5),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 2.5),
                ),
              ],
      ),
      child: flat
          ? null
          : ClipRRect(
              borderRadius: _radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 底部强调色柔和径向微光（深色 22% / 浅色 13%）
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, 0.84),
                        radius: 1.05,
                        colors: [
                          t.accent.withValues(alpha: isDark ? 0.22 : 0.13),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // 顶部白色折射高光丝线
                  Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      height: 1.0,
                      margin: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: isDark ? 0.24 : 0.94),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
