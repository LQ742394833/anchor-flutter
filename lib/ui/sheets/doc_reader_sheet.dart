import 'dart:typed_data';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/anchor_markdown.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfx/pdfx.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

class DocReaderPage extends ConsumerStatefulWidget {
  const DocReaderPage({super.key, required this.relPath});

  final String relPath;

  @override
  ConsumerState<DocReaderPage> createState() => _DocReaderPageState();
}

class _DocReaderPageState extends ConsumerState<DocReaderPage> {
  bool _loading = true;
  bool _editing = false;
  bool _showToc = false;
  String? _error;
  String _content = '';
  Uint8List? _pdfBytes;
  PdfControllerPinch? _pdfController;
  final TextEditingController _editorCtrl = TextEditingController();
  final ItemScrollController _scrollCtrl = ItemScrollController();

  bool get _isMd => isMarkdownDocPath(widget.relPath);
  bool get _isPdf => isPdfDocPath(widget.relPath);
  bool get _isHtml => isHtmlDocPath(widget.relPath);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _editorCtrl.dispose();
    _pdfController?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final notifier = ref.read(workbenchProvider.notifier);
      if (_isPdf) {
        final bytes = await notifier.loadDocBinary(widget.relPath);
        if (bytes == null) {
          setState(() {
            _loading = false;
            _error = AppLang.strings.t(
              'PDF 文件未缓存且无法从远端加载',
              'PDF is not cached and cannot be loaded from remote',
            );
          });
          return;
        }
        _pdfBytes = bytes;
        _pdfController = PdfControllerPinch(
          document: PdfDocument.openData(bytes),
        );
        setState(() => _loading = false);
      } else {
        final doc = await notifier.loadDocContent(widget.relPath);
        _content = doc?.content ?? '';
        _editorCtrl.text = _content;
        setState(() => _loading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _saveEdit() async {
    final text = _editorCtrl.text;
    await ref.read(workbenchProvider.notifier).saveDocContent(widget.relPath, text);
    if (mounted) {
      setState(() {
        _content = text;
        _editing = false;
      });
    }
  }

  String _stripHtmlSafe(String html) {
    return html
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final title = stripDocExtension(getBaseName(widget.relPath));

    final parsed = (!_loading && _error == null && !_isPdf && !_editing)
        ? buildAnchorMarkdownBlocks(
            source: _isHtml ? _stripHtmlSafe(_content) : _content,
            tokens: t,
            context: context,
            onCopyToast: (msg) => ref.read(workbenchProvider.notifier).showToast(msg),
            docRelPath: widget.relPath,
            strings: s,
            loadImageBytes: (p) => ref.read(workbenchProvider.notifier).loadAttachmentBytes(p),
            skinId: state.uiPrefs.skinId,
          )
        : const ParsedMarkdownResult(blocks: <Widget>[], toc: <MarkdownTocItem>[]);

    final charCount = _content.replaceAll(RegExp(r'\s+'), '').length;
    final readMins = (charCount / 400).ceil().clamp(1, 999);

    return Scaffold(
      backgroundColor: t.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // v1.9.7：标题与副标题横向居中（两侧按钮宽度不对称时不再偏左）
        centerTitle: true,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: AnchorSquareIconButton(
              icon: LucideIcons.chevronLeft,
              tooltip: s.t('返回', 'Back'),
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              _isPdf
                  ? widget.relPath
                  : s.t(
                      '${widget.relPath} · $charCount 字 · 约 $readMins 分钟',
                      '${widget.relPath} · $charCount chars · ~$readMins min read',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.text3, fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (!_loading && !_editing && !_isPdf && parsed.toc.isNotEmpty)
            IconButton(
              icon: Icon(LucideIcons.listTree, size: 18, color: _showToc ? t.accent : t.text2),
              tooltip: s.t('目录', 'TOC'),
              onPressed: () => setState(() => _showToc = !_showToc),
            ),
          if (_isMd && !_loading)
            _editing
                ? TextButton.icon(
                    onPressed: _saveEdit,
                    icon: Icon(LucideIcons.check, size: 16, color: t.accent),
                    label: Text(s.save, style: TextStyle(color: t.accent, fontWeight: FontWeight.w700)),
                  )
                : IconButton(
                    icon: Icon(LucideIcons.pencil, size: 18, color: t.text2),
                    tooltip: s.edit,
                    onPressed: () => setState(() {
                      _showToc = false;
                      _editing = true;
                    }),
                  ),
        ],
      ),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: t.accent),
                  const SizedBox(height: 12),
                  Text(s.kbLoading, style: TextStyle(color: t.text3, fontSize: 13)),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, style: TextStyle(color: t.statusRed, fontSize: 14)),
                  ),
                )
              : _isPdf && _pdfController != null && _pdfBytes != null
                  ? PdfViewPinch(controller: _pdfController!)
                  : _editing
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: TextField(
                            controller: _editorCtrl,
                            maxLines: null,
                            expands: true,
                            textAlignVertical: TextAlignVertical.top,
                            style: TextStyle(
                              color: t.text1,
                              fontSize: 14.5,
                              height: 1.6,
                              fontFamily: 'monospace',
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                            ),
                          ),
                        )
                      : Stack(
                          children: [
                            SelectionArea(
                              child: ScrollablePositionedList.builder(
                                itemScrollController: _scrollCtrl,
                                padding: const EdgeInsets.fromLTRB(18, 12, 18, 56),
                                itemCount: parsed.blocks.length,
                                itemBuilder: (_, i) => parsed.blocks[i],
                              ),
                            ),
                            if (_showToc && parsed.toc.isNotEmpty)
                              Positioned(
                                top: 10,
                                right: 12,
                                child: Container(
                                  width: 220,
                                  constraints: BoxConstraints(
                                    maxHeight: MediaQuery.of(context).size.height * 0.46,
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: t.hairline),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.2),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    itemCount: parsed.toc.length,
                                    itemBuilder: (_, idx) {
                                      final item = parsed.toc[idx];
                                      return InkWell(
                                        onTap: () {
                                          setState(() => _showToc = false);
                                          if (_scrollCtrl.isAttached) {
                                            _scrollCtrl.scrollTo(
                                              index: item.blockIndex,
                                              duration: const Duration(milliseconds: 280),
                                              curve: Curves.easeOutCubic,
                                            );
                                          }
                                        },
                                        child: Padding(
                                          padding: EdgeInsets.fromLTRB(
                                            12 + (item.level - 1) * 10.0,
                                            6,
                                            12,
                                            6,
                                          ),
                                          child: Text(
                                            item.text,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: item.level == 1 ? t.text1 : t.text2,
                                              fontSize: item.level == 1 ? 13 : 12,
                                              fontWeight: item.level == 1 ? FontWeight.w700 : FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
    );
  }
}
