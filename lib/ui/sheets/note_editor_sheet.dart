import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/anchor_markdown.dart';
import 'package:anchor_mobile/ui/widgets/attachment_thumbnails.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 随手记抽屉（只读预览态 + 编辑态一体）。
///
/// 交互约定（对齐 PWA 端 v1.9.6）：
/// - 已存在随手记（`initialNote != null`）默认进入**只读预览态**：正文走 [AnchorMarkdownPreview]
///   正式渲染，标签与图片附件只读展示，右上角「编辑」才进入编辑态；
/// - 新建随手记默认进入编辑态并自动聚焦正文；
/// - 编辑态保留原有「预览 / 源码」切换、标签输入与删除（带二次确认）。
class NoteEditorSheet extends ConsumerStatefulWidget {
  const NoteEditorSheet({super.key, this.initialNote});

  final Note? initialNote;

  @override
  ConsumerState<NoteEditorSheet> createState() => _NoteEditorSheetState();
}

class _NoteEditorSheetState extends ConsumerState<NoteEditorSheet> {
  static const int _maxTags = 6;
  static const List<String> _fallbackQuickTags = <String>['灵感', '工作', '复盘'];

  late TextEditingController _textCtrl;
  late TextEditingController _tagsCtrl;
  late FocusNode _textFocusNode;
  bool _preview = false;
  bool _hasBodyText = false;

  /// 是否处于编辑态：已有随手记默认只读预览，新建默认编辑
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialNote?.text ?? '');
    _tagsCtrl = TextEditingController(text: widget.initialNote?.tags.join(' ') ?? '');
    _textFocusNode = FocusNode();
    _hasBodyText = _textCtrl.text.trim().isNotEmpty;
    _textCtrl.addListener(_onEditorInputChanged);
    _tagsCtrl.addListener(_onTagsChanged);
    _editing = widget.initialNote == null;
  }

  @override
  void dispose() {
    _textCtrl.removeListener(_onEditorInputChanged);
    _tagsCtrl.removeListener(_onTagsChanged);
    _textCtrl.dispose();
    _tagsCtrl.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  void _onEditorInputChanged() {
    final nextHasText = _textCtrl.text.trim().isNotEmpty;
    if (nextHasText != _hasBodyText) {
      setState(() => _hasBodyText = nextHasText);
    }
  }

  void _onTagsChanged() {
    if (mounted) setState(() {});
  }

  List<String> _parseTags() => _tagsCtrl.text
      .split(RegExp(r'[\s,，#]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .take(_maxTags)
      .toList();

  /// 汇总已有活跃随手记常用标签（按频次降序），不足时补齐 #灵感 / #工作 / #复盘。
  List<String> _computeQuickTags(List<Note> allNotes) {
    final freq = <String, int>{};
    for (final note in allNotes) {
      if (!note.isActive) continue;
      for (final raw in note.tags) {
        final clean = raw.trim();
        if (clean.isEmpty) continue;
        freq[clean] = (freq[clean] ?? 0) + 1;
      }
    }
    final sorted = freq.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });
    final result = <String>[];
    for (final e in sorted) {
      if (!result.contains(e.key)) result.add(e.key);
      if (result.length >= 8) break;
    }
    for (final fb in _fallbackQuickTags) {
      if (result.length >= 8) break;
      if (!result.contains(fb)) result.add(fb);
    }
    return result;
  }

  /// 轻点快捷 `#标签`：在光标处插入 `#标签 ` 到正文，并同步补入标签栏（去重且不超 6 个）。
  void _insertQuickTag(String tag) {
    HapticTap.tap();
    final token = '#$tag';
    final current = _textCtrl.text;
    final sel = _textCtrl.selection;
    final start = (sel.isValid && sel.start >= 0 && sel.start <= current.length)
        ? sel.start
        : current.length;
    final end = (sel.isValid && sel.end >= start && sel.end <= current.length)
        ? sel.end
        : start;

    final before = current.substring(0, start);
    final after = current.substring(end);
    final needLeadSpace = before.isNotEmpty && !RegExp(r'[\s\n]$').hasMatch(before);
    final needTailSpace = after.isEmpty || !RegExp(r'^[\s\n]').hasMatch(after);
    final insertStr = '${needLeadSpace ? ' ' : ''}$token${needTailSpace ? ' ' : ''}';
    final nextText = '$before$insertStr$after';
    final nextCursor = before.length + insertStr.length;

    _textCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextCursor),
    );

    final curTags = _parseTags();
    if (!curTags.contains(tag) && curTags.length < _maxTags) {
      _tagsCtrl.text = [...curTags, tag].join(' ');
    }

    setState(() {
      _hasBodyText = nextText.trim().isNotEmpty;
      if (_preview) _preview = false;
    });
    _textFocusNode.requestFocus();
  }

  Future<void> _save() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    await ref.read(workbenchProvider.notifier).saveNote(
          id: widget.initialNote?.id,
          text: _textCtrl.text,
          tags: _parseTags(),
        );
    if (mounted) Navigator.of(context).pop();
  }

  /// 删除随手记：先弹二次确认再软删除（与 PWA 端 ConfirmDialog 一致）。
  Future<void> _confirmDelete(AnchorStrings s) async {
    final note = widget.initialNote;
    if (note == null) return;
    final ok = await showAnchorConfirm(
      context: context,
      title: s.deleteNoteConfirmTitle,
      message: s.deleteNoteConfirmMsg,
      confirmLabel: s.delete,
      cancelLabel: s.cancel,
      destructive: true,
    );
    if (!ok) return;
    await ref.read(workbenchProvider.notifier).softDeleteNote(note.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
            title: widget.initialNote == null
                ? s.newNote
                : _editing
                    ? s.editNote
                    : s.noteDetail,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_editing)
                  TextButton(
                    onPressed: () => setState(() => _preview = !_preview),
                    child: Text(_preview ? s.source : s.preview, style: TextStyle(color: t.accent)),
                  ),
                // 删除入口只在编辑态出现（对齐 PWA `NoteEditorDrawer`）
                if (widget.initialNote != null && _editing)
                  IconButton(
                    icon: Icon(LucideIcons.trash2, size: 18, color: t.statusRed),
                    tooltip: s.delete,
                    onPressed: () => _confirmDelete(s),
                  ),
                if (!_editing)
                  // 编辑入口：v1.9.8 起纯图标（36×36 立体方形，与关闭按钮同规格）。
                  // 对齐 PWA `.m-iconbtn` 中立态：卡片渐变底 + `--text-2` 图标，不用强调色块。
                  AnchorSquareIconButton(
                    icon: LucideIcons.pencil,
                    tooltip: s.edit,
                    iconSize: 18,
                    onTap: () {
                      HapticTap.tap();
                      setState(() => _editing = true);
                    },
                  )
                else
                  AnimatedOpacity(
                    opacity: _hasBodyText ? 1.0 : 0.42,
                    duration: const Duration(milliseconds: 160),
                    child: FilledButton(
                      key: const ValueKey<String>('note_editor_save_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: t.accent,
                        foregroundColor: t.accentInk,
                        disabledBackgroundColor: t.accent,
                        disabledForegroundColor: t.accentInk,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _hasBodyText ? _save : null,
                      child: Text(s.save),
                    ),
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

          if (!_editing)
            _NotePreview(note: widget.initialNote!, strings: s)
          else ...[
          // 快捷 #标签横向滚动点选条（汇总活跃随手记常用标签，不足补齐 #灵感 / #工作 / #复盘）
          Builder(
            builder: (context) {
              final quickTags = _computeQuickTags(state.workspace.notes);
              final activeTags = _parseTags();
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  height: 32,
                  child: ListView.separated(
                    key: const ValueKey<String>('note_quick_tags_bar'),
                    scrollDirection: Axis.horizontal,
                    itemCount: quickTags.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final tag = quickTags[i];
                      final active = activeTags.contains(tag) ||
                          _textCtrl.text.contains('#$tag');
                      return PressableScale(
                        pressedScale: 0.94,
                        haptics: false,
                        onTap: () => _insertQuickTag(tag),
                        child: Container(
                          key: ValueKey<String>('note_quick_tag_$tag'),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: active ? t.accentSoft : t.bgSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: active ? t.accent.withValues(alpha: 0.55) : t.hairline,
                              width: 0.8,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '#$tag',
                            style: TextStyle(
                              color: active ? t.accent : t.text2,
                              fontSize: 12,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          if (_preview)
            Container(
              constraints: const BoxConstraints(minHeight: 160),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.bgCardSolid,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.hairline),
              ),
              child: _textCtrl.text.isEmpty
                  ? Text(s.noteTextHint, style: TextStyle(color: t.text4, fontSize: 14))
                  : AnchorMarkdownPreview(source: _textCtrl.text, baseFontSize: 14.5, strings: s),
            )
          else
            TextField(
              controller: _textCtrl,
              focusNode: _textFocusNode,
              autofocus: widget.initialNote == null,
              minLines: 6,
              maxLines: 12,
              style: TextStyle(color: t.text1, fontSize: 14.5, height: 1.55),
              decoration: InputDecoration(hintText: s.noteTextHint),
            ),

          const SizedBox(height: 12),
          TextField(
            controller: _tagsCtrl,
            style: TextStyle(color: t.text1, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: s.noteTagsHint,
              prefixIcon: Icon(LucideIcons.tag, size: 16, color: t.text3),
            ),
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

/// 随手记只读预览态（默认视图）：
/// - 正文用统一的 [AnchorMarkdownPreview] 渲染（与知识库阅读一致）；
/// - 标签与图片附件只读展示，不出现输入框与软键盘；
/// - 空正文给出占位提示，引导通过右上角「编辑」补充。
class _NotePreview extends ConsumerWidget {
  const _NotePreview({required this.note, required this.strings});

  final Note note;
  final AnchorStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final s = strings;
    final text = note.text.trim();
    final imageAttachments = note.attachments.where((a) => a.kind == 'image').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 140),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: t.bgSubtle,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.hairlineSoft),
          ),
          child: text.isEmpty
              ? Text(s.noteEmptyBody, style: TextStyle(color: t.text3, fontSize: 14, height: 1.6))
              : AnchorMarkdownPreview(source: text, baseFontSize: 15, strings: s),
        ),
        if (note.tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: note.tags
                .map(
                  (tag) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.accentSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '#$tag',
                      style: TextStyle(color: t.accent, fontSize: 11.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
        if (imageAttachments.isNotEmpty) ...[
          const SizedBox(height: 12),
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
