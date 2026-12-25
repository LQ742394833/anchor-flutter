import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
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
  ) {
    final counts = <String, int>{};
    for (final task in doneTasks) {
      if (task.doneAt != null) {
        final d = formatDate(DateTime.fromMillisecondsSinceEpoch(task.doneAt!));
        counts[d] = (counts[d] ?? 0) + 1;
      }
    }
    final span = period.daySpan.clamp(1, 42);
    final start = span < period.daySpan
        ? shiftDate(period.endDate, -(span - 1))
        : period.startDate;
    return List.generate(span, (i) {
      final d = shiftDate(start, i);
      return (date: d, count: counts[d] ?? 0);
    });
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

    final daily = _buildHeatmapSeries(period, p.doneTasks);
    final visibleHeatmap = _expandHeatmap || daily.length <= 7
        ? daily
        : daily.sublist(daily.length - 7);
    final maxCount = daily.fold<int>(1, (m, d) => d.count > m ? d.count : m);

    final grans = [
      ('day', s.revDay),
      ('week', s.revWeek),
      ('month', s.revMonth),
      ('year', s.revYear),
    ];

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
          children: [
            // Granularity switcher
            Row(
              children: grans.map((g) {
                final sel = _granularity == g.$1;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() {
                        _granularity = g.$1;
                        _offset = 0;
                        _expandHeatmap = false;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? t.accentSoft : t.bgCardSolid,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: sel ? t.accent : t.hairline),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          g.$2,
                          style: TextStyle(
                            color: sel ? t.accent : t.text2,
                            fontSize: 13,
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),

            // Period nav
            Row(
              children: [
                IconButton(
                  icon: Icon(LucideIcons.chevronLeft, size: 18, color: t.text2),
                  onPressed: () => setState(() {
                    _offset--;
                    _expandHeatmap = false;
                  }),
                ),
                Expanded(
                  child: Text(
                    period.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.text1, fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: Icon(LucideIcons.chevronRight, size: 18, color: t.text2),
                  onPressed: () => setState(() {
                    _offset++;
                    _expandHeatmap = false;
                  }),
                ),
              ],
            ),

            // 4 KPI cards
            Row(
              children: [
                _KpiCard(label: s.revCompleted, value: '${p.doneCount}', color: t.statusGreen),
                const SizedBox(width: 8),
                _KpiCard(label: s.revCreated, value: '${p.createdCount}', color: t.accent),
                const SizedBox(width: 8),
                _KpiCard(label: s.revDocs, value: '${p.docsCount}', color: t.statusSky),
                const SizedBox(width: 8),
                _KpiCard(label: s.revNotes, value: '${p.notesCount}', color: t.statusOrange),
              ],
            ),
            const SizedBox(height: 12),

            // Completion rate bar
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.bgCardSolid,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(s.revCompletionRate, style: TextStyle(color: t.text2, fontSize: 13, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(
                        '${p.completionRate}%',
                        style: TextStyle(color: t.accent, fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: (p.completionRate / 100.0).clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: t.bgSubtle,
                      valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Heatmap
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.bgCardSolid,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(s.revHeatmap, style: TextStyle(color: t.text2, fontSize: 13, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      if (daily.length > 7)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => setState(() => _expandHeatmap = !_expandHeatmap),
                          child: Text(
                            _expandHeatmap ? s.revCollapse : s.revExpand,
                            style: TextStyle(color: t.accent, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                      childAspectRatio: 1.25,
                    ),
                    itemCount: visibleHeatmap.length,
                    itemBuilder: (_, i) {
                      final cell = visibleHeatmap[i];
                      final ratio = cell.count == 0 ? 0.0 : (cell.count / maxCount).clamp(0.2, 1.0);
                      return Container(
                        decoration: BoxDecoration(
                          color: cell.count == 0
                              ? t.bgSubtle
                              : t.accent.withValues(alpha: 0.2 + ratio * 0.75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          cell.count > 0 ? '${cell.count}' : cell.date.substring(8),
                          style: TextStyle(
                            color: cell.count > 0 ? t.accentInk : t.text4,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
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
                  borderRadius: BorderRadius.circular(14),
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

            // Project distribution
            if (p.effortByProject.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: t.bgCardSolid,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.revEnergy, style: TextStyle(color: t.text2, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    ...p.effortByProject.map((ps) {
                      final colorKey = projectColorById[ps.projectId] ?? 'slate';
                      final c = projectColorToFlutter(colorKey);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ps.name.isEmpty ? s.none : ps.name,
                                style: TextStyle(color: t.text1, fontSize: 13.5),
                              ),
                            ),
                            Text(
                              '${ps.count} (${ps.share}%)',
                              style: TextStyle(color: t.text3, fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ],
        ),

        Positioned(
          right: 18,
          bottom: 94,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FloatingActionButton.extended(
                heroTag: 'fab_review_archive',
                backgroundColor: t.surface,
                foregroundColor: t.text1,
                onPressed: () async {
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
                icon: const Icon(LucideIcons.archive, size: 16),
                label: Text(s.t('归档', 'Archive'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 10),
              FloatingActionButton.extended(
                heroTag: 'fab_review',
                onPressed: () async {
                  final md = _generateMarkdown(snap, riskTasks, s);
                  await Clipboard.setData(ClipboardData(text: md));
                  notifier.showToast(s.t('已复制复盘 Markdown 报告', 'Copied Markdown review report'));
                },
                icon: const Icon(LucideIcons.copy, size: 17),
                label: Text(s.revCopyMd, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: t.bgCardSolid,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.hairline),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(color: t.text3, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
