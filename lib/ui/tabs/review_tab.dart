import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class ReviewTab extends ConsumerStatefulWidget {
  const ReviewTab({super.key});

  @override
  ConsumerState<ReviewTab> createState() => _ReviewTabState();
}

class _ReviewTabState extends ConsumerState<ReviewTab> {
  String _granularity = 'week';
  int _offset = 0;
  bool _expandHeatmap = false;
  String? _customStart;
  String? _customEnd;

  String _generateMarkdown(
    ReviewSnapshot snap,
    List<Task> riskTasks,
    AnchorStrings s,
  ) {
    final p = snap.personal;
    final buf = StringBuffer()
      ..writeln('# ${snap.period.label} ${s.tabReview}')
      ..writeln()
      ..writeln('- ${s.revCompleted}: ${p.doneCount}')
      ..writeln('- ${s.revCreated}: ${p.createdCount}')
      ..writeln('- ${s.revDocs}: ${p.docsCount}')
      ..writeln('- ${s.revNotes}: ${p.notesCount}')
      ..writeln('- ${s.revCompletionRate}: ${p.completionRate}%')
      ..writeln();
    if (p.doneTasks.isNotEmpty) {
      buf.writeln('## ${s.revCompleted}');
      for (final task in p.doneTasks) {
        buf.writeln('- [x] ${task.title}');
      }
      buf.writeln();
    }
    if (riskTasks.isNotEmpty) {
      buf.writeln('## ${s.revRiskTitle}');
      for (final task in riskTasks) {
        buf.writeln('- [ ] ${task.title}${task.due.isNotEmpty ? ' (${task.due})' : ''}');
      }
    }
    return buf.toString();
  }

  List<({String date, int count})> _buildHeatmapSeries(
    ReviewPeriod period,
    List<Task> doneTasks,
    String today,
  ) {
    final counts = <String, int>{};
    for (final task in doneTasks) {
      if (task.doneAt != null) {
        final d = formatDate(DateTime.fromMillisecondsSinceEpoch(task.doneAt!));
        counts[d] = (counts[d] ?? 0) + 1;
      }
    }
    // Always show up to 28 days (4 weeks) for expandable heatmap, aligned to week end
    final totalDays = period.daySpan <= 7 ? 28 : period.daySpan.clamp(7, 42);
    final end = period.endDate;
    final start = shiftDate(end, -(totalDays - 1));
    final series = List.generate(totalDays, (i) {
      final d = shiftDate(start, i);
      return (date: d, count: counts[d] ?? 0);
    });
    // 总格数上限 42（6 行 × 14 列），超出时只保留最近的 42 天
    return series.length > 42 ? series.sublist(series.length - 42) : series;
  }

  /// 热力等级（对齐原型 4 档）：0 无 → bgSubtle；1 → accentSoft + accent 线描边；
  /// 2 → accent 42%；3 → accent。最大值为满档，其余按 0.66 / 0.33 两档分界。
  static int _heatLevel(int count, int maxCount) {
    if (count <= 0) return 0;
    if (count >= maxCount) return 3;
    final ratio = count / maxCount;
    if (ratio >= 0.66) return 3;
    if (ratio >= 0.33) return 2;
    return 1;
  }

  String _shortMd(int? epochMs) {
    if (epochMs == null || epochMs <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final period = resolveReviewPeriod(
      granularity: _granularity,
      today: state.today,
      offset: _offset,
      customStart: _customStart,
      customEnd: _customEnd,
      lang: state.uiPrefs.lang,
    );
    final snap = computeReview(
      state.workspace,
      period,
      state.today,
      docEntries: state.docsTree,
    );
    final p = snap.personal;

    final riskTasks = state.workspace.tasks
        .where((task) =>
            task.isActive &&
            !task.done &&
            (task.status == 'confirm' ||
                (task.due.isNotEmpty && task.due.compareTo(state.today) < 0)))
        .toList();

    final projectColorById = {
      for (final proj in state.workspace.projects.where((pr) => pr.isActive))
        proj.id: proj.color,
    };

    final daily = _buildHeatmapSeries(period, p.doneTasks, state.today);
    // 默认折叠只显示最近 7 天（一行 7 格），展开后显示全部（28 天 = 4 行 × 7 列）
    final visibleHeatmap = _expandHeatmap || daily.length <= 7
        ? daily
        : daily.sublist(daily.length - 7);
    final maxCount = daily.fold<int>(1, (m, d) => d.count > m ? d.count : m);

    final grans = [
      ('day', s.revDay),
      ('week', s.revWeek),
      ('month', s.revMonth),
      ('year', s.revYear),
      ('custom', s.t('自定义', 'Custom')),
    ];

    final maxMetric = [p.doneCount, p.createdCount, p.docsCount, p.notesCount, 1]
        .reduce((a, b) => a > b ? a : b);

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            // Unified 5-segment frosted glass pill bar (matches PWA)
            LiquidSegmentedBar<String>(
              value: _granularity,
              options: grans.map((g) => (key: g.$1, label: g.$2)).toList(),
              onChanged: (g) async {
                if (g == 'custom') {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                    initialDateRange: DateTimeRange(
                      start: parseLocalDate(period.startDate) ??
                          DateTime.now().subtract(const Duration(days: 6)),
                      end: parseLocalDate(period.endDate) ?? DateTime.now(),
                    ),
                  );
                  if (range != null && mounted) {
                    setState(() {
                      _granularity = 'custom';
                      _customStart = formatDate(range.start);
                      _customEnd = formatDate(range.end);
                      _expandHeatmap = false;
                    });
                  }
                } else {
                  setState(() {
                    _granularity = g;
                    _offset = 0;
                    _expandHeatmap = false;
                  });
                }
              },
            ),
            const SizedBox(height: 12),

            // Period navigator: < | 2026-W52 + range | >
            Row(
              children: [
                _SquareNavBtn(
                  icon: LucideIcons.chevronLeft,
                  onTap: () => setState(() {
                    _offset--;
                    _expandHeatmap = false;
                  }),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        period.label,
                        style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${period.startDate} ~ ${period.endDate}',
                        style: TextStyle(color: t.text3, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                _SquareNavBtn(
                  icon: LucideIcons.chevronRight,
                  onTap: () => setState(() {
                    _offset++;
                    _expandHeatmap = false;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // "个人复盘 · 最多的一天" header + inline Archive pill button
            Row(
              children: [
                Text(
                  s.t('个人复盘', 'Personal Review'),
                  style: TextStyle(color: t.text1, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.bestDay != null
                        ? s.t('最多的一天：${p.bestDay!.date} (${p.bestDay!.count} 件)', 'Best: ${p.bestDay!.date} (${p.bestDay!.count})')
                        : '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.text3, fontSize: 11.5),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final target = resolveReviewDocTarget(period, lang: state.uiPrefs.lang);
                    final relPath = '${target.folderRelPath}/${target.baseTitle}.md';
                    final exists = state.docsTree.any((e) => e.relPath == relPath);
                    if (exists) {
                      final ok = await showAnchorConfirm(
                        context: context,
                        title: s.t('覆盖归档文档', 'Overwrite Archive'),
                        message: s.t('知识库已存在「$relPath」，确认覆盖？', '"$relPath" already exists. Overwrite?'),
                        confirmLabel: s.confirm,
                        cancelLabel: s.cancel,
                      );
                      if (!ok) return;
                    }
                    final md = _generateMarkdown(snap, riskTasks, s);
                    await notifier.saveDocContent(relPath, md);
                    notifier.showToast(s.t('已归档至 $relPath', 'Archived to $relPath'));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: t.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.accent.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.archive, size: 13, color: t.accent),
                        const SizedBox(width: 4),
                        Text(
                          s.t('归档', 'Archive'),
                          style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Unified 5-column KPI + Vertical Depth Meter Card (matches PWA!)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: anchorCardDecoration(context, radius: 16),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    _GaugeCol(
                      value: p.doneCount,
                      label: s.revCompleted,
                      color: t.statusGreen,
                      ratio: p.doneCount / maxMetric,
                    ),
                    _VertDivider(color: t.hairlineSoft),
                    _GaugeCol(
                      value: p.createdCount,
                      label: s.revCreated,
                      color: t.statusSky,
                      ratio: p.createdCount / maxMetric,
                    ),
                    _VertDivider(color: t.hairlineSoft),
                    _GaugeCol(
                      value: p.docsCount,
                      label: s.revDocs,
                      color: t.accent,
                      ratio: p.docsCount / maxMetric,
                    ),
                    _VertDivider(color: t.hairlineSoft),
                    _GaugeCol(
                      value: p.notesCount,
                      label: s.revNotes,
                      color: t.statusOrange,
                      ratio: p.notesCount / maxMetric,
                    ),
                    _VertDivider(color: t.hairlineSoft),
                    // 5th column: Vertical completion depth meter
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 10,
                            height: 44,
                            decoration: BoxDecoration(
                              color: t.bgSubtle,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: (p.completionRate / 100.0).clamp(0.08, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: t.accent,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${p.completionRate}%',
                            style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // 热力图卡（对齐原型 `.heat`）：14 列小方块、无日期数字、4 档填充 + 少量图例 + 今天描边
            Container(
              padding: const EdgeInsets.all(14),
              decoration: anchorCardDecoration(context, radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(s.revHeatmap, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(s.t('少', 'Less'), style: TextStyle(color: t.text3, fontSize: 11)),
                      const SizedBox(width: 5),
                      // 4 档图例：0 无 / 1 浅 / 2 中 / 3 满
                      for (var lvl = 0; lvl <= 3; lvl++)
                        Container(
                          width: 9,
                          height: 9,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          decoration: BoxDecoration(
                            color: switch (lvl) {
                              0 => t.bgSubtle,
                              1 => t.accentSoft,
                              2 => t.accent.withValues(alpha: 0.42),
                              _ => t.accent,
                            },
                            borderRadius: BorderRadius.circular(2.5),
                            border: lvl == 1 ? Border.all(color: t.accent.withValues(alpha: 0.45)) : null,
                          ),
                        ),
                      const SizedBox(width: 5),
                      Text(s.t('多', 'More'), style: TextStyle(color: t.text3, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    // 嵌套在 ListView 里：清空 padding，否则继承 Scaffold 的 MediaQuery.padding.top
                    // （AnchorShell 开了 extendBodyBehindAppBar，值等于顶栏高度），卡片顶部出现大片空白
                    padding: EdgeInsets.zero,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                      childAspectRatio: 1.0,
                    ),
                    itemCount: visibleHeatmap.length,
                    itemBuilder: (_, i) {
                      final cell = visibleHeatmap[i];
                      final isToday = cell.date == state.today;
                      final level = _heatLevel(cell.count, maxCount);
                      final fill = switch (level) {
                        0 => t.bgSubtle,
                        1 => t.accentSoft,
                        2 => t.accent.withValues(alpha: 0.42),
                        _ => t.accent,
                      };
                      // 今天用 accent 描边区分；其余非零格按档位给细描边（1 档为 accent 线）
                      final Border? border;
                      if (isToday) {
                        border = Border.all(color: t.accent, width: 1.6);
                      } else if (level == 1) {
                        border = Border.all(color: t.accent.withValues(alpha: 0.45), width: 0.5);
                      } else if (level > 1) {
                        border = Border.all(color: t.accent.withValues(alpha: 0.25), width: 0.5);
                      } else {
                        border = null;
                      }
                      return Container(
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(4),
                          border: border,
                        ),
                      );
                    },
                  ),
                  if (daily.length > 7) ...[
                    const SizedBox(height: 10),
                    Center(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _expandHeatmap = !_expandHeatmap),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Text(
                            _expandHeatmap
                                ? s.revCollapse
                                : s.t('展开全部 ${daily.length} 天', 'Expand all ${daily.length} days'),
                            style: TextStyle(color: t.accent, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Risks card
            if (riskTasks.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: t.statusRedSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.statusRed.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s.revRiskTitle} (${riskTasks.length})',
                      style: TextStyle(color: t.statusRed, fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    ...riskTasks.take(5).map((task) => Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '• ${task.title}${task.due.isNotEmpty ? ' (${task.due})' : ''}',
                            style: TextStyle(color: t.text1, fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        )),
                  ],
                ),
              ),
            ],

            // Project Energy Distribution with horizontal progress bar (matches PWA!)
            if (p.effortByProject.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: anchorCardDecoration(context, radius: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.revEnergy, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    ...p.effortByProject.map((ps) {
                      final colorKey = projectColorById[ps.projectId] ?? 'slate';
                      final c = ps.projectId.isEmpty ? t.statusGray : projectColorToFlutter(colorKey);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    ps.name.isEmpty ? s.t('未归类', 'Uncategorized') : ps.name,
                                    style: TextStyle(color: t.text2, fontSize: 13),
                                  ),
                                ),
                                Text(
                                  '${ps.count} (${ps.share}%)',
                                  style: TextStyle(color: t.text3, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: (ps.share / 100.0).clamp(0.0, 1.0),
                                minHeight: 4,
                                backgroundColor: t.bgSubtle,
                                valueColor: AlwaysStoppedAnimation<Color>(c),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],

            // Completed Tasks Breakdown Card (matches PWA!)
            if (p.doneTasks.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: anchorCardDecoration(context, radius: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.circleCheck, size: 16, color: t.accent),
                        const SizedBox(width: 7),
                        Text(
                          s.t('已完成待办明细', 'Completed Tasks'),
                          style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: t.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${p.doneTasks.length}',
                            style: TextStyle(color: t.accent, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...p.doneTasks.take(10).map((task) {
                      final pc = prioColor(task.prio, t);
                      return InkWell(
                        onTap: () => showAnchorSheet<void>(
                          context: context,
                          builder: (_) => TaskEditorSheet(initialTask: task),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 6, right: 8),
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(color: pc, shape: BoxShape.circle),
                                ),
                              ),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '${task.title}  ',
                                        style: TextStyle(color: t.text1, fontSize: 13.5, height: 1.45),
                                      ),
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: pc.withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'P${task.prio}',
                                            style: TextStyle(color: pc, fontSize: 10, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _shortMd(task.doneAt),
                                style: TextStyle(color: t.text3, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ],
        ),

        // 统一 44 直径正圆 FAB（与待办 / 知识库 / 随手记一致，带按压缩放反馈）
        Positioned(
          right: 18,
          bottom: 94,
          child: ScaleOnPress(
            pressedScale: 0.90,
            child: SizedBox(
              width: 44,
              height: 44,
              child: FloatingActionButton(
                heroTag: 'fab_review',
                tooltip: s.revCopyMd,
                shape: const CircleBorder(),
                elevation: 3,
                onPressed: () async {
                  final md = _generateMarkdown(snap, riskTasks, s);
                  await Clipboard.setData(ClipboardData(text: md));
                  notifier.showToast(s.t('已复制复盘 Markdown 报告', 'Copied Markdown review report'));
                },
                child: const Icon(LucideIcons.copy, size: 20),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SquareNavBtn extends StatelessWidget {
  const _SquareNavBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: t.bgCardSolid,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.hairlineSoft),
        ),
        child: Icon(icon, size: 17, color: t.text2),
      ),
    );
  }
}

class _GaugeCol extends StatelessWidget {
  const _GaugeCol({
    required this.value,
    required this.label,
    required this.color,
    required this.ratio,
  });

  final int value;
  final String label;
  final Color color;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$value',
              style: TextStyle(color: t.text1, fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: t.text3, fontSize: 11.5)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: t.bgSubtle,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VertDivider extends StatelessWidget {
  const _VertDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.6, margin: const EdgeInsets.symmetric(vertical: 4), color: color);
  }
}
