import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/domain/search.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/doc_reader_sheet.dart';
import 'package:anchor_mobile/ui/sheets/note_editor_sheet.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class SearchSheet extends ConsumerStatefulWidget {
  const SearchSheet({super.key});

  @override
  ConsumerState<SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends ConsumerState<SearchSheet> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _commitRecent() {
    final q = _ctrl.text.trim();
    if (q.isNotEmpty) {
      ref.read(workbenchProvider.notifier).addRecentSearch(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final query = _ctrl.text.trim();

    final results = searchAll(
      query: query,
      workspace: state.workspace,
      docsTree: state.docsTree,
    );

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.82,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _commitRecent(),
              decoration: InputDecoration(
                hintText: s.t('全局搜索待办、随手记、知识库文档…', 'Search tasks, notes, docs…'),
                prefixIcon: Icon(LucideIcons.search, size: 18, color: t.text3),
                suffixIcon: query.isNotEmpty
                    ? IconButton(
                        icon: Icon(LucideIcons.x, size: 16, color: t.text3),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
                ),
                const SizedBox(width: 8),
                AnchorSquareIconButton(
                  icon: LucideIcons.x,
                  tooltip: s.close,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          Expanded(
            child: query.isEmpty
                ? ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      if (state.uiPrefs.recentSearches.isNotEmpty) ...[
                        Row(
                          children: [
                            Text(
                              s.t('最近搜索', 'Recent Searches'),
                              style: TextStyle(color: t.text3, fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: notifier.clearRecentSearches,
                              child: Text(s.t('清空', 'Clear'), style: TextStyle(color: t.text3, fontSize: 12)),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: state.uiPrefs.recentSearches
                              .map((item) => InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () {
                                      _ctrl.text = item;
                                      setState(() {});
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: t.bgSubtle,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(color: t.hairlineSoft),
                                      ),
                                      child: Text(item, style: TextStyle(color: t.text2, fontSize: 13)),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ] else
                        AnchorEmptyState(
                          icon: LucideIcons.search,
                          message: s.t('输入关键字搜索全部工作区内容', 'Type keywords to search across Anchor'),
                        ),
                    ],
                  )
                : results.isEmpty
                    ? AnchorEmptyState(
                        icon: LucideIcons.searchX,
                        message: s.t('未找到与「$query」相关的结果', 'No results for "$query"'),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        children: [
                          if (results.tasks.isNotEmpty) ...[
                            _SectionLabel('${s.tabTasks} (${results.tasks.length})'),
                            ...results.tasks.map((task) => _HitTile(
                                  icon: LucideIcons.circleCheck,
                                  title: task.title,
                                  subtitle: task.due.isNotEmpty ? task.due : s.statusLabel(task.status),
                                  onTap: () {
                                    _commitRecent();
                                    Navigator.of(context).pop();
                                    showAnchorSheet<void>(
                                      context: context,
                                      builder: (_) => TaskEditorSheet(initialTask: task),
                                    );
                                  },
                                )),
                          ],
                          if (results.docs.isNotEmpty) ...[
                            _SectionLabel('${s.tabKnowledge} (${results.docs.length})'),
                            ...results.docs.map((doc) => _HitTile(
                                  icon: LucideIcons.bookText,
                                  title: stripDocExtension(doc.name),
                                  subtitle: doc.relPath,
                                  onTap: () {
                                    _commitRecent();
                                    Navigator.of(context).pop();
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => DocReaderPage(relPath: doc.relPath),
                                      ),
                                    );
                                  },
                                )),
                          ],
                          if (results.notes.isNotEmpty) ...[
                            _SectionLabel('${s.tabNotes} (${results.notes.length})'),
                            ...results.notes.map((note) => _HitTile(
                                  icon: LucideIcons.lightbulb,
                                  title: note.text.split('\n').first,
                                  subtitle: note.tags.map((e) => '#$e').join(' '),
                                  onTap: () {
                                    _commitRecent();
                                    Navigator.of(context).pop();
                                    showAnchorSheet<void>(
                                      context: context,
                                      builder: (_) => NoteEditorSheet(initialNote: note),
                                    );
                                  },
                                )),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6, left: 2),
      child: Text(text, style: TextStyle(color: t.text3, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _HitTile extends StatelessWidget {
  const _HitTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: t.bgCardSolid,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.hairlineSoft),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: t.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text1, fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.text3, fontSize: 11.5),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
