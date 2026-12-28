import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/anchor_markdown.dart';
import 'package:anchor_mobile/ui/widgets/attachment_thumbnails.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 待办抽屉（只读预览态 + 编辑态一体）。
///
/// 交互约定（对齐 PWA 端 v1.9.6）：
/// - 已存在待办（`initialTask != null`）默认进入**只读预览态**：标题 + 元数据只读 chip +
///   正文走 [AnchorMarkdownPreview] 正式渲染（表格 / 代码 / 任务清单 / 图片），右上角「编辑」才进编辑态；
///   避免点击待办卡片就直接掉进源码 TextField 并弹键盘。
/// - 新建待办（`initialTask == null`）始终直接进入编辑态并自动聚焦标题。
/// - 编辑态保留原有标题 + 备注（Markdown 源码）+ 状态 / 优先级 / 截止日期 / 所属项目 + 软删除；
///   删除与新建路径带二次确认（软删除不可撤回到原处，先确认再落库）。
/// - 只读预览态底部也不放任何可编辑控件，保证「看」与「改」两种意图互不干扰。
class TaskEditorSheet extends ConsumerStatefulWidget {
  const TaskEditorSheet({
    super.key,
    this.initialTask,
    this.initialDue,
    this.initialProjectId,
  });

  final Task? initialTask;
  final String? initialDue;
  final String? initialProjectId;

  @override
  ConsumerState<TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends ConsumerState<TaskEditorSheet> {
  late TextEditingController _titleCtrl;
  late TextEditingController _noteCtrl;
  late int _prio;
  late String _status;
  late String _due;
  late String _projectId;

  /// 是否处于编辑态：已有待办默认只读预览，新建待办默认编辑。
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    final task = widget.initialTask;
    _titleCtrl = TextEditingController(text: task?.title ?? '');
    _noteCtrl = TextEditingController(text: task?.note ?? '');
    _prio = task?.prio ?? 2;
    _status = task?.status ?? 'todo';
    _due = task?.due ?? widget.initialDue ?? '';
    _projectId = task?.projectId ?? widget.initialProjectId ?? '';
    // 已有待办先看预览，新建才直接进编辑
    _editing = task == null;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    var title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      final firstLine = _noteCtrl.text
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (firstLine.isEmpty) return;
      title = firstLine.length > 140 ? firstLine.substring(0, 140) : firstLine;
    }
    await ref.read(workbenchProvider.notifier).saveTask(
          id: widget.initialTask?.id,
          title: title,
          note: _noteCtrl.text,
          prio: _prio,
          status: _status,
          due: _due,
          projectId: _projectId,
        );
    if (mounted) Navigator.of(context).pop();
  }

  /// 删除待办：编辑态与预览态共用，先弹二次确认再软删除（与 PWA 端 ConfirmDialog 一致）。
  Future<void> _confirmDelete(AnchorStrings s) async {
    final task = widget.initialTask;
    if (task == null) return;
    final ok = await showAnchorConfirm(
      context: context,
      title: s.deleteTaskConfirmTitle,
      message: s.deleteTaskConfirmMsg,
      confirmLabel: s.delete,
      cancelLabel: s.cancel,
      destructive: true,
    );
    if (!ok) return;
    await ref.read(workbenchProvider.notifier).softDeleteTask(task.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDate() async {
    final initDate = parseLocalDate(_due) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _due = formatDate(picked));
    }
  }

  Future<void> _createProjectInline(AnchorStrings s) async {
    final nameCtrl = TextEditingController();
    var color = kProjectColors.first;
    final t = context.tokens;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: t.surface,
          title: Text(s.newProject, style: TextStyle(color: t.text1, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: s.t('项目名称', 'Project name')),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kProjectColors.map((c) {
                  final sel = color == c;
                  return InkWell(
                    onTap: () => setLocal(() => color = c),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: projectColorToFlutter(c),
                        shape: BoxShape.circle,
                        border: sel ? Border.all(color: t.text1, width: 2.5) : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(s.create)),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (created == true && name.isNotEmpty) {
      final p = await ref.read(workbenchProvider.notifier).addProject(name, color);
      if (mounted) setState(() => _projectId = p.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final activeProjects = state.workspace.projects.where((p) => p.isActive).toList();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    // 标题区：新建 → 新建待办；编辑 → 编辑待办；其余 → 待办详情
    final title = widget.initialTask == null
        ? s.newTask
        : _editing
            ? s.editTask
            : s.taskDetail;

    // 全屏页（v1.9.6）：由 AnchorPageScaffold 提供画布底色与安全区。
    // v1.9.7：顶栏改用 AnchorPageHeader 并固定在滚动区外（标题严格居中，不随正文滚走）
    return AnchorPageScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnchorPageHeader(
            leading: AnchorSquareIconButton(
              icon: LucideIcons.x,
              tooltip: s.close,
              onTap: () => Navigator.of(context).pop(),
            ),
            title: title,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.initialTask != null)
                  IconButton(
                    icon: Icon(LucideIcons.trash2, size: 18, color: t.statusRed),
                    tooltip: s.delete,
                    onPressed: () => _confirmDelete(s),
                  ),
                if (!_editing)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: t.accent,
                      foregroundColor: t.accentInk,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () {
                      HapticTap.tap();
                      setState(() => _editing = true);
                    },
                    icon: const Icon(LucideIcons.pencil, size: 15),
                    label: Text(s.edit),
                  )
                else
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: t.accent,
                      foregroundColor: t.accentInk,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _save,
                    child: Text(s.save),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 22 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [

          // 已有待办默认只读预览：Markdown 正式渲染，不出现任何源码输入框
          if (!_editing)
            _TaskPreview(
              task: widget.initialTask!,
              project: activeProjects.where((p) => p.id == widget.initialTask!.projectId).firstOrNull,
              strings: s,
            )
          else ...[
            TextField(
              controller: _titleCtrl,
              autofocus: widget.initialTask == null,
              style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w600),
              decoration: InputDecoration(hintText: s.taskTitleHint),
            ),
            const SizedBox(height: 10),

            TextField(
              controller: _noteCtrl,
              minLines: 4,
              maxLines: 8,
              style: TextStyle(color: t.text1, fontSize: 14, height: 1.5),
              decoration: InputDecoration(hintText: s.taskNoteHint),
            ),
            const SizedBox(height: 14),

            // Status route
            Text(s.status, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(
              children: kTaskStatusOrder.map((st) {
                final sel = _status == st;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => setState(() => _status = st),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? t.accentSoft : t.bgSubtle,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: sel ? t.accent : t.hairline),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          s.statusLabel(st),
                          style: TextStyle(
                            color: sel ? t.accent : t.text2,
                            fontSize: 12,
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Priority
            Text(s.priority, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(
              children: [1, 2, 3, 4].map((p) {
                final sel = _prio == p;
                final c = prioColor(p, t);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => setState(() => _prio = p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? c.withValues(alpha: 0.18) : t.bgSubtle,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: sel ? c : t.hairline),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'P$p',
                          style: TextStyle(
                            color: sel ? c : t.text2,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Due date
            Text(s.dueDate, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _DateChip(
                  label: s.today,
                  selected: _due == state.today,
                  onTap: () => setState(() => _due = state.today),
                ),
                _DateChip(
                  label: s.tomorrow,
                  selected: _due == shiftDate(state.today, 1),
                  onTap: () => setState(() => _due = shiftDate(state.today, 1)),
                ),
                _DateChip(
                  label: _due.isEmpty ? s.t('选择日期', 'Pick date') : _due,
                  selected: _due.isNotEmpty && _due != state.today && _due != shiftDate(state.today, 1),
                  onTap: _pickDate,
                ),
                if (_due.isNotEmpty)
                  _DateChip(
                    label: s.clearDate,
                    selected: false,
                    onTap: () => setState(() => _due = ''),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Project pills
            Text(s.project, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _DateChip(
                  label: s.none,
                  selected: _projectId.isEmpty,
                  onTap: () => setState(() => _projectId = ''),
                ),
                ...activeProjects.map((p) {
                  final sel = _projectId == p.id;
                  final c = projectColorToFlutter(p.color);
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => setState(() => _projectId = p.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: sel ? c.withValues(alpha: 0.2) : t.bgSubtle,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: sel ? c : t.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                          const SizedBox(width: 6),
                          Text(p.name, style: TextStyle(color: sel ? c : t.text1, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  );
                }),
                _DateChip(
                  label: s.newProject,
                  selected: false,
                  onTap: () => _createProjectInline(s),
                ),
              ],
            ),
          ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 只读元数据 chip 的统一外观（状态 / 优先级 / 项目 / 截止日期）
class _ReadonlyChip extends StatelessWidget {
  const _ReadonlyChip({required this.label, required this.fg, required this.bg, this.icon, this.dot});

  final String label;
  final Color fg;
  final Color bg;
  final IconData? icon;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(label, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// 待办只读预览态（默认视图）。
///
/// 职责：
/// 1. 顶部元数据只读 chip：状态 / 优先级 / 所属项目 / 截止日期（与列表卡片信息一致，但不可交互）；
/// 2. 正文用 [AnchorMarkdownPreview] 渲染（支持标题、表格、任务清单、代码块与 Markdown 图片）；
/// 3. 空正文时给出「点右上角编辑补充」占位提示，不出现 TextField / 软键盘；
/// 4. 图片附件（`kind == 'image'`）以只读缩略图展示，字节走 [WorkbenchNotifier.loadAttachmentBytes]。
class _TaskPreview extends ConsumerWidget {
  const _TaskPreview({required this.task, required this.project, required this.strings});

  final Task task;
  final Project? project;
  final AnchorStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final s = strings;
    final pColor = prioColor(task.prio, t);
    final status = task.status.isEmpty ? (task.done ? 'done' : 'todo') : task.status;
    final dueLabel = task.due.isEmpty
        ? s.taskUnscheduled
        : (task.startDate != null && task.startDate!.isNotEmpty && task.startDate != task.due
            ? '${task.startDate} ~ ${task.due}'
            : task.due) +
            ((task.startTime ?? '').isNotEmpty || (task.endTime ?? '').isNotEmpty
                ? ' ${task.startTime ?? '--:--'}-${task.endTime ?? '--:--'}'
                : '');
    /// 正文来源：统一正文优先；仅有标题的旧数据（note 为空）退回展示 `title`，避免预览出现空白
    final heading = task.title.trim();
    final note = task.note.trim();
    final imageAttachments = task.attachments.where((a) => a.kind == 'image').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 元数据只读 chip 区
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _ReadonlyChip(label: s.statusLabel(status), fg: t.accent, bg: t.accentSoft),
            _ReadonlyChip(label: 'P${task.prio}', fg: pColor, bg: pColor.withValues(alpha: 0.14)),
            if (project != null)
              _ReadonlyChip(
                label: project!.name,
                fg: projectColorToFlutter(project!.color),
                bg: projectColorToFlutter(project!.color).withValues(alpha: 0.14),
                dot: projectColorToFlutter(project!.color),
              )
            else
              _ReadonlyChip(label: s.taskNoProject, fg: t.text3, bg: t.bgSubtle),
            _ReadonlyChip(
              label: dueLabel,
              fg: task.due.isEmpty ? t.text3 : t.text2,
              bg: t.bgSubtle,
              icon: LucideIcons.calendar,
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 正文：标题（如与备注首行重复则不重复展示）+ 备注 Markdown 正式渲染
        Container(
          constraints: const BoxConstraints(minHeight: 120),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: t.bgSubtle,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.hairlineSoft),
          ),
          child: heading.isEmpty && note.isEmpty
              ? Text(s.taskEmptyBody, style: TextStyle(color: t.text3, fontSize: 14, height: 1.6))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (heading.isNotEmpty &&
                        (note.isEmpty || !note.startsWith(heading)))
                      Padding(
                        padding: EdgeInsets.only(bottom: note.isEmpty ? 0 : 10),
                        child: Text(
                          heading,
                          style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700, height: 1.4),
                        ),
                      ),
                    if (note.isNotEmpty || heading.isEmpty)
                      AnchorMarkdownPreview(source: note, baseFontSize: 15.5, strings: s),
                  ],
                ),
        ),

        if (imageAttachments.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            s.attachmentCountLabel(imageAttachments.length),
            style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          AttachmentThumbnails(attachments: imageAttachments),
        ],
      ],
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? t.accentSoft : t.bgSubtle,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? t.accent : t.hairline),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? t.accent : t.text2,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
