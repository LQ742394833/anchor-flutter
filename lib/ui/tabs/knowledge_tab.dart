import 'package:anchor_mobile/domain/doc_drag.dart';
import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/sheets/doc_reader_sheet.dart';
import 'package:anchor_mobile/ui/sheets/knowledge_planet_page.dart';
import 'package:anchor_mobile/ui/sheets/move_to_sheet.dart';
import 'package:anchor_mobile/ui/sheets/sync_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class KnowledgeTab extends ConsumerStatefulWidget {
  const KnowledgeTab({super.key});

  @override
  ConsumerState<KnowledgeTab> createState() => _KnowledgeTabState();
}

class _KnowledgeTabState extends ConsumerState<KnowledgeTab> {
  final TextEditingController _filterCtrl = TextEditingController();
  final Set<String> _expanded = <String>{};

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  Map<String, int> _computeFolderFileCounts(List<DocTreeNode> roots) {
    final map = <String, int>{};
    int walk(DocTreeNode n) {
      if (!n.entry.isDir) return 1;
      var total = 0;
      for (final c in n.children) {
        total += walk(c);
      }
      map[n.entry.relPath] = total;
      return total;
    }

    for (final r in roots) {
      walk(r);
    }
    return map;
  }

  Future<void> _createNewDoc(AnchorStrings s, {String parentDir = ''}) async {
    final pathCtrl = TextEditingController(
      text: parentDir.isEmpty ? '' : '$parentDir/',
    );
    final t = context.tokens;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(s.kbNewDoc, style: TextStyle(color: t.text1, fontSize: 16)),
        content: TextField(
          controller: pathCtrl,
          autofocus: true,
          decoration: InputDecoration(hintText: s.kbDocPathHint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(s.create)),
        ],
      ),
    );
    var rel = normalizeDocRelPath(pathCtrl.text.trim());
    pathCtrl.dispose();
    if (ok == true && rel.isNotEmpty) {
      if (!rel.toLowerCase().endsWith('.md')) rel = '$rel.md';
      final title = stripDocExtension(getBaseName(rel));
      await ref.read(workbenchProvider.notifier).saveDocContent(rel, '# $title\n\n');
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => DocReaderPage(relPath: rel)),
        );
      }
    }
  }

  Future<void> _createNewFolder(AnchorStrings s, {String parentDir = ''}) async {
    final pathCtrl = TextEditingController(
      text: parentDir.isEmpty ? '' : '$parentDir/',
    );
    final t = context.tokens;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(s.t('新建目录', 'New Folder'), style: TextStyle(color: t.text1, fontSize: 16)),
        content: TextField(
          controller: pathCtrl,
          autofocus: true,
          decoration: InputDecoration(hintText: s.t('目录路径，如：工作/项目A', 'e.g. work/project-a')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(s.create)),
        ],
      ),
    );
    final rel = normalizeDocRelPath(pathCtrl.text.trim());
    pathCtrl.dispose();
    if (ok == true && rel.isNotEmpty) {
      await ref.read(workbenchProvider.notifier).createFolder(rel);
      if (mounted) setState(() => _expanded.add(rel));
    }
  }

  Future<void> _renameDocDialog(AnchorStrings s, String relPath) async {
    final ctrl = TextEditingController(text: getBaseName(relPath));
    final t = context.tokens;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(s.t('重命名文档', 'Rename Document'), style: TextStyle(color: t.text1, fontSize: 16)),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(s.confirm)),
        ],
      ),
    );
    final nextName = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && nextName.isNotEmpty) {
      await ref.read(workbenchProvider.notifier).renameDoc(relPath, nextName);
    }
  }

  Future<void> _showRowMenu({
    required String relPath,
    required bool isDir,
    required bool isPinned,
    required AnchorStrings s,
  }) async {
    final notifier = ref.read(workbenchProvider.notifier);
    final isMd = !isDir && isMarkdownDocPath(relPath);
    final t = context.tokens;

    await showAnchorSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(
                relPath,
                style: TextStyle(color: t.text3, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: Icon(isPinned ? LucideIcons.starOff : LucideIcons.star, size: 18, color: t.statusOrange),
              title: Text(isPinned ? s.kbUnpin : s.kbPin),
              onTap: () {
                Navigator.of(ctx).pop();
                notifier.togglePinDoc(relPath);
              },
            ),
            if (isDir) ...[
              ListTile(
                leading: Icon(LucideIcons.filePlus, size: 18, color: t.accent),
                title: Text(s.t('在此新建文档', 'New Doc Here')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _createNewDoc(s, parentDir: relPath);
                },
              ),
              ListTile(
                leading: Icon(LucideIcons.folderPlus, size: 18, color: t.accent),
                title: Text(s.t('在此新建目录', 'New Folder Here')),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _createNewFolder(s, parentDir: relPath);
                },
              ),
            ] else ...[
              if (isMd) ...[
                ListTile(
                  leading: Icon(LucideIcons.pencil, size: 18, color: t.text2),
                  title: Text(s.t('重命名', 'Rename')),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _renameDocDialog(s, relPath);
                  },
                ),
                ListTile(
                  leading: Icon(LucideIcons.copyPlus, size: 18, color: t.text2),
                  title: Text(s.t('创建副本', 'Duplicate')),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    notifier.duplicateDoc(relPath);
                  },
                ),
                ListTile(
                  leading: Icon(LucideIcons.folderInput, size: 18, color: t.text2),
                  title: Text(s.t('移动到…', 'Move to…')),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    showAnchorSheet<void>(
                      context: context,
                      builder: (_) => MoveToSheet(sourceRelPath: relPath),
                    );
                  },
                ),
              ],
              ListTile(
                leading: Icon(LucideIcons.link, size: 18, color: t.text2),
                title: Text(s.t('复制引用链接', 'Copy Reference Link')),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final title = stripDocExtension(getBaseName(relPath));
                  await Clipboard.setData(ClipboardData(text: '[$title]($relPath)'));
                  notifier.showToast(s.t('已复制文档引用链接', 'Copied doc reference link'));
                },
              ),
            ],
            ListTile(
              leading: Icon(LucideIcons.trash2, size: 18, color: t.statusRed),
              title: Text(s.delete, style: TextStyle(color: t.statusRed)),
              onTap: () async {
                Navigator.of(ctx).pop();
                final ok = await showAnchorConfirm(
                  context: context,
                  title: s.delete,
                  message: s.t(
                    '将删除「$relPath」并加入远端删除队列（不可逆，不进入回收站）。确认？',
                    'Delete "$relPath" and queue remote deletion (irreversible)?',
                  ),
                  confirmLabel: s.delete,
                  cancelLabel: s.cancel,
                  destructive: true,
                );
                if (ok) await notifier.deleteDoc(relPath);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openDoc(String relPath) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DocReaderPage(relPath: relPath)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    final q = _filterCtrl.text.trim().toLowerCase();
    final entries = state.docsTree;
    final allDirs = entries.where((e) => e.isDir).map((e) => e.relPath).toSet();
    final allExpanded = allDirs.isNotEmpty && _expanded.containsAll(allDirs);
    final tree = buildDocTree(entries, docOrder: state.workspace.meta.docOrder);
    final folderCounts = _computeFolderFileCounts(tree);
    final pinned = state.pinnedDocs;

    final flatMatches = q.isEmpty
        ? null
        : entries
            .where((e) => !e.isDir && e.relPath.toLowerCase().contains(q))
            .toList();

    return Stack(
      children: [
        Column(
          children: [
            // Compact search + expand/new folder bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _filterCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: s.kbSearchHint,
                        prefixIcon: Icon(LucideIcons.search, size: 17, color: t.text3),
                        isDense: true,
                        suffixIcon: _filterCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: Icon(LucideIcons.x, size: 16, color: t.text3),
                                onPressed: () {
                                  _filterCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (allDirs.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: allExpanded ? s.revCollapse : s.revExpand,
                      onPressed: () {
                        setState(() {
                          if (allExpanded) {
                            _expanded.clear();
                          } else {
                            _expanded.addAll(allDirs);
                          }
                        });
                      },
                      icon: Icon(
                        allExpanded ? LucideIcons.chevronsDownUp : LucideIcons.chevronsUpDown,
                        size: 18,
                        color: t.text2,
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: s.t('知识星球', 'Knowledge Planet'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const KnowledgePlanetPage(),
                        ),
                      );
                    },
                    icon: Icon(LucideIcons.orbit, size: 18, color: t.accent),
                  ),
                  IconButton(
                    tooltip: s.t('新建目录', 'New Folder'),
                    onPressed: () => _createNewFolder(s),
                    icon: Icon(LucideIcons.folderPlus, size: 18, color: t.text2),
                  ),
                ],
              ),
            ),

            Expanded(
              child: entries.isEmpty
                  ? AnchorEmptyState(
                      icon: LucideIcons.bookOpen,
                      message: s.kbEmpty,
                      action: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.accent,
                          foregroundColor: t.accentInk,
                        ),
                        onPressed: () => showAnchorSheet<void>(
                          context: context,
                          builder: (_) => const SyncSheet(),
                        ),
                        icon: const Icon(LucideIcons.gitBranch, size: 16),
                        label: Text(s.setSyncEntry),
                      ),
                    )
                  : flatMatches != null && flatMatches.isEmpty
                      // 检索无命中：不渲染空的立体卡片，直接居中提示一行文案
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 80),
                            child: Text(
                              s.t('未找到匹配的文档', 'No matching documents'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: t.text3, fontSize: 13.5),
                            ),
                          ),
                        )
                      : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 110),
                      children: [
                        // Pinned section in a single sleek grouped card
                        if (q.isEmpty && pinned.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                            child: Text(
                              s.kbPinned,
                              style: TextStyle(color: t.text3, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: anchorCardDecoration(context, radius: 16),
                            child: Column(
                              children: pinned.map((rel) {
                                final isDir = allDirs.contains(rel);
                                return _TreeRow(
                                  name: isDir ? getBaseName(rel) : stripDocExtension(getBaseName(rel)),
                                  subtitle: rel,
                                  isDir: isDir,
                                  hasChildren: isDir,
                                  isExpanded: _expanded.contains(rel),
                                  isPdf: isPdfDocPath(rel),
                                  isHtml: isHtmlDocPath(rel),
                                  isPinned: true,
                                  isConflict: rel.contains('.conflict-'),
                                  depth: 0,
                                  onTap: () {
                                    if (isDir) {
                                      setState(() => _expanded.add(rel));
                                    } else {
                                      _openDoc(rel);
                                    }
                                  },
                                  onMore: () => _showRowMenu(
                                    relPath: rel,
                                    isDir: isDir,
                                    isPinned: true,
                                    s: s,
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Directory tree wrapped in ONE sleek rounded card (matches PWA ap-card)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: anchorCardDecoration(context, radius: 16),
                          child: Column(
                            children: flatMatches != null
                                ? flatMatches
                                    .map((e) => _TreeRow(
                                          name: stripDocExtension(e.name),
                                          subtitle: e.relPath,
                                          isDir: false,
                                          isPdf: isPdfDocPath(e.relPath),
                                          isHtml: isHtmlDocPath(e.relPath),
                                          isPinned: pinned.contains(e.relPath),
                                          isConflict: e.relPath.contains('.conflict-'),
                                          depth: 0,
                                          onTap: () => _openDoc(e.relPath),
                                          onMore: () => _showRowMenu(
                                            relPath: e.relPath,
                                            isDir: false,
                                            isPinned: pinned.contains(e.relPath),
                                            s: s,
                                          ),
                                        ))
                                    .toList()
                                : _buildNodes(tree, 0, pinned, folderCounts, s),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),

        Positioned(
          right: 18,
          bottom: 94,
          child: ScaleOnPress(
            pressedScale: 0.90,
            child: SizedBox(
              width: 44,
              height: 44,
              child: FloatingActionButton(
                heroTag: 'fab_kb',
                shape: const CircleBorder(),
                elevation: 3,
                onPressed: () => _createNewDoc(s),
                child: const Icon(LucideIcons.plus, size: 21),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildNodes(
    List<DocTreeNode> nodes,
    int depth,
    List<String> pinned,
    Map<String, int> folderCounts,
    AnchorStrings s,
  ) {
    return nodes
        .map((node) => _buildNode(node, depth, pinned, folderCounts, s))
        .toList();
  }

  /// 构建单个节点：目录行 + 可折叠子树（子行常驻构建，由 [CollapsibleChildren] 控制显隐，
  /// 这样展开/收起才能有高度与淡入淡出过渡，而不是瞬间出现/消失）。
  Widget _buildNode(
    DocTreeNode node,
    int depth,
    List<String> pinned,
    Map<String, int> folderCounts,
    AnchorStrings s,
  ) {
    final entry = node.entry;
    final isExpanded = _expanded.contains(entry.relPath);
    final hasChildren = entry.isDir && node.children.isNotEmpty;

    final row = _DraggableTreeRow(
      entry: entry,
      name: entry.isDir ? entry.name : stripDocExtension(entry.name),
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      isPdf: isPdfDocPath(entry.relPath),
      isHtml: isHtmlDocPath(entry.relPath),
      isPinned: pinned.contains(entry.relPath),
      isConflict: entry.relPath.contains('.conflict-'),
      fileCount: entry.isDir ? (folderCounts[entry.relPath] ?? node.children.length) : null,
      depth: depth,
      onTap: () {
        if (entry.isDir) {
          if (hasChildren) {
            setState(() {
              if (isExpanded) {
                _expanded.remove(entry.relPath);
              } else {
                _expanded.add(entry.relPath);
              }
            });
          }
        } else {
          _openDoc(entry.relPath);
        }
      },
      onMore: () => _showRowMenu(
        relPath: entry.relPath,
        isDir: entry.isDir,
        isPinned: pinned.contains(entry.relPath),
        s: s,
      ),
      onDrop: (src, zone) async {
        final notifier = ref.read(workbenchProvider.notifier);
        if (zone is DropZoneInside) {
          if (!src.isDir) {
            await notifier.moveDoc(src.relPath, zone.dirRelPath);
            if (mounted && zone.dirRelPath.isNotEmpty) {
              setState(() => _expanded.add(zone.dirRelPath));
            }
          }
        } else if (zone is DropZoneSibling) {
          await notifier.reorderDocEntry(
            srcRelPath: src.relPath,
            targetRelPath: zone.targetRelPath,
            placeAfter: zone.kind == 'after',
          );
        }
      },
    );

    if (!hasChildren) return row;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        CollapsibleChildren(
          expanded: isExpanded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buildNodes(node.children, depth + 1, pinned, folderCounts, s),
          ),
        ),
      ],
    );
  }
}

/// Long-press draggable + drop-zone aware tree row (300ms delay, 70% frosted ghost,
/// 20/60/20 folder & 50/50 file drop zones powered by `resolveDropZone`).
class _DraggableTreeRow extends StatefulWidget {
  const _DraggableTreeRow({
    required this.entry,
    required this.name,
    required this.hasChildren,
    required this.isExpanded,
    required this.isPdf,
    required this.isHtml,
    required this.isPinned,
    required this.isConflict,
    required this.fileCount,
    required this.depth,
    required this.onTap,
    required this.onMore,
    required this.onDrop,
  });

  final DocEntry entry;
  final String name;
  final bool hasChildren;
  final bool isExpanded;
  final bool isPdf;
  final bool isHtml;
  final bool isPinned;
  final bool isConflict;
  final int? fileCount;
  final int depth;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final Future<void> Function(DocEntry src, DropZone zone) onDrop;

  @override
  State<_DraggableTreeRow> createState() => _DraggableTreeRowState();
}

class _DraggableTreeRowState extends State<_DraggableTreeRow> {
  DropZone? _hoverZone;

  DropZone? _computeZone(DragTargetDetails<DocEntry> details) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || box.size.height <= 0) return null;
    final local = box.globalToLocal(details.offset);
    final ratio = (local.dy / box.size.height).clamp(0.0, 1.0);
    return resolveDropZone(
      srcRelPath: details.data.relPath,
      srcIsDir: details.data.isDir,
      targetRelPath: widget.entry.relPath,
      targetIsDir: widget.entry.isDir,
      ratio: ratio,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final width = MediaQuery.of(context).size.width * 0.70;

    final row = _TreeRow(
      name: widget.name,
      isDir: widget.entry.isDir,
      hasChildren: widget.hasChildren,
      isExpanded: widget.isExpanded,
      isPdf: widget.isPdf,
      isHtml: widget.isHtml,
      isPinned: widget.isPinned,
      isConflict: widget.isConflict,
      fileCount: widget.fileCount,
      depth: widget.depth,
      onTap: widget.onTap,
      onMore: widget.onMore,
    );

    final isInside = _hoverZone is DropZoneInside;
    final isBefore = _hoverZone is DropZoneSibling && (_hoverZone! as DropZoneSibling).kind == 'before';
    final isAfter = _hoverZone is DropZoneSibling && (_hoverZone! as DropZoneSibling).kind == 'after';

    return DragTarget<DocEntry>(
      onWillAcceptWithDetails: (details) => details.data.relPath != widget.entry.relPath,
      onMove: (details) {
        final next = _computeZone(details);
        if (dropZoneKey(next) != dropZoneKey(_hoverZone)) {
          setState(() => _hoverZone = next);
        }
      },
      onLeave: (_) {
        if (_hoverZone != null) setState(() => _hoverZone = null);
      },
      onAcceptWithDetails: (details) {
        final zone = _hoverZone ?? _computeZone(details);
        setState(() => _hoverZone = null);
        if (zone != null) {
          widget.onDrop(details.data, zone);
        }
      },
      builder: (context, _, _) => LongPressDraggable<DocEntry>(
        data: widget.entry,
        delay: const Duration(milliseconds: 300),
        hapticFeedbackOnStart: true,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: width,
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(12),
              blur: 16,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    widget.entry.isDir ? LucideIcons.folder : LucideIcons.fileText,
                    size: 16,
                    color: t.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: row),
        child: Container(
          decoration: BoxDecoration(
            color: isInside ? t.accentSoft : Colors.transparent,
            borderRadius: isInside ? BorderRadius.circular(10) : null,
            border: isInside
                ? Border.all(color: t.accent, width: 1.2)
                : Border(
                    top: isBefore ? BorderSide(color: t.accent, width: 2.5) : BorderSide.none,
                    bottom: isAfter ? BorderSide(color: t.accent, width: 2.5) : BorderSide.none,
                  ),
          ),
          child: row,
        ),
      ),
    );
  }
}

/// Compact directory/file row aligned with `anchor-pwa/src/tabs/KnowledgeTab.tsx`:
/// - Single grouped card container (no heavy per-row boxes)
/// - Left rotating chevron before accent folder icon
/// - Recursive file count badge on folders
/// - Aligned file indent (`indent + 20px`)
class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.name,
    this.subtitle,
    required this.isDir,
    this.hasChildren = false,
    this.isExpanded = false,
    this.isPdf = false,
    this.isHtml = false,
    this.isPinned = false,
    this.isConflict = false,
    this.fileCount,
    required this.depth,
    required this.onTap,
    required this.onMore,
  });

  final String name;
  final String? subtitle;
  final bool isDir;
  final bool hasChildren;
  final bool isExpanded;
  final bool isPdf;
  final bool isHtml;
  final bool isPinned;
  final bool isConflict;
  final int? fileCount;
  final int depth;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clampedDepth = depth > 6 ? 6 : depth;
    final leftPad = isDir ? (10.0 + clampedDepth * 13.0) : (30.0 + clampedDepth * 13.0);

    final IconData icon = isDir
        ? (isExpanded && hasChildren ? LucideIcons.folderOpen : LucideIcons.folder)
        : (isPdf
            ? LucideIcons.fileText
            : (isHtml ? LucideIcons.fileCode : LucideIcons.fileText));
    final Color iconColor = isDir
        ? t.accent.withValues(alpha: isExpanded ? 1.0 : 0.88)
        : (isPdf ? t.statusRed : (isHtml ? t.statusSky : t.text3));

    return PressableScale(
      onTap: onTap,
      pressedScale: 0.985,
      child: Padding(
        padding: EdgeInsets.fromLTRB(leftPad, 9, 4, 9),
        child: Row(
          children: [
            if (isDir) ...[
              AnimatedRotation(
                turns: isExpanded && hasChildren ? 0.25 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 15,
                  color: hasChildren ? t.text3 : Colors.transparent,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Icon(icon, size: 17, color: iconColor),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isConflict ? t.statusOrange : t.text1,
                      fontSize: 14,
                      fontWeight: isDir ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text3, fontSize: 11),
                    ),
                ],
              ),
            ),
            if (isPinned) ...[
              Icon(LucideIcons.star, size: 12, color: t.statusOrange),
              const SizedBox(width: 6),
            ],
            if (fileCount != null) ...[
              Text(
                '$fileCount',
                style: TextStyle(color: t.text3, fontSize: 11.5, fontWeight: FontWeight.w500),
              ),
              const SizedBox(width: 2),
            ],
            IconButton(
              icon: Icon(LucideIcons.ellipsisVertical, size: 15, color: t.text3),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: onMore,
            ),
          ],
        ),
      ),
    );
  }
}
