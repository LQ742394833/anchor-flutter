import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/note_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class NotesTab extends ConsumerStatefulWidget {
  const NotesTab({super.key});

  @override
  ConsumerState<NotesTab> createState() => _NotesTabState();
}

class _NotesTabState extends ConsumerState<NotesTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedTag = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final activeNotes = state.workspace.notes.where((n) => n.isActive).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final allTags = <String>[];
    for (final n in activeNotes) {
      for (final tag in n.tags) {
        if (!allTags.contains(tag)) allTags.add(tag);
        if (allTags.length >= 6) break;
      }
      if (allTags.length >= 6) break;
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = activeNotes.where((n) {
      if (_selectedTag.isNotEmpty && !n.tags.contains(_selectedTag)) return false;
      if (q.isNotEmpty) {
        final matchText = n.text.toLowerCase().contains(q);
        final matchTag = n.tags.any((tg) => tg.toLowerCase().contains(q));
        if (!matchText && !matchTag) return false;
      }
      return true;
    }).toList();

    // Group by local day
    final grouped = <String, List<Note>>{};
    for (final n in filtered) {
      final day = formatDate(DateTime.fromMillisecondsSinceEpoch(n.createdAt));
      grouped.putIfAbsent(day, () => <Note>[]).add(n);
    }
    final days = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    final yesterday = shiftDate(state.today, -1);

    String dayHeader(String ymd) {
      if (ymd == state.today) return '${s.today} · $ymd';
      if (ymd == yesterday) return '${s.yesterday} · $ymd';
      return '$ymd · ${weekdayLabel(ymd, lang: state.uiPrefs.lang)}';
    }

    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: s.noteSearchHint,
                  prefixIcon: Icon(LucideIcons.search, size: 17, color: t.text3),
                  isDense: true,
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(LucideIcons.x, size: 16, color: t.text3),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
              ),
            ),

            if (allTags.isNotEmpty)
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  itemCount: allTags.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final tag = i == 0 ? '' : allTags[i - 1];
                    final sel = _selectedTag == tag;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() => _selectedTag = tag),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        decoration: BoxDecoration(
                          color: sel ? t.accentSoft : t.bgSubtle,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: sel ? t.accent : t.hairlineSoft),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          i == 0 ? s.all : '#$tag',
                          style: TextStyle(
                            color: sel ? t.accent : t.text2,
                            fontSize: 12,
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

            Expanded(
              child: days.isEmpty
                  ? AnchorEmptyState(icon: LucideIcons.lightbulb, message: s.noNotes)
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                      itemCount: days.length,
                      itemBuilder: (_, idx) {
                        final day = days[idx];
                        final notes = grouped[day]!;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 10, bottom: 6, left: 2),
                              child: Text(
                                dayHeader(day),
                                style: TextStyle(
                                  color: t.text3,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            ...notes.map((n) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => showAnchorPage<void>(
                                      context: context,
                                      builder: (_) => NoteEditorSheet(initialNote: n),
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: anchorCardDecoration(context, radius: 14),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            n.text,
                                            maxLines: 6,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: t.text1, fontSize: 14.5, height: 1.55),
                                          ),
                                          const SizedBox(height: 10),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  children: n.tags
                                                      .map((tg) => Container(
                                                            padding: const EdgeInsets.symmetric(
                                                              horizontal: 7,
                                                              vertical: 2,
                                                            ),
                                                            decoration: BoxDecoration(
                                                              color: t.accentSoft,
                                                              borderRadius: BorderRadius.circular(6),
                                                            ),
                                                            child: Text(
                                                              '#$tg',
                                                              style: TextStyle(
                                                                color: t.accent,
                                                                fontSize: 11,
                                                                fontWeight: FontWeight.w600,
                                                              ),
                                                            ),
                                                          ))
                                                      .toList(),
                                                ),
                                              ),
                                              InkWell(
                                                borderRadius: BorderRadius.circular(8),
                                                onTap: () => notifier.convertNoteToTask(n),
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(LucideIcons.circleCheck, size: 13, color: t.accent),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        s.convertToTask,
                                                        style: TextStyle(
                                                          color: t.accent,
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                )),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),

        Positioned(
          right: 18,
          bottom: MediaQuery.paddingOf(context).bottom + kWaterRippleNavFabBottomOffset,
          child: ScaleOnPress(
            pressedScale: 0.90,
            child: SizedBox(
              width: 44,
              height: 44,
              child: FloatingActionButton(
                heroTag: 'fab_notes',
                shape: const CircleBorder(),
                elevation: 3,
                onPressed: () => showAnchorPage<void>(
                  context: context,
                  builder: (_) => const NoteEditorSheet(),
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
