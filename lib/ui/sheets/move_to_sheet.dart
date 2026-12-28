import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class MoveToSheet extends ConsumerStatefulWidget {
  const MoveToSheet({super.key, required this.sourceRelPath});

  final String sourceRelPath;

  @override
  ConsumerState<MoveToSheet> createState() => _MoveToSheetState();
}

class _MoveToSheetState extends ConsumerState<MoveToSheet> {
  late String _selectedDir;

  @override
  void initState() {
    super.initState();
    _selectedDir = getParentRelPath(widget.sourceRelPath);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final currentDir = getParentRelPath(widget.sourceRelPath);
    final dirs = state.docsTree
        .where((e) => e.isDir)
        .map((e) => e.relPath)
        .toList()
      ..sort();

    // 全屏页（v1.9.6）：去掉原先写死的 65% 高度，改为占满整页
    return AnchorPageScaffold(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 16, 10),
            child: Row(
              children: [
                AnchorSquareIconButton(
                  icon: LucideIcons.x,
                  tooltip: s.close,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 8),
                Icon(LucideIcons.folderInput, size: 19, color: t.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.t('移动到…', 'Move to…'),
                    style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.accent,
                    foregroundColor: t.accentInk,
                  ),
                  onPressed: _selectedDir == currentDir
                      ? null
                      : () async {
                          await ref
                              .read(workbenchProvider.notifier)
                              .moveDoc(widget.sourceRelPath, _selectedDir);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                  child: Text(s.confirm),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                _DirOption(
                  label: s.t('根目录 (docs/)', 'Root (docs/)'),
                  strings: s,
                  isCurrent: currentDir.isEmpty,
                  selected: _selectedDir.isEmpty,
                  depth: 0,
                  onTap: () => setState(() => _selectedDir = ''),
                ),
                ...dirs.map((dir) {
                  final depth = dir.split('/').length;
                  return _DirOption(
                    label: getBaseName(dir),
                    subtitle: dir,
                    strings: s,
                    isCurrent: dir == currentDir,
                    selected: _selectedDir == dir,
                    depth: depth,
                    onTap: () => setState(() => _selectedDir = dir),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DirOption extends StatelessWidget {
  const _DirOption({
    required this.label,
    this.subtitle,
    required this.strings,
    required this.isCurrent,
    required this.selected,
    required this.depth,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final AnchorStrings strings;
  final bool isCurrent;
  final bool selected;
  final int depth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.only(left: depth * 12.0, bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? t.accentSoft : t.bgCardSolid,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? t.accent : t.hairlineSoft),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.folder, size: 17, color: selected ? t.accent : t.text2),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? t.accent : t.text1,
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: TextStyle(color: t.text3, fontSize: 11)),
                  ],
                ),
              ),
              if (isCurrent)
                Text(
                  strings.t('当前', 'Current'),
                  style: TextStyle(color: t.text3, fontSize: 11.5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
