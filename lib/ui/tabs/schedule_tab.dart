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
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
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

        // Calendar grid：对齐 PWA 的格高（周视图 58 / 月历 44）与间距（4 / 2），
        // 不再用 childAspectRatio（不同屏宽下格高会漂移）。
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
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: compactWeek ? 4 : 2,
              crossAxisSpacing: compactWeek ? 4 : 2,
              mainAxisExtent: compactWeek ? 58 : 44,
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
                          // 日期圆：周视图 24 / 月历 22（对齐 PWA）
                          Container(
                            width: compactWeek ? 24 : 22,
                            height: compactWeek ? 24 : 22,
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
                                height: 1.0,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (state.uiPrefs.lang == 'zh' && lunar != null)
                            Opacity(
                              // 对齐 PWA：非本月格文字透明度 0.45，本月 0.8
                              opacity: inMonth ? 0.8 : 0.45,
                              child: Text(
                                lunar.shortLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: (isToday || isSelected) ? t.accent : t.text3,
                                  fontSize: 9,
                                  height: compactWeek ? 1.15 : 1.05,
                                ),
                              ),
                            ),
                          // 状态点始终占位（对齐 PWA：无任务时透明圆点，避免行高跳动）
                          Container(
                            width: 5,
                            height: 5,
                            margin: EdgeInsets.only(top: compactWeek ? 2 : 1),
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
        ),

        const SizedBox(height: 16),

        // Selected day header：日期 + 星期，下方补农历全称（对齐 PWA）
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_selectedDate · ${weekdayLabel(_selectedDate, lang: state.uiPrefs.lang)}',
                    style: TextStyle(color: t.text1, fontSize: 14.5, fontWeight: FontWeight.w600),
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
        else
          ...dayTasks.map((task) {
            final proj = projectById[task.projectId];
            // 对齐 PWA：任务卡以**项目色**为主色（左 3px 色条 + 8% 底色），无项目时回落强调色
            final projColor = proj != null ? projectColorToFlutter(proj.color) : t.accent;
            final timeStr = (task.startTime ?? '').isNotEmpty
                ? '${task.startTime}${(task.endTime ?? '').isNotEmpty ? '–${task.endTime}' : ''}'
                : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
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
          bottom: MediaQuery.paddingOf(context).bottom + kWaterRippleNavFabBottomOffset,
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
