import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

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

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 22 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AnchorSquareIconButton(
                icon: LucideIcons.x,
                tooltip: s.close,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              Text(
                widget.initialTask == null ? s.newTask : s.editTask,
                style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (widget.initialTask != null)
                IconButton(
                  icon: Icon(LucideIcons.trash2, size: 18, color: t.statusRed),
                  onPressed: () async {
                    await ref.read(workbenchProvider.notifier).softDeleteTask(widget.initialTask!.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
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
          const SizedBox(height: 12),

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
      ),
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
