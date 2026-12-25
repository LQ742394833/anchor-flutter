import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class TrashSheet extends ConsumerWidget {
  const TrashSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final deletedTasks = state.workspace.tasks.where((e) => !e.isActive).toList();
    final deletedNotes = state.workspace.notes.where((e) => !e.isActive).toList();
    final total = deletedTasks.length + deletedNotes.length;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 14, 10),
            child: Row(
              children: [
                AnchorSquareIconButton(
                  icon: LucideIcons.x,
                  tooltip: s.close,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 8),
                Icon(LucideIcons.trash2, size: 19, color: t.statusRed),
                const SizedBox(width: 8),
                Text(
                  s.t('回收站（$total）', 'Trash ($total)'),
                  style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (total > 0)
                  TextButton(
                    onPressed: () async {
                      final ok = await showAnchorConfirm(
                        context: context,
                        title: s.t('清空回收站', 'Empty Trash'),
                        message: s.t('彻底删除所有回收站记录？此操作不可撤销。', 'Permanently delete all items in trash?'),
                        confirmLabel: s.delete,
                        cancelLabel: s.cancel,
                        destructive: true,
                      );
                      if (ok) await notifier.emptyTrash();
                    },
                    child: Text(s.t('清空', 'Empty'), style: TextStyle(color: t.statusRed)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: total == 0
                ? AnchorEmptyState(
                    icon: LucideIcons.trash,
                    message: s.t('回收站为空（软删除记录保留 3 天）', 'Trash is empty (items kept for 3 days)'),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      ...deletedTasks.map((task) => _TrashRow(
                            icon: LucideIcons.circleCheck,
                            title: task.title,
                            badge: s.tabTasks,
                            onRestore: () => notifier.restoreTask(task.id),
                            onPurge: () => notifier.purgeDeletedTask(task.id),
                          )),
                      ...deletedNotes.map((note) => _TrashRow(
                            icon: LucideIcons.lightbulb,
                            title: note.text.split('\n').first,
                            badge: s.tabNotes,
                            onRestore: () => notifier.restoreNote(note.id),
                            onPurge: () => notifier.purgeDeletedNote(note.id),
                          )),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.icon,
    required this.title,
    required this.badge,
    required this.onRestore,
    required this.onPurge,
  });

  final IconData icon;
  final String title;
  final String badge;
  final VoidCallback onRestore;
  final VoidCallback onPurge;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: t.bgCardSolid,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.hairlineSoft),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: t.text3),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.text1, fontSize: 14)),
                  Text(badge, style: TextStyle(color: t.text3, fontSize: 11)),
                ],
              ),
            ),
            IconButton(
              icon: Icon(LucideIcons.rotateCcw, size: 16, color: t.accent),
              onPressed: onRestore,
            ),
            IconButton(
              icon: Icon(LucideIcons.x, size: 16, color: t.statusRed),
              onPressed: onPurge,
            ),
          ],
        ),
      ),
    );
  }
}
