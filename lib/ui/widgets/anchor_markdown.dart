import 'dart:convert';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/markdown_image.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// 图片字节加载回调：入参为仓库内相对路径（`attachments/xxx.png` 或 `docs/` 下的相对路径），
/// 返回图片二进制；返回 `null` 表示未命中缓存或远端不可用。
typedef DocImageBytesLoader = Future<Uint8List?> Function(String assetPath);

class MarkdownTocItem {
  const MarkdownTocItem({
    required this.level,
    required this.text,
    required this.blockIndex,
  });

  final int level;
  final String text;
  final int blockIndex;
}

class ParsedMarkdownResult {
  const ParsedMarkdownResult({
    required this.blocks,
    required this.toc,
  });

  final List<Widget> blocks;
  final List<MarkdownTocItem> toc;
}

/// 渲染共享上下文：把令牌、字号、诗境标识、附件加载器等一次性打包，
/// 避免所有内部渲染函数逐层透传十余个参数。
class _MdCtx {
  _MdCtx({
    required this.tokens,
    required this.baseFontSize,
    required this.skinId,
    this.docRelPath,
    this.loadImageBytes,
    this.onCopyToast,
    this.strings = const AnchorStrings('zh'),
  });

  final AnchorTokens tokens;
  final double baseFontSize;
  final String skinId;
  final String? docRelPath;
  final DocImageBytesLoader? loadImageBytes;
  final void Function(String msg)? onCopyToast;

  /// 双语字典（v1.9.6）：callout 标签、代码块「复制」等局部文案走它
  final AnchorStrings strings;

  /// 代码块「已复制」提示文案（按当前语言）
  String get copyCodeToast => strings.t('已复制代码', 'Code copied');

  /// 纯印诗境：正文与代码块一律零底色填充（对齐 PC v1.8.2）
  bool get isPurePrint => skinId == 'pure-print';

  /// 按画布亮度推断深/浅色，用于行内代码墨底透明度分档
  bool get isDark => tokens.canvas.computeLuminance() < 0.5;

  /// 行内代码中性墨底：浅色 6.5%，深色 11%，纯印透明（对齐 PC `.m-md-prose :not(pre) > code`）
  Color get inlineCodeBg {
    if (isPurePrint) return Colors.transparent;
    return tokens.text1.withValues(alpha: isDark ? 0.11 : 0.065);
  }

  /// 行内代码前景色：纯印强制纯黑，其余沿用正文墨色（避免与链接强调色撞色）
  Color get inlineCodeFg => isPurePrint ? const Color(0xFF000000) : tokens.text1;
}

/// 把 Markdown 与安全 HTML 排版块解析为 Flutter Widget 列表（对齐 `anchor-pwa/src/styles/mobile.css` 的 `.m-md-prose`）：
/// - 行级预扫描：围栏代码块整体透传、HTML 注释块静默跳过、块级 HTML 标题/段落/容器/独立图片走安全解析；
/// - 其余内容归一 Markdown 图片语法（括号/尖括号/嵌套 alt 容错）后交 `package:markdown` 解析；
/// - 标题 h1–h3 与块级 HTML `<h1~h6>` 统一进 TOC，`blockIndex` 对应 `blocks` 下标；
/// - 图片走 `attachments/` blob 缓存 + `Image.memory`，SVG/AVIF 等非原生可解码格式降级为标签卡片。
ParsedMarkdownResult buildAnchorMarkdownBlocks({
  required String source,
  required AnchorTokens tokens,
  required BuildContext context,
  void Function(String msg)? onCopyToast,
  double baseFontSize = 15.5,
  String? docRelPath,
  DocImageBytesLoader? loadImageBytes,
  String? skinId,
  AnchorStrings? strings,
}) {
  final ctx = _MdCtx(
    tokens: tokens,
    baseFontSize: baseFontSize,
    skinId: skinId ?? '',
    docRelPath: docRelPath,
    loadImageBytes: loadImageBytes,
    onCopyToast: onCopyToast,
    strings: strings ?? const AnchorStrings('zh'),
  );

  final blocks = <Widget>[];
  final toc = <MarkdownTocItem>[];

  /// 递归处理一组行（容器块 `<div>` / `<center>` 体会复用本函数，保证 `blockIndex` 与实际块下标一致）
  void processLines(List<String> lines, HtmlAlign? inheritedAlign) {
    final pending = <String>[];

    /// 把缓存的行归一图片语法后交 `package:markdown` 解析并追加 widget
    void flushPending() {
      if (pending.isEmpty) return;
      final chunk = normalizeMarkdownImagesForParser(pending.join('\n'));
      pending.clear();
      final doc = md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      );
      final nodes = doc.parseLines(chunk.split('\n'));
      for (final node in nodes) {
        final widget = _renderBlock(
          node: node,
          ctx: ctx,
          onHeading: (level, text) {
            if (level <= 3) {
              toc.add(MarkdownTocItem(level: level, text: text, blockIndex: blocks.length));
            }
          },
        );
        if (widget != null) blocks.add(widget);
      }
    }

    void pushAligned(Widget widget, HtmlAlign? align) {
      blocks.add(_applyAlign(widget, align));
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];

      // 1. 围栏代码块：整块原样进缓存，交 markdown 解析器处理（避免块内 HTML 被误判）
      final fenceOpen = RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').firstMatch(line);
      if (fenceOpen != null) {
        final marker = fenceOpen.group(1)!;
        final ch = marker[0] == '`' ? '`' : '~';
        final closeRe = RegExp('^[ ]{0,3}$ch{${marker.length},}[ \\t]*\$');
        pending.add(line);
        i += 1;
        while (i < lines.length) {
          pending.add(lines[i]);
          final closed = closeRe.hasMatch(lines[i]);
          i += 1;
          if (closed) break;
        }
        continue;
      }

      // 2. HTML 注释块：整块静默丢弃
      final commentEnd = matchHtmlCommentBlockEnd(lines, i);
      if (commentEnd >= 0) {
        i = commentEnd + 1;
        continue;
      }

      // 3. 块级 HTML 标题 <h1~h6 align="...">...</h1~h6>
      final htmlHeading = matchHtmlBlockHeading(lines, i);
      if (htmlHeading != null) {
        flushPending();
        final headingAlign = htmlHeading.align ?? inheritedAlign;
        if (htmlHeading.plainText.isNotEmpty) {
          if (htmlHeading.level <= 3) {
            toc.add(MarkdownTocItem(level: htmlHeading.level, text: htmlHeading.plainText, blockIndex: blocks.length));
          }
          final spans = _inlineSpansFromRaw(
            htmlHeading.innerRaw,
            ctx,
            baseFontSize * _headingScale(htmlHeading.level),
            collapseNewlines: true,
          );
          pushAligned(_buildHeadingWidget(level: htmlHeading.level, spans: spans, ctx: ctx, align: headingAlign), headingAlign);
        }
        i = htmlHeading.endIdx + 1;
        continue;
      }

      // 4. 独立 HTML <img>/<picture> 块
      final htmlImage = matchStandaloneHtmlImageBlock(lines, i);
      if (htmlImage != null) {
        flushPending();
        pushAligned(
          _DocImage(img: htmlImage.img, ctx: ctx, fallbackAlign: inheritedAlign, blockLevel: true),
          inheritedAlign,
        );
        i = htmlImage.endIdx + 1;
        continue;
      }

      // 5. 块级 HTML 段落 <p align="...">...</p>
      final htmlPara = matchHtmlParagraphBlock(lines, i);
      if (htmlPara != null) {
        flushPending();
        final paraAlign = htmlPara.align ?? inheritedAlign;
        final widget = _buildHtmlParagraph(innerRaw: htmlPara.innerRaw, align: paraAlign, ctx: ctx);
        if (widget != null) pushAligned(widget, paraAlign);
        i = htmlPara.endIdx + 1;
        continue;
      }

      // 6. 块级 HTML 容器 <div align="...">...</div> 与 <center>...</center>
      final htmlContainer = matchHtmlContainerBlock(lines, i);
      if (htmlContainer != null) {
        flushPending();
        processLines(htmlContainer.bodyLines, htmlContainer.align ?? inheritedAlign);
        i = htmlContainer.endIdx + 1;
        continue;
      }

      pending.add(line);
      i += 1;
    }

    flushPending();
  }

  final normalized = _stripFrontmatter(source).replaceAll('\r\n', '\n');
  final lines = normalized.split('\n');
  // 前置空行不含块，但为保持与 PWA 一致的段落切分直接整体处理
  processLines(lines, null);

  return ParsedMarkdownResult(blocks: blocks, toc: toc);
}

/// 各级标题相对正文的字号缩放（对齐 PC v1.8.2：1.45 / 1.22 / 1.08 / 1.05 / 1.0 / 0.94）
double _headingScale(int level) => switch (level) {
      1 => 1.45,
      2 => 1.22,
      3 => 1.08,
      4 => 1.05,
      5 => 1.0,
      _ => 0.94,
    };

String _stripFrontmatter(String raw) {
  final m = RegExp(r'^---\r?\n[\s\S]*?\r?\n---\r?\n?').firstMatch(raw);
  if (m != null) return raw.substring(m.end);
  return raw;
}

/// 容器/段落对齐包裹：以 `Column` 主轴对齐承载横向对齐语义
Widget _applyAlign(Widget child, HtmlAlign? align) {
  if (align == null) return child;
  final cross = switch (align) {
    HtmlAlign.left => CrossAxisAlignment.start,
    HtmlAlign.center => CrossAxisAlignment.center,
    HtmlAlign.right => CrossAxisAlignment.end,
  };
  return Column(crossAxisAlignment: cross, children: <Widget>[child]);
}

TextAlign _textAlignOf(HtmlAlign? align) => switch (align) {
      HtmlAlign.center => TextAlign.center,
      HtmlAlign.right => TextAlign.right,
      _ => TextAlign.left,
    };

WrapAlignment _wrapAlignOf(HtmlAlign? align) => switch (align) {
      HtmlAlign.center => WrapAlignment.center,
      HtmlAlign.right => WrapAlignment.end,
      _ => WrapAlignment.start,
    };

/// 块级标题 widget（Markdown `#` 标题与 HTML `<h1~h6>` 共用）
Widget _buildHeadingWidget({
  required int level,
  required List<InlineSpan> spans,
  required _MdCtx ctx,
  HtmlAlign? align,
}) {
  final t = ctx.tokens;
  final fs = ctx.baseFontSize;
  final (double scale, FontWeight weight, Color color, bool hasBorder, double topPad) = switch (level) {
    1 => (1.45, FontWeight.w700, t.text1, true, 14.0),
    2 => (1.22, FontWeight.w700, t.text1, true, 18.0),
    3 => (1.08, FontWeight.w600, t.text1, false, 14.0),
    4 => (1.05, FontWeight.w600, t.text1, false, 11.0),
    5 => (1.0, FontWeight.w600, t.text2, false, 10.0),
    _ => (0.94, FontWeight.w600, t.text2, false, 9.0),
  };
  final fontSize = fs * scale;
  return Container(
    margin: EdgeInsets.only(top: topPad, bottom: 7),
    padding: EdgeInsets.only(bottom: hasBorder ? 6 : 0),
    decoration: hasBorder
        ? BoxDecoration(
            border: Border(
              bottom: BorderSide(color: t.line, width: 0.7),
            ),
          )
        : null,
    child: Text.rich(
      TextSpan(
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1.32,
          letterSpacing: level == 6 ? 0.04 * fontSize : null,
        ),
        children: spans,
      ),
      textAlign: _textAlignOf(align),
    ),
  );
}

Widget? _renderBlock({
  required md.Node node,
  required _MdCtx ctx,
  required void Function(int level, String text) onHeading,
}) {
  final t = ctx.tokens;
  final baseFontSize = ctx.baseFontSize;

  if (node is md.Text) {
    final txt = node.text.trim();
    if (txt.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text.rich(
        TextSpan(
          style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.75),
          children: _spansFromRawText(node.text, ctx, baseFontSize),
        ),
      ),
    );
  }
  if (node is! md.Element) return null;

  switch (node.tag) {
    case 'h1':
    case 'h2':
    case 'h3':
    case 'h4':
    case 'h5':
    case 'h6':
      final level = int.parse(node.tag.substring(1));
      final plainText = node.textContent.trim();
      onHeading(level, plainText);
      final spans = _buildInlineSpans(node.children ?? const [], ctx, baseFontSize * _headingScale(level));
      return _buildHeadingWidget(level: level, spans: spans, ctx: ctx);

    case 'p':
      final children = node.children ?? const <md.Node>[];
      final meaningful = children.where((c) => !(c is md.Text && c.text.trim().isEmpty)).toList();
      // 单图段落升级为块级图片（对齐 PC 独立图片居中/对齐渲染）
      if (meaningful.length == 1 && meaningful.first is md.Element && (meaningful.first as md.Element).tag == 'img') {
        return _docImageFromMd(meaningful.first as md.Element, ctx);
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text.rich(
          TextSpan(
            style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.75),
            children: _buildInlineSpans(children, ctx, baseFontSize),
          ),
        ),
      );

    case 'hr':
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 14),
        height: 1,
        color: t.hairline,
      );

    case 'pre':
      String codeText = node.textContent;
      String lang = '';
      if (node.children != null && node.children!.isNotEmpty) {
        final first = node.children!.first;
        if (first is md.Element && first.tag == 'code') {
          codeText = first.textContent;
          final cls = first.attributes['class'] ?? '';
          if (cls.startsWith('language-')) {
            lang = cls.substring('language-'.length);
          }
        }
      }
      return _CodeCard(
        code: codeText.trimRight(),
        lang: lang,
        tokens: t,
        flat: ctx.isPurePrint,
        onCopyToast: ctx.onCopyToast,
        copyText: ctx.strings.t('复制', 'Copy'),
        copyToastText: ctx.copyCodeToast,
      );

    case 'blockquote':
      return _renderBlockquoteOrCallout(node, ctx);

    case 'ul':
    case 'ol':
      return _renderList(
        node: node,
        ordered: node.tag == 'ol',
        ctx: ctx,
        depth: 0,
      );

    case 'table':
      return _renderTable(node, ctx);

    default:
      final txt = node.textContent.trim();
      if (txt.isEmpty) return null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(txt, style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.7)),
      );
  }
}

/// Markdown `img` 元素 → 块级 `_DocImage`
Widget _docImageFromMd(md.Element el, _MdCtx ctx) {
  final rawSrc = el.attributes['src'] ?? '';
  final alt = el.attributes['alt'] ?? '';
  final spec = parseMarkdownImageSpec(rawSrc);
  return _DocImage(
    img: SafeHtmlImg(src: spec.src, alt: alt, spec: spec),
    ctx: ctx,
    blockLevel: true,
  );
}

/// 块级 HTML 段落：支持纯文本（含行内 HTML 标签与 Markdown 行内语法）与图文混排
Widget? _buildHtmlParagraph({
  required String innerRaw,
  required HtmlAlign? align,
  required _MdCtx ctx,
}) {
  final t = ctx.tokens;
  final parts = splitInlineBodyParts(innerRaw);
  final hasImage = parts.any((p) => p.image != null);
  if (!hasImage) {
    final spans = _inlineSpansFromRaw(innerRaw, ctx, ctx.baseFontSize, collapseNewlines: true);
    if (spans.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text.rich(
        TextSpan(
          style: TextStyle(color: t.text1, fontSize: ctx.baseFontSize, height: 1.75),
          children: spans,
        ),
        textAlign: _textAlignOf(align),
      ),
    );
  }

  final items = <Widget>[];
  for (final part in parts) {
    if (part.image != null) {
      items.add(_DocImage(
        img: part.image!,
        ctx: ctx,
        fallbackAlign: align,
        compact: parts.length > 1,
      ));
      continue;
    }
    // HTML 段落内部换行按 HTML 规范折叠为空格（对齐 PWA `collapseNewlines: true`）
    final textRaw = (part.text ?? '').replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    if (textRaw.isEmpty) continue;
    items.add(Text.rich(
      TextSpan(
        style: TextStyle(color: t.text1, fontSize: ctx.baseFontSize, height: 1.75),
        children: _inlineSpansFromRaw(textRaw, ctx, ctx.baseFontSize),
      ),
    ));
  }
  if (items.isEmpty) return null;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: _wrapAlignOf(align),
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: items,
    ),
  );
}

Widget _renderBlockquoteOrCallout(md.Element node, _MdCtx ctx) {
  final t = ctx.tokens;
  final baseFontSize = ctx.baseFontSize;
  final rawText = node.textContent.trim();
  final calloutRe = RegExp(r'^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*', caseSensitive: false);
  final match = calloutRe.firstMatch(rawText);

  if (match != null) {
    final kind = match.group(1)!.toUpperCase();
    final body = rawText.substring(match.end).trim();
    // Callout 语义色统一走 `--md-callout-*` 令牌（对齐 PC v1.8.2）；纯印底色透明
    final (Color accent, IconData icon, String label) = switch (kind) {
      'TIP' => (t.mdCalloutTip, LucideIcons.lightbulb, ctx.strings.t('提示 · TIP', 'Tip')),
      'IMPORTANT' => (
          t.mdCalloutImportant,
          LucideIcons.messageSquareWarning,
          ctx.strings.t('重要 · IMPORTANT', 'Important')
        ),
      'WARNING' => (
          t.mdCalloutWarning,
          LucideIcons.triangleAlert,
          ctx.strings.t('注意 · WARNING', 'Warning')
        ),
      'CAUTION' => (
          t.mdCalloutCaution,
          LucideIcons.octagonAlert,
          ctx.strings.t('警告 · CAUTION', 'Caution')
        ),
      _ => (t.mdCalloutNote, LucideIcons.info, ctx.strings.t('说明 · NOTE', 'Note')),
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 9),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: ctx.isPurePrint ? Colors.transparent : accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(color: accent, width: 3.2),
          top: BorderSide(color: t.hairlineSoft, width: 0.5),
          right: BorderSide(color: t.hairlineSoft, width: 0.5),
          bottom: BorderSide(color: t.hairlineSoft, width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: accent, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(body, style: TextStyle(color: t.text2, fontSize: baseFontSize - 0.5, height: 1.65)),
          ],
        ],
      ),
    );
  }

  final innerWidgets = <Widget>[];
  for (final child in node.children ?? const <md.Node>[]) {
    final w = _renderBlock(
      node: child,
      ctx: ctx,
      onHeading: (_, _) {},
    );
    if (w != null) innerWidgets.add(w);
  }

  return Container(
    margin: const EdgeInsets.symmetric(vertical: 9),
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
    decoration: BoxDecoration(
      color: ctx.isPurePrint ? Colors.transparent : t.accent.withValues(alpha: 0.07),
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
      border: Border(left: BorderSide(color: t.accent, width: 3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: innerWidgets.isNotEmpty
          ? innerWidgets
          : [Text(rawText, style: TextStyle(color: t.text2, fontSize: baseFontSize - 0.5, height: 1.65))],
    ),
  );
}

Widget _renderList({
  required md.Element node,
  required bool ordered,
  required _MdCtx ctx,
  required int depth,
}) {
  final t = ctx.tokens;
  final baseFontSize = ctx.baseFontSize;
  final items = (node.children ?? const <md.Node>[])
      .whereType<md.Element>()
      .where((e) => e.tag == 'li')
      .toList();

  return Padding(
    padding: EdgeInsets.only(left: depth == 0 ? 4 : 18, top: 3, bottom: 3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(items.length, (idx) {
        final li = items[idx];
        final children = li.children ?? const <md.Node>[];

        // Check if GFM task list item (`<input type="checkbox">` or `[ ] ` / `[x] `)
        bool? taskChecked;
        final inlineNodes = <md.Node>[];
        final nestedLists = <md.Element>[];

        for (final c in children) {
          if (c is md.Element && (c.tag == 'ul' || c.tag == 'ol')) {
            nestedLists.add(c);
          } else if (c is md.Element && c.tag == 'input' && c.attributes['type'] == 'checkbox') {
            taskChecked = c.attributes.containsKey('checked');
          } else if (c is md.Element && c.tag == 'p') {
            inlineNodes.addAll(c.children ?? const <md.Node>[]);
          } else {
            inlineNodes.add(c);
          }
        }

        // Also handle plain `[ ] ` / `[x] ` prefix if markdown parser kept it as text
        if (taskChecked == null && inlineNodes.isNotEmpty && inlineNodes.first is md.Text) {
          final firstText = (inlineNodes.first as md.Text).text;
          if (firstText.startsWith('[ ] ')) {
            taskChecked = false;
            inlineNodes[0] = md.Text(firstText.substring(4));
          } else if (firstText.startsWith('[x] ') || firstText.startsWith('[X] ')) {
            taskChecked = true;
            inlineNodes[0] = md.Text(firstText.substring(4));
          }
        }

        final Widget marker = taskChecked != null
            ? Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: taskChecked ? t.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(4.5),
                    border: Border.all(
                      color: taskChecked ? t.accent : t.text3,
                      width: 1.5,
                    ),
                  ),
                  child: taskChecked ? Icon(LucideIcons.check, size: 11, color: t.accentInk) : null,
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(top: 1, right: 8),
                child: Text(
                  ordered ? '${idx + 1}.' : '•',
                  style: TextStyle(
                    color: t.text3,
                    fontSize: baseFontSize,
                    fontWeight: FontWeight.w600,
                    height: 1.65,
                  ),
                ),
              );

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  marker,
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(
                          color: taskChecked == true ? t.text3 : t.text1,
                          fontSize: baseFontSize,
                          height: 1.68,
                          decoration: taskChecked == true ? TextDecoration.lineThrough : null,
                        ),
                        children: _buildInlineSpans(inlineNodes, ctx, baseFontSize),
                      ),
                    ),
                  ),
                ],
              ),
              ...nestedLists.map((nl) => _renderList(
                    node: nl,
                    ordered: nl.tag == 'ol',
                    ctx: ctx,
                    depth: depth + 1,
                  )),
            ],
          ),
        );
      }),
    ),
  );
}

Widget _renderTable(md.Element table, _MdCtx ctx) {
  final t = ctx.tokens;
  final baseFontSize = ctx.baseFontSize;
  final headerRows = <List<md.Element>>[];
  final bodyRows = <List<md.Element>>[];

  for (final sec in (table.children ?? const <md.Node>[]).whereType<md.Element>()) {
    for (final tr in (sec.children ?? const <md.Node>[]).whereType<md.Element>()) {
      if (tr.tag != 'tr') continue;
      final cells = (tr.children ?? const <md.Node>[])
          .whereType<md.Element>()
          .where((c) => c.tag == 'th' || c.tag == 'td')
          .toList();
      if (sec.tag == 'thead') {
        headerRows.add(cells);
      } else {
        bodyRows.add(cells);
      }
    }
  }

  final allRows = [...headerRows, ...bodyRows];
  if (allRows.isEmpty) return const SizedBox.shrink();

  return Container(
    margin: const EdgeInsets.symmetric(vertical: 10),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: t.line, width: 0.6),
        children: [
          for (final row in headerRows)
            TableRow(
              decoration: BoxDecoration(color: t.hover),
              children: row
                  .map((cell) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              color: t.text2,
                              fontSize: baseFontSize - 2.5,
                              fontWeight: FontWeight.w600,
                            ),
                            children: _buildInlineSpans(cell.children ?? const [], ctx, baseFontSize - 2.5),
                          ),
                        ),
                      ))
                  .toList(),
            ),
          for (var i = 0; i < bodyRows.length; i++)
            TableRow(
              decoration: i.isOdd ? BoxDecoration(color: t.bgSubtle.withValues(alpha: 0.4)) : null,
              children: bodyRows[i]
                  .map((cell) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(color: t.text1, fontSize: baseFontSize - 2, height: 1.5),
                            children: _buildInlineSpans(cell.children ?? const [], ctx, baseFontSize - 2),
                          ),
                        ),
                      ))
                  .toList(),
            ),
        ],
      ),
    ),
  );
}

/// 行内 HTML/Markdown 混合片段 → TextSpan 列表。
/// 先按图片标签切分（图片走 WidgetSpan），文本段再按安全行内标签切分并解析 Markdown 行内语法。
List<InlineSpan> _inlineSpansFromRaw(
  String raw,
  _MdCtx ctx,
  double fontSize, {
  bool collapseNewlines = false,
}) {
  final spans = <InlineSpan>[];
  for (final part in splitInlineBodyParts(raw)) {
    if (part.image != null) {
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _DocImage(img: part.image!, ctx: ctx, compact: true),
      ));
      continue;
    }
    var text = part.text ?? '';
    if (collapseNewlines) text = text.replaceAll(RegExp(r'\s*\n\s*'), ' ');
    if (text.isEmpty) continue;
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parseInline(decodeBasicHtmlEntities(text));
    spans.addAll(_buildInlineSpans(nodes, ctx, fontSize));
  }
  return spans;
}

/// 纯文本（markdown 文本节点）中的安全行内标签与 `<img>` → TextSpan 列表。
/// 注意：本函数不再回调 Markdown 解析，避免与 `_inlineSpansFromRaw` 形成递归。
List<InlineSpan> _spansFromRawText(String raw, _MdCtx ctx, double fontSize) {
  final spans = <InlineSpan>[];
  for (final part in splitInlineBodyParts(raw)) {
    if (part.image != null) {
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _DocImage(img: part.image!, ctx: ctx, compact: true),
      ));
      continue;
    }
    final text = part.text ?? '';
    if (text.isEmpty) continue;
    for (final seg in splitInlineHtmlTags(text)) {
      if (seg.lineBreak) {
        spans.add(const TextSpan(text: '\n'));
        continue;
      }
      if (seg.text.isEmpty) continue;
      final style = _segmentStyle(seg, ctx, fontSize);
      spans.add(TextSpan(style: style, text: seg.text));
    }
  }
  return spans;
}

/// 行内 HTML 安全标签对应的 TextStyle
TextStyle? _segmentStyle(InlineHtmlSegment seg, _MdCtx ctx, double fontSize) {
  final t = ctx.tokens;
  TextStyle style = const TextStyle();
  var hasStyle = false;

  if (seg.bold) {
    style = style.copyWith(fontWeight: FontWeight.w700, color: t.mdStrong);
    hasStyle = true;
  }
  if (seg.italic) {
    // 中文着重号：与 Markdown `em` 一致，改为点状下划线而非斜体
    style = style.copyWith(
      fontStyle: FontStyle.normal,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
    );
    hasStyle = true;
  }
  if (seg.underline) {
    style = style.copyWith(decoration: TextDecoration.underline);
    hasStyle = true;
  }
  if (seg.mark) {
    if (ctx.isPurePrint) {
      style = style.copyWith(
        decoration: TextDecoration.underline,
        decorationStyle: TextDecorationStyle.dashed,
        decorationThickness: 1.5,
      );
    } else {
      style = style.copyWith(backgroundColor: t.mdMarkBg);
    }
    hasStyle = true;
  }
  if (seg.sup || seg.sub) {
    final size = fontSize * 0.75;
    style = style.copyWith(
      fontSize: size,
      height: 1.0,
    );
    hasStyle = true;
  }
  if (seg.kbd) {
    style = style.copyWith(
      fontFamily: 'monospace',
      fontSize: fontSize * 0.86,
      backgroundColor: ctx.inlineCodeBg,
      color: ctx.inlineCodeFg,
    );
    hasStyle = true;
  }
  return hasStyle ? style : null;
}

List<InlineSpan> _buildInlineSpans(
  List<md.Node> nodes,
  _MdCtx ctx,
  double fontSize,
) {
  final t = ctx.tokens;
  final spans = <InlineSpan>[];
  for (final n in nodes) {
    if (n is md.Text) {
      spans.addAll(_spansFromRawText(n.text, ctx, fontSize));
      continue;
    }
    if (n is! md.Element) continue;
    switch (n.tag) {
      case 'strong':
        spans.add(TextSpan(
          style: TextStyle(fontWeight: FontWeight.w700, color: ctx.tokens.mdStrong),
          children: _buildInlineSpans(n.children ?? const [], ctx, fontSize),
        ));
        break;
      case 'em':
        // 中文着重号：PC v1.8.2 起 `-webkit-text-emphasis: filled dot`，移动端用点状下划线等价表达
        spans.add(TextSpan(
          style: const TextStyle(
            fontStyle: FontStyle.normal,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.dotted,
          ),
          children: _buildInlineSpans(n.children ?? const [], ctx, fontSize),
        ));
        break;
      case 'del':
        spans.add(TextSpan(
          style: TextStyle(decoration: TextDecoration.lineThrough, color: t.text3),
          children: _buildInlineSpans(n.children ?? const [], ctx, fontSize),
        ));
        break;
      case 'code':
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: ctx.inlineCodeBg,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              n.textContent,
              style: TextStyle(
                color: ctx.inlineCodeFg,
                fontSize: fontSize * 0.86,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ));
        break;
      case 'a':
        spans.add(TextSpan(
          style: TextStyle(
            color: t.accent,
            decoration: TextDecoration.underline,
            decorationColor: t.accent,
          ),
          children: _buildInlineSpans(n.children ?? const [], ctx, fontSize),
        ));
        break;
      case 'br':
        spans.add(const TextSpan(text: '\n'));
        break;
      case 'img':
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _docImageFromMd(n, ctx),
        ));
        break;
      default:
        spans.addAll(_buildInlineSpans(n.children ?? const [], ctx, fontSize));
    }
  }
  return spans;
}

/// 附件图片字节解码辅助：`package:markdown` 会把图片路径按 URL 规则百分号编码，
/// 解析到本地仓库路径前需还原 `%20` / `%28` / `%29` 与中文编码。
String _decodeImageSrcForFs(String src) {
  if (!src.contains('%')) return src;
  try {
    return Uri.decodeComponent(src);
  } catch (_) {
    return src;
  }
}

/// 图片 widget：远端 http(s)/data URI 直接渲染，工作区相对路径走附件 blob 加载；
/// SVG/AVIF 等非 Flutter 原生可解码格式按现有优雅降级卡片呈现。
class _DocImage extends StatefulWidget {
  const _DocImage({
    required this.img,
    required this.ctx,
    this.compact = false,
    this.fallbackAlign,
    this.blockLevel = false,
  });

  final SafeHtmlImg img;
  final _MdCtx ctx;

  /// 行内小图模式（随文本流排布，限高 96）
  final bool compact;

  /// 块级独立图片（限高 460，应用对齐与宽度）
  final bool blockLevel;

  /// 无显式 align 时继承段落/容器的对齐
  final HtmlAlign? fallbackAlign;

  @override
  State<_DocImage> createState() => _DocImageState();
}

class _DocImageState extends State<_DocImage> {
  Future<Uint8List?>? _bytesFuture;
  Uint8List? _dataUriBytes;
  String? _networkUrl;
  bool _fallback = false;
  String _fallbackLabel = 'IMAGE';

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant _DocImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.img.src != widget.img.src) {
      _prepare();
    }
  }

  void _prepare() {
    _bytesFuture = null;
    _dataUriBytes = null;
    _networkUrl = null;
    _fallback = false;
    _fallbackLabel = 'IMAGE';

    final rawSrc = widget.img.src.trim();
    final safe = sanitizeImageSrc(rawSrc);
    if (safe == null) {
      _fallback = true;
      _fallbackLabel = 'BLOCKED';
      return;
    }
    if (RegExp(r'^data:image/', caseSensitive: false).hasMatch(safe)) {
      final idx = safe.indexOf(',');
      if (idx > 0) {
        try {
          _dataUriBytes = base64Decode(safe.substring(idx + 1));
        } catch (_) {
          _fallback = true;
          _fallbackLabel = 'DATA';
        }
      } else {
        _fallback = true;
        _fallbackLabel = 'DATA';
      }
      return;
    }
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(safe)) {
      _networkUrl = safe;
      return;
    }
    if (RegExp(r'^(file://|[a-zA-Z]:[\\/])').hasMatch(safe)) {
      // 本地绝对路径在移动端不可达，直接降级
      _fallback = true;
      _fallbackLabel = describeImageFallbackLabel(pathOrName: safe);
      return;
    }

    final docRel = widget.ctx.docRelPath;
    final loader = widget.ctx.loadImageBytes;
    if (docRel == null || loader == null) {
      _fallback = true;
      _fallbackLabel = describeImageFallbackLabel(pathOrName: rawSrc);
      return;
    }
    final decoded = _decodeImageSrcForFs(safe);
    final asset = resolveDocAssetRelPath(docRel, decoded);
    if (asset == null) {
      _fallback = true;
      _fallbackLabel = describeImageFallbackLabel(pathOrName: decoded);
      return;
    }
    if (!isNativelyDecodableImage(pathOrName: asset)) {
      // SVG / AVIF 等 Flutter 无法原生解码，沿用现有降级卡片
      _fallback = true;
      _fallbackLabel = describeImageFallbackLabel(pathOrName: asset);
      return;
    }
    _bytesFuture = loader(asset);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ctx.tokens;
    final align = widget.img.spec.align ?? widget.fallbackAlign;

    Widget child;
    if (_fallback) {
      child = _buildFallback(t);
    } else if (_dataUriBytes != null) {
      child = _buildFramedImage(Image.memory(_dataUriBytes!, fit: BoxFit.contain, errorBuilder: (_, _, _) => _buildFallback(t)), t);
    } else if (_networkUrl != null) {
      child = _buildFramedImage(Image.network(_networkUrl!, fit: BoxFit.contain, errorBuilder: (_, _, _) => _buildFallback(t)), t);
    } else {
      child = FutureBuilder<Uint8List?>(
        future: _bytesFuture,
        builder: (_, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return _buildPlaceholder(t);
          }
          final bytes = snap.data;
          if (snap.hasError || bytes == null || bytes.isEmpty) {
            return _buildFallback(t);
          }
          return _buildFramedImage(Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, _, _) => _buildFallback(t)), t);
        },
      );
    }

    if (widget.compact) return child;

    final maxHeight = widget.blockLevel ? 460.0 : 360.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: switch (align) {
          HtmlAlign.center => Alignment.center,
          HtmlAlign.right => Alignment.centerRight,
          _ => Alignment.centerLeft,
        },
        child: LayoutBuilder(
          builder: (_, constraints) {
            double? width;
            final widthSpec = widget.img.spec.width;
            if (widthSpec.isNotEmpty) {
              if (widthSpec.endsWith('%')) {
                final pct = double.tryParse(widthSpec.substring(0, widthSpec.length - 1)) ?? 0;
                if (pct > 0) width = constraints.maxWidth * (pct / 100).clamp(0.05, 1.0);
              } else if (widthSpec.endsWith('px')) {
                final px = double.tryParse(widthSpec.substring(0, widthSpec.length - 2));
                if (px != null && px > 0) width = px.clamp(24.0, constraints.maxWidth);
              }
            }
            final constrained = ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth,
                maxHeight: maxHeight,
              ),
              child: width != null ? SizedBox(width: width, child: child) : child,
            );
            return constrained;
          },
        ),
      ),
    );
  }

  /// 圆角细边画框（对齐 `.m-md-prose img`）
  Widget _buildFramedImage(Widget image, AnchorTokens t) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.hairlineSoft, width: 0.5),
        ),
        child: image,
      ),
    );
  }

  Widget _buildPlaceholder(AnchorTokens t) {
    return Container(
      width: widget.compact ? 24 : null,
      height: widget.compact ? 18 : 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.bgSubtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(LucideIcons.image, size: 14, color: t.text3),
    );
  }

  Widget _buildFallback(AnchorTokens t) {
    final label = _fallbackLabel;
    if (widget.compact) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: t.bgSubtle,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: t.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.imageOff, size: 12, color: t.text3),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: t.text2, fontSize: 10.5, fontWeight: FontWeight.w700)),
          ],
        ),
      );
    }
    final alt = widget.img.alt.trim();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.bgSubtle,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: t.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.imageOff, size: 14, color: t.text3),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: TextStyle(color: t.text2, fontSize: 11.5, fontWeight: FontWeight.w700)),
                if (alt.isNotEmpty)
                  Text(
                    alt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.text3, fontSize: 11),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.code,
    required this.lang,
    required this.tokens,
    this.flat = false,
    this.onCopyToast,
    this.copyText,
    this.copyToastText,
  });

  final String code;
  final String lang;
  final AnchorTokens tokens;

  /// 纯印诗境：代码块零底色填充（对齐 PC v1.8.2）
  final bool flat;
  final void Function(String msg)? onCopyToast;

  /// 「复制」按钮文字（按当前语言；为空时回落中文，兼容旧调用）
  final String? copyText;

  /// 复制成功后的 toast 文案（按当前语言）
  final String? copyToastText;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: flat ? Colors.transparent : t.codeCardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.codeCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: t.codeCardHeader.a == 0 || flat ? t.bgSubtle : t.codeCardHeader,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
              border: Border(bottom: BorderSide(color: t.codeCardBorder, width: 0.6)),
            ),
            child: Row(
              children: [
                Text(
                  lang.isEmpty ? 'code' : lang,
                  style: TextStyle(
                    color: t.text3,
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    onCopyToast?.call(copyToastText ?? '已复制代码');
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.copy, size: 12, color: t.text3),
                      const SizedBox(width: 4),
                      Text(
                        copyText ?? '复制',
                        style: TextStyle(color: t.text3, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(13),
            child: Text(
              code,
              style: TextStyle(
                color: t.codeFg,
                fontSize: 12.5,
                fontFamily: 'monospace',
                height: 1.65,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact Markdown preview widget for Notes cards.
class AnchorMarkdownPreview extends StatelessWidget {
  const AnchorMarkdownPreview({
    super.key,
    required this.source,
    this.baseFontSize = 14.5,
    this.strings = const AnchorStrings('zh'),
  });

  final String source;
  final double baseFontSize;

  /// 双语字典（v1.9.6）：callout 标签与代码块「复制」按当前语言渲染
  final AnchorStrings strings;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final parsed = buildAnchorMarkdownBlocks(
      source: source,
      tokens: t,
      context: context,
      baseFontSize: baseFontSize,
      strings: strings,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: parsed.blocks,
    );
  }
}
