import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/anchor_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class NoteEditorSheet extends ConsumerStatefulWidget {
  const NoteEditorSheet({super.key, this.initialNote});

  final Note? initialNote;

  @override
  ConsumerState<NoteEditorSheet> createState() => _NoteEditorSheetState();
}

class _NoteEditorSheetState extends ConsumerState<NoteEditorSheet> {
  late TextEditingController _textCtrl;
  late TextEditingController _tagsCtrl;
  bool _preview = false;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialNote?.text ?? '');
    _tagsCtrl = TextEditingController(text: widget.initialNote?.tags.join(' ') ?? '');
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  List<String> _parseTags() => _tagsCtrl.text
      .split(RegExp(r'[\s,，#]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .take(6)
      .toList();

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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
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
                widget.initialNote == null ? s.newNote : s.editNote,
                style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _preview = !_preview),
                child: Text(_preview ? s.source : s.preview, style: TextStyle(color: t.accent)),
              ),
              if (widget.initialNote != null)
                IconButton(
                  icon: Icon(LucideIcons.trash2, size: 18, color: t.statusRed),
                  onPressed: () async {
                    await ref.read(workbenchProvider.notifier).softDeleteNote(widget.initialNote!.id);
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
          const SizedBox(height: 10),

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
                  : AnchorMarkdownPreview(source: _textCtrl.text, baseFontSize: 14.5),
            )
          else
            TextField(
              controller: _textCtrl,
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
      ),
    );
  }
}
