import 'dart:async';
import 'dart:math' as math;

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/task_content.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/review_poster.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/doc_reader_sheet.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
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
  String? _selectedHeatDate;
  bool _exportingPoster = false;
  bool _fabDimmed = false;
  Timer? _scrollTimer;
  String? _customStart;
  String? _customEnd;

  @override
  void dispose() {
    _scrollTimer?.cancel();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification || notification is OverscrollNotification) {
      if (!_fabDimmed) {
        setState(() => _fabDimmed = true);
      }
      _scrollTimer?.cancel();
      _scrollTimer = Timer(const Duration(milliseconds: 320), () {
        if (mounted && _fabDimmed) {
          setState(() => _fabDimmed = false);
        }
      });
    }
    return false;
  }

  Future<void> _exportPoster({
    required ReviewSnapshot snap,
    required List<Project> projects,
    required List<({String date, int count})> daily,
    required int maxCount,
    required AnchorTokens tokens,
    required Brightness brightness,
    required AnchorStrings s,
    required WorkbenchNotifier notifier,
  }) async {
    if (_exportingPoster) return;
    setState(() => _exportingPoster = true);
    try {
      final heatCells = daily
          .map(
            (d) => ReviewPosterHeatCell(
              ymd: d.date,
              count: d.count,
              level: _heatLevel(d.count, maxCount),
            ),
          )
          .toList(growable: false);
      final res = await exportReviewPoster(
        review: snap,
        projects: projects,
        heatCells: heatCells,
        tokens: tokens,
        brightness: brightness,
        lang: s.lang,
      );
      notifier.showToast(
        s.t('已保存复盘长图：${res.filePath}', 'Saved review poster: ${res.filePath}'),
      );
    } catch (e) {
      notifier.showToast(
        s.t('生成长图失败：$e', 'Failed to export poster: $e'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _exportingPoster = false);
    }
  }

  /// 明细卡展开态（对齐 PWA `showAllDone / showAllCreated / showAllDocs`）
  bool _showAllDone = false;
  bool _showAllCreated = false;
  bool _showAllDocs = false;

  // computeReview + 热力图记忆缓存：当后台页签因无关 uiPrefs 变更重建时跳过 500 任务 + 350 文档扫描
  WorkspaceData? _cacheWorkspace;
  List<DocEntry>? _cacheDocsTree;
  Map<String, int>? _cacheDocUpdatedAt;
  String? _cacheToday;
  String? _cacheGran;
  int? _cacheOffset;
  String? _cacheCustomStart;
  String? _cacheCustomEnd;
  String? _cacheLang;
  ReviewPeriod? _cachePeriod;
  ReviewSnapshot? _cacheSnap;
  List<({String date, int count})>? _cacheDaily;

  /// 列表预览条数上限（与 PWA `ReviewTab` 常量一致）
  static const int _donePreviewLimit = 15;
  static const int _createdPreviewLimit = 12;
  static const int _docsPreviewLimit = 12;

  String _formatCustomDateLabel(String ymd, String lang) {
    final dt = parseLocalDate(ymd);
    if (dt == null) return ymd;
    if (lang == 'en') return ymd;
    return '${dt.year}年${dt.month}月${dt.day}日';
  }

  Future<void> _pickCustomDate({
    required bool isStart,
    required ReviewPeriod period,
    required AnchorTokens t,
    required String lang,
  }) async {
    final curStart = parseLocalDate(_customStart ?? period.startDate) ??
        DateTime.now().subtract(const Duration(days: 6));
    final curEnd =
        parseLocalDate(_customEnd ?? period.endDate) ?? DateTime.now();
    final initial = isStart ? curStart : curEnd;
    final firstDate = isStart ? DateTime(2020) : curStart;
    final lastDate = isStart ? curEnd : DateTime(2100);
    final safeInitial = initial.isBefore(firstDate)
        ? firstDate
        : (initial.isAfter(lastDate) ? lastDate : initial);

    final baseTheme = Theme.of(context);
    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: isStart
          ? (lang == 'en' ? 'Start Date' : '选择开始日期')
          : (lang == 'en' ? 'End Date' : '选择结束日期'),
      cancelText: lang == 'en' ? 'Cancel' : '取消',
      confirmText: lang == 'en' ? 'OK' : '确定',
      builder: (ctx, child) {
        return Theme(
          data: baseTheme.copyWith(
            colorScheme: baseTheme.colorScheme.copyWith(
              primary: t.accent,
              onPrimary: t.accentInk,
              surface: t.surface,
              onSurface: t.text1,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: t.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        if (isStart) {
          _customStart = formatDate(picked);
        } else {
          _customEnd = formatDate(picked);
        }
        _expandHeatmap = false;
        _selectedHeatDate = null;
      });
    }
  }

  /// 明细条目的时间展示：单日为 HH:mm，其余为 MM/DD（对齐 PWA `formatItemTime`）
  String _formatItemTime(int? ts, bool singleDay) {
    if (ts == null || ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    String pad(int n) => n.toString().padLeft(2, '0');
    if (singleDay) return '${pad(d.hour)}:${pad(d.minute)}';
    return '${pad(d.month)}/${pad(d.day)}';
  }

  /// 状态胶囊配色（对齐 PWA `STATUS_COLORS`）：todo 中性灰、doing 天蓝、confirm 橙、done 绿
  ({Color color, Color soft}) _statusColors(String st, AnchorTokens t) {
    return switch (st) {
      'doing' => (color: t.statusSky, soft: t.statusSkySoft),
      'confirm' => (color: t.statusOrange, soft: t.statusOrangeSoft),
      'done' => (color: t.statusGreen, soft: t.statusGreenSoft),
      _ => (color: t.text2, soft: t.bgSubtle),
    };
  }

  /// 文档名去扩展名（对齐 PWA `stripMdExtension(getBaseName(relPath))`）
  String _docBaseTitle(String name) {
    var n = name;
    for (final ext in const ['.md', '.markdown', '.html', '.htm']) {
      if (n.toLowerCase().endsWith(ext)) {
        n = n.substring(0, n.length - ext.length);
        break;
      }
    }
    return n;
  }

  /// 文档父目录（对齐 PWA `getParentRelPath`）：去掉最后一段；顶层返回空串
  String _docParentDir(String relPath) {
    final idx = relPath.lastIndexOf('/');
    if (idx <= 0) return '';
    return relPath.substring(0, idx);
  }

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

  /// 明细条目的时间展示：单日为 HH:mm，其余为 MM/DD（对齐 PWA `formatItemTime`）

  /// 明细卡通用骨架（对齐 PWA 四张明细卡的标题行 + 计数胶囊 + 内容区）：
  /// 标题行：16px 图标 + 13.5px 标题 + 右侧计数胶囊；内容为空时显示灰色空态文案。
  Widget _detailCard({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required int count,
    Color? countFg,
    Color? countBg,
    required Widget child,
  }) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: anchorCardDecoration(context, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(
                  color: countBg ?? t.bgSubtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(color: countFg ?? t.text2, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  /// 空态文案行（对齐 PWA 明细卡空态）
  Widget _detailEmpty(BuildContext context, String text) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(text, style: TextStyle(color: t.text3, fontSize: 12.5)),
    );
  }

  /// 展开全部 / 收起 切换行（对齐 PWA `ExpandToggle`）
  Widget _expandToggle({required bool expanded, required int total, required VoidCallback onTap}) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            expanded ? '收起' : '展开全部 $total 条',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  /// 「已完成待办明细」卡（对齐 PWA `ReviewTab` 已完成卡）：
  /// 条目 = 优先级色点 + 标题 + P 胶囊 + 项目胶囊，副标题摘要，右侧时间（单日 HH:mm / 其余 MM/DD）。
  Widget _buildDoneCard(
    BuildContext context,
    ReviewPersonalStats p,
    AnchorStrings s, {
    required bool isSingleDay,
  }) {
    final t = context.tokens;
    final visible = _showAllDone ? p.doneTasks : p.doneTasks.take(_donePreviewLimit).toList();
    return _detailCard(
      context: context,
      icon: LucideIcons.circleCheck,
      iconColor: t.statusGreen,
      title: s.t('已完成待办明细', 'Completed Tasks'),
      count: p.doneTasks.length,
      countFg: p.doneTasks.isNotEmpty ? t.statusGreen : t.text3,
      countBg: p.doneTasks.isNotEmpty ? t.statusGreenSoft : t.bgSubtle,
      child: p.doneTasks.isEmpty
          ? _detailEmpty(context, s.t('该时间范围内暂无已完成待办', 'No completed tasks in this period'))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  Builder(
                    builder: (context) {
                      final task = visible[i];
                      final pc = prioColor(task.prio, t);
                      final proj = ref.read(workbenchProvider).workspace.projects.where((x) => x.id == task.projectId).firstOrNull;
                      final pm = proj == null ? null : projectColorToFlutter(proj.color);
                      final secondary = taskSecondaryPreview(title: task.title, note: task.note);
                      final timeStr = _formatItemTime(task.doneAt, isSingleDay);
                      return InkWell(
                        onTap: () => showAnchorPage<void>(
                          context: context,
                          builder: (_) => TaskEditorSheet(initialTask: task),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 6, right: 7),
                                child: Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(color: pc, shape: BoxShape.circle),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      task.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: t.text1, fontSize: 13, fontWeight: FontWeight.w500),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 5,
                                      runSpacing: 3,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: t.bgSubtle,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            'P${task.prio}',
                                            style: TextStyle(color: pc, fontSize: 10.5, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        if (proj != null && pm != null)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: pm.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              proj.name,
                                              style: TextStyle(color: pm, fontSize: 10.5, fontWeight: FontWeight.w500),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (secondary.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          secondary,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: t.text3, fontSize: 11.5),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (timeStr.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(timeStr, style: TextStyle(color: t.text3, fontSize: 11)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  if (i < visible.length - 1)
                    Container(
                      height: 1,
                      margin: const EdgeInsets.only(left: 14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            t.hairline,
                            t.hairline.withValues(alpha: 0.45),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.78, 1.0],
                        ),
                      ),
                    ),
                ],
                if (p.doneTasks.length > _donePreviewLimit)
                  _expandToggle(
                    expanded: _showAllDone,
                    total: p.doneTasks.length,
                    onTap: () => setState(() => _showAllDone = !_showAllDone),
                  ),
              ],
            ),
    );
  }

  /// 「新建待办明细」卡（对齐 PWA `ReviewTab` 新建卡）：
  /// 条目 = 状态胶囊 + 标题 + 项目胶囊，右侧时间；点条目打开待办详情。
  Widget _buildCreatedCard(
    BuildContext context,
    ReviewPersonalStats p,
    AnchorStrings s,
    Map<String, String> projectColorById, {
    required bool isSingleDay,
  }) {
    final t = context.tokens;
    final visible = _showAllCreated ? p.createdTasks : p.createdTasks.take(_createdPreviewLimit).toList();
    final projById = {for (final pr in ref.read(workbenchProvider).workspace.projects) pr.id: pr};
    return _detailCard(
      context: context,
      icon: LucideIcons.listPlus,
      iconColor: t.accent,
      title: s.t('新建待办明细', 'New Tasks'),
      count: p.createdTasks.length,
      child: p.createdTasks.isEmpty
          ? _detailEmpty(context, s.t('该时间范围内暂无新建待办', 'No new tasks in this period'))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...visible.map((task) {
                  final st = task.status.isEmpty ? (task.done ? 'done' : 'todo') : task.status;
                  final sc = _statusColors(st, t);
                  final proj = projById[task.projectId];
                  final pm = proj == null ? null : projectColorToFlutter(proj.color);
                  final timeStr = _formatItemTime(task.createdAt, isSingleDay);
                  return InkWell(
                    onTap: () => showAnchorPage<void>(
                      context: context,
                      builder: (_) => TaskEditorSheet(initialTask: task),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: sc.soft,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      s.statusLabel(st),
                                      style: TextStyle(color: sc.color, fontSize: 10.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    task.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: t.text1,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      decoration: st == 'done' ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                ),
                                if (proj != null && pm != null) ...[
                                  const SizedBox(width: 5),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: pm.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        proj.name,
                                        style: TextStyle(color: pm, fontSize: 10.5, fontWeight: FontWeight.w500),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (timeStr.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(timeStr, style: TextStyle(color: t.text3, fontSize: 11)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                if (p.createdTasks.length > _createdPreviewLimit)
                  _expandToggle(
                    expanded: _showAllCreated,
                    total: p.createdTasks.length,
                    onTap: () => setState(() => _showAllCreated = !_showAllCreated),
                  ),
              ],
            ),
    );
  }

  /// 「知识库文档记录」卡（对齐 PWA `ReviewTab` 文档卡）：
  /// 条目 = 文档图标 + 文档名（去扩展名）+ 父目录胶囊，右侧时间；点击不打开正文。
  Widget _buildDocsCard(
    BuildContext context,
    ReviewPersonalStats p,
    AnchorStrings s, {
    required bool isSingleDay,
  }) {
    final t = context.tokens;
    final visible = _showAllDocs ? p.docs : p.docs.take(_docsPreviewLimit).toList();
    return _detailCard(
      context: context,
      icon: LucideIcons.bookOpen,
      iconColor: t.statusGreen,
      title: s.t('知识库文档记录', 'Docs Updated'),
      count: p.docs.length,
      child: p.docs.isEmpty
          ? _detailEmpty(context, s.t('该时间范围内暂无新增或更新的知识库文档', 'No docs created or updated in this period'))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...visible.map((doc) {
                  final title = _docBaseTitle(doc.name.isEmpty ? doc.relPath.split('/').last : doc.name);
                  final parentDir = _docParentDir(doc.relPath);
                  final timeStr = _formatItemTime(doc.updatedAt, isSingleDay);
                  return InkWell(
                    onTap: () => showAnchorPage<void>(
                      context: context,
                      builder: (_) => DocReaderPage(relPath: doc.relPath),
                    ),
                    child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(LucideIcons.fileText, size: 14, color: t.text3),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: t.text1, fontSize: 13, fontWeight: FontWeight.w500),
                                ),
                              ),
                              if (parentDir.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: t.bgSubtle,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      parentDir,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: t.text3, fontSize: 10.5),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (timeStr.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(timeStr, style: TextStyle(color: t.text3, fontSize: 11)),
                        ],
                      ],
                    ),
                    ),
                  );
                }),
                if (p.docs.length > _docsPreviewLimit)
                  _expandToggle(
                    expanded: _showAllDocs,
                    total: p.docs.length,
                    onTap: () => setState(() => _showAllDocs = !_showAllDocs),
                  ),
              ],
            ),
    );
  }

  /// 「周期灵感」卡（对齐 PWA `ReviewTab` 灵感卡，仅当区间内有随手记时渲染）：
  /// 标题带数量，条目为每条随手记首行纯文本。
  Widget _buildNotesCard(BuildContext context, ReviewPersonalStats p, AnchorStrings s) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: anchorCardDecoration(context, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.lightbulb, size: 16, color: t.statusOrange),
              const SizedBox(width: 6),
              Text(
                '${s.t('周期灵感', 'Period Notes')}（${p.notesCount}）',
                style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...p.notes.map((n) {
            final line = markdownFirstPlainLine(n.text);
            if (line.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '• $line',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.text2, fontSize: 13, height: 1.45),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final docUpdatedAt = state.syncState.docUpdatedAt;
    final bool cacheHit = _cacheSnap != null &&
        _cachePeriod != null &&
        _cacheDaily != null &&
        identical(_cacheWorkspace, state.workspace) &&
        identical(_cacheDocsTree, state.docsTree) &&
        identical(_cacheDocUpdatedAt, docUpdatedAt) &&
        _cacheToday == state.today &&
        _cacheGran == _granularity &&
        _cacheOffset == _offset &&
        _cacheCustomStart == _customStart &&
        _cacheCustomEnd == _customEnd &&
        _cacheLang == state.uiPrefs.lang;

    late final ReviewPeriod period;
    late final ReviewSnapshot snap;
    late final List<({String date, int count})> daily;

    if (cacheHit) {
      period = _cachePeriod!;
      snap = _cacheSnap!;
      daily = _cacheDaily!;
    } else {
      period = resolveReviewPeriod(
        granularity: _granularity,
        today: state.today,
        offset: _offset,
        customStart: _customStart,
        customEnd: _customEnd,
        lang: state.uiPrefs.lang,
      );
      final docEntries = state.docsTree
          .map((e) {
            final cached = docUpdatedAt[e.relPath];
            if (cached == null || cached == e.updatedAt) return e;
            return DocEntry(
              relPath: e.relPath,
              name: e.name,
              isDir: e.isDir,
              updatedAt: cached,
              size: e.size,
            );
          })
          .toList();
      snap = computeReview(
        state.workspace,
        period,
        state.today,
        docEntries: docEntries,
      );
      daily = _buildHeatmapSeries(period, snap.personal.doneTasks, state.today);
      _cacheWorkspace = state.workspace;
      _cacheDocsTree = state.docsTree;
      _cacheDocUpdatedAt = docUpdatedAt;
      _cacheToday = state.today;
      _cacheGran = _granularity;
      _cacheOffset = _offset;
      _cacheCustomStart = _customStart;
      _cacheCustomEnd = _customEnd;
      _cacheLang = state.uiPrefs.lang;
      _cachePeriod = period;
      _cacheSnap = snap;
      _cacheDaily = daily;
    }

    final p = snap.personal;
    // 单日区间：明细时间展示 HH:mm，其余展示 MM/DD（对齐 PWA `isSingleDay`）
    final isSingleDay = period.daySpan <= 1;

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
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            // Unified 5-segment frosted glass pill bar (matches PWA)
            LiquidSegmentedBar<String>(
              value: _granularity,
              options: grans.map((g) => (key: g.$1, label: g.$2)).toList(),
              onChanged: (g) {
                if (g == 'custom') {
                  final todayDt =
                      parseLocalDate(state.today) ?? DateTime.now();
                  setState(() {
                    _granularity = 'custom';
                    _customStart ??= formatDate(
                      todayDt.subtract(const Duration(days: 6)),
                    );
                    _customEnd ??= formatDate(todayDt);
                    _offset = 0;
                    _expandHeatmap = false;
                    _selectedHeatDate = null;
                  });
                } else {
                  setState(() {
                    _granularity = g;
                    _offset = 0;
                    _expandHeatmap = false;
                    _selectedHeatDate = null;
                  });
                }
              },
            ),
            const SizedBox(height: 12),

            // Custom date range dual cards (matches PWA) or period navigator: < | label + range | >
            if (_granularity == 'custom')
              Row(
                children: [
                  Expanded(
                    child: _CustomDateCard(
                      label: _formatCustomDateLabel(
                        _customStart ?? period.startDate,
                        state.uiPrefs.lang,
                      ),
                      accented: true,
                      onTap: () => _pickCustomDate(
                        isStart: true,
                        period: period,
                        t: t,
                        lang: state.uiPrefs.lang,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CustomDateCard(
                      label: _formatCustomDateLabel(
                        _customEnd ?? period.endDate,
                        state.uiPrefs.lang,
                      ),
                      accented: false,
                      onTap: () => _pickCustomDate(
                        isStart: false,
                        period: period,
                        t: t,
                        lang: state.uiPrefs.lang,
                      ),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  _SquareNavBtn(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => setState(() {
                      _offset--;
                      _expandHeatmap = false;
                      _selectedHeatDate = null;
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
                      _selectedHeatDate = null;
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
                // 导出磨砂复盘长图 PNG
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _exportingPoster
                      ? null
                      : () => _exportPoster(
                            snap: snap,
                            projects: state.workspace.projects.where((pr) => pr.isActive).toList(),
                            daily: daily,
                            maxCount: maxCount,
                            tokens: t,
                            brightness: Theme.of(context).brightness,
                            s: s,
                            notifier: notifier,
                          ),
                  child: Opacity(
                    opacity: _exportingPoster ? 0.6 : 1.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: t.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.share2, size: 13, color: t.text1),
                          const SizedBox(width: 4),
                          Text(
                            _exportingPoster
                                ? s.t('生成中…', 'Exporting…')
                                : s.t('长图', 'Poster'),
                            style: TextStyle(color: t.text1, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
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
                    // 5th column: 44x44 mini circular completion rate ring
                    _CompletionRingCol(
                      rate: p.completionRate,
                      label: s.revCompletionRate,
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
                  // 点击热力格后的磨砂浮层气泡
                  Builder(
                    builder: (context) {
                      final selectedCell = _selectedHeatDate == null
                          ? null
                          : visibleHeatmap
                              .where((c) => c.date == _selectedHeatDate)
                              .firstOrNull;
                      if (selectedCell == null) return const SizedBox.shrink();
                      final mdLabel = selectedCell.date.length >= 10
                          ? selectedCell.date.substring(5).replaceAll('-', '/')
                          : selectedCell.date;
                      final wk = weekdayLabel(selectedCell.date, lang: state.uiPrefs.lang);
                      final tipText = s.t(
                        '$mdLabel $wk · 完成 ${selectedCell.count} 项',
                        '$mdLabel $wk · ${selectedCell.count} done',
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Center(
                          child: GestureDetector(
                            onTap: () => setState(() => _selectedHeatDate = null),
                            child: LiquidGlassSurface(
                              borderRadius: BorderRadius.circular(999),
                              blur: 14,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: selectedCell.count > 0 ? t.accent : t.text4,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    tipText,
                                    style: TextStyle(
                                      color: t.text1,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [FontFeature.tabularFigures()],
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
                  // 展开 28 天热力图时顶部显示周一~周日列头
                  if (_expandHeatmap) ...[
                    Row(
                      children: (s.isEn
                              ? const ['M', 'T', 'W', 'T', 'F', 'S', 'S']
                              : const ['一', '二', '三', '四', '五', '六', '日'])
                          .map(
                            (wd) => Expanded(
                              child: Text(
                                wd,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: t.text4,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Builder(
                    builder: (context) {
                      final firstDt = _expandHeatmap && visibleHeatmap.isNotEmpty
                          ? parseLocalDate(visibleHeatmap.first.date)
                          : null;
                      final leadingBlanks =
                          firstDt != null ? (firstDt.weekday - DateTime.monday) : 0;
                      return GridView.builder(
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
                        itemCount: leadingBlanks + visibleHeatmap.length,
                        itemBuilder: (_, i) {
                          if (i < leadingBlanks) {
                            return const SizedBox.shrink();
                          }
                          final cell = visibleHeatmap[i - leadingBlanks];
                          final isToday = cell.date == state.today;
                          final isSelected = cell.date == _selectedHeatDate;
                          final level = _heatLevel(cell.count, maxCount);
                          final fill = switch (level) {
                            0 => t.bgSubtle,
                            1 => t.accentSoft,
                            2 => t.accent.withValues(alpha: 0.42),
                            _ => t.accent,
                          };
                          // 今天用 accent 描边区分；其余非零格按档位给细描边（1 档为 accent 线）
                          final Border? border;
                          if (isSelected) {
                            border = Border.all(color: t.accent, width: 2.0);
                          } else if (isToday) {
                            border = Border.all(color: t.accent, width: 1.6);
                          } else if (level == 1) {
                            border = Border.all(color: t.accent.withValues(alpha: 0.45), width: 0.5);
                          } else if (level > 1) {
                            border = Border.all(color: t.accent.withValues(alpha: 0.25), width: 0.5);
                          } else {
                            border = null;
                          }
                          return GestureDetector(
                            onTap: () => setState(() {
                              _selectedHeatDate =
                                  _selectedHeatDate == cell.date ? null : cell.date;
                            }),
                            child: AnimatedScale(
                              scale: isSelected ? 0.90 : 1.0,
                              duration: const Duration(milliseconds: 140),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: fill,
                                  borderRadius: BorderRadius.circular(4),
                                  border: border,
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  if (daily.length > 7) ...[
                    const SizedBox(height: 10),
                    Center(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() {
                          _expandHeatmap = !_expandHeatmap;
                          _selectedHeatDate = null;
                        }),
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
            const SizedBox(height: 12),
            _buildDoneCard(context, p, s, isSingleDay: isSingleDay),

            // 新建待办明细（对齐 PWA / PC ReviewView）
            const SizedBox(height: 12),
            _buildCreatedCard(context, p, s, projectColorById, isSingleDay: isSingleDay),

            // 知识库文档记录（按目录索引展示，不打开正文）
            const SizedBox(height: 12),
            _buildDocsCard(context, p, s, isSingleDay: isSingleDay),

            // 周期灵感（仅非空时渲染，对齐 PWA）
            if (p.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildNotesCard(context, p, s),
            ],
          ],
          ),
        ),

        // 统一 44 直径正圆 FAB（列表滚动时平滑缩小半透明避让，停滚 320ms 恢复）
        Positioned(
          right: 18,
          bottom: navBarFabBottomOffset(context, state.uiPrefs.navStyle),
          child: AnimatedOpacity(
            opacity: _fabDimmed ? 0.36 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: AnimatedScale(
              scale: _fabDimmed ? 0.84 : 1.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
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

/// 第 5 栏：44×44 迷你圆环完成率进度 + 居中百分比 + 「完成率」标签
class _CompletionRingCol extends StatelessWidget {
  const _CompletionRingCol({required this.rate, required this.label});

  final int rate;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clamped = rate.clamp(0, 100);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 44,
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size.square(44),
                    painter: _CompletionRingPainter(
                      progress: clamped / 100.0,
                      trackColor: t.bgSubtle,
                      progressColor: t.accent,
                    ),
                  ),
                  Text(
                    '$clamped%',
                    style: TextStyle(
                      color: clamped > 0 ? t.accent : t.text3,
                      fontSize: clamped >= 100 ? 10.5 : 11.5,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.text3, fontSize: 10.5, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompletionRingPainter extends CustomPainter {
  const _CompletionRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeW = 3.8;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeW) / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..isAntiAlias = true,
    );

    if (progress > 0) {
      final sweep = math.pi * 2 * progress.clamp(0.0, 1.0);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..color = progressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CompletionRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor;
}

/// 自定义复盘日期区间双卡片（对齐 PWA 双日期选择器样式，点击弹出单日历选择）
class _CustomDateCard extends StatelessWidget {
  const _CustomDateCard({
    required this.label,
    required this.accented,
    required this.onTap,
  });

  final String label;
  final bool accented;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: accented ? t.accent.withValues(alpha: 0.72) : t.hairline,
              width: accented ? 1.1 : 0.85,
            ),
          ),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.text1,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                LucideIcons.calendar,
                size: 14,
                color: accented ? t.accent : t.text3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
