import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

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

/// Parses Markdown using `package:markdown` (GFM) into Flutter widgets styled
/// to match `anchor-pwa/src/styles/mobile.css` (`.m-md-prose`):
/// - `h1`/`h2` bottom hairline divider (`tokens.line`)
/// - `h3`–`h6` hierarchy + TOC entries
/// - Inline bold, italic, strikethrough, inline code pills, links
/// - Blockquotes + 5 GitHub-style Callouts (`NOTE`, `TIP`, `IMPORTANT`, `WARNING`, `CAUTION`)
/// - GFM Tables with header tint and zebra rows
/// - Fenced code blocks with language header and Copy button
/// - Unordered, ordered, and task lists (`- [ ]` / `- [x]`)
/// - Horizontal rules and stripped YAML frontmatter
ParsedMarkdownResult buildAnchorMarkdownBlocks({
  required String source,
  required AnchorTokens tokens,
  required BuildContext context,
  void Function(String msg)? onCopyToast,
  double baseFontSize = 15.5,
}) {
  final stripped = _stripFrontmatter(source);
  final doc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  final nodes = doc.parseLines(stripped.replaceAll('\r\n', '\n').split('\n'));

  final blocks = <Widget>[];
  final toc = <MarkdownTocItem>[];

  for (final node in nodes) {
    final widget = _renderBlock(
      node: node,
      t: tokens,
      baseFontSize: baseFontSize,
      onHeading: (level, text) {
        if (level <= 3) {
          toc.add(MarkdownTocItem(
            level: level,
            text: text,
            blockIndex: blocks.length,
          ));
        }
      },
      onCopyToast: onCopyToast,
    );
    if (widget != null) {
      blocks.add(widget);
    }
  }

  return ParsedMarkdownResult(blocks: blocks, toc: toc);
}

String _stripFrontmatter(String raw) {
  final m = RegExp(r'^---\r?\n[\s\S]*?\r?\n---\r?\n?').firstMatch(raw);
  if (m != null) return raw.substring(m.end);
  return raw;
}

Widget? _renderBlock({
  required md.Node node,
  required AnchorTokens t,
  required double baseFontSize,
  required void Function(int level, String text) onHeading,
  void Function(String msg)? onCopyToast,
}) {
  if (node is md.Text) {
    final txt = node.text.trim();
    if (txt.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(txt, style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.75)),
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
      final (double scale, FontWeight weight, Color color, bool hasBorder, double topPad) = switch (level) {
        1 => (1.45, FontWeight.w700, t.text1, true, 14.0),
        2 => (1.22, FontWeight.w700, t.text1, true, 18.0),
        3 => (1.08, FontWeight.w600, t.text1, false, 14.0),
        4 => (1.0, FontWeight.w600, t.text1, false, 11.0),
        5 => (0.94, FontWeight.w600, t.text2, false, 10.0),
        _ => (0.88, FontWeight.w600, t.text3, false, 9.0),
      };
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
              fontSize: baseFontSize * scale,
              fontWeight: weight,
              height: 1.32,
            ),
            children: _buildInlineSpans(node.children ?? const [], t, baseFontSize * scale),
          ),
        ),
      );

    case 'p':
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text.rich(
          TextSpan(
            style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.75),
            children: _buildInlineSpans(node.children ?? const [], t, baseFontSize),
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
        onCopyToast: onCopyToast,
      );

    case 'blockquote':
      return _renderBlockquoteOrCallout(node, t, baseFontSize, onCopyToast);

    case 'ul':
    case 'ol':
      return _renderList(
        node: node,
        ordered: node.tag == 'ol',
        t: t,
        baseFontSize: baseFontSize,
        depth: 0,
      );

    case 'table':
      return _renderTable(node, t, baseFontSize);

    default:
      final txt = node.textContent.trim();
      if (txt.isEmpty) return null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(txt, style: TextStyle(color: t.text1, fontSize: baseFontSize, height: 1.7)),
      );
  }
}

Widget _renderBlockquoteOrCallout(
  md.Element node,
  AnchorTokens t,
  double baseFontSize,
  void Function(String msg)? onCopyToast,
) {
  final rawText = node.textContent.trim();
  final calloutRe = RegExp(r'^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*', caseSensitive: false);
  final match = calloutRe.firstMatch(rawText);

  if (match != null) {
    final kind = match.group(1)!.toUpperCase();
    final body = rawText.substring(match.end).trim();
    final (Color accent, IconData icon, String label) = switch (kind) {
      'TIP' => (t.statusGreen, LucideIcons.lightbulb, '提示 · TIP'),
      'IMPORTANT' => (t.accent, LucideIcons.messageSquareWarning, '重要 · IMPORTANT'),
      'WARNING' => (t.statusOrange, LucideIcons.triangleAlert, '注意 · WARNING'),
      'CAUTION' => (t.statusRed, LucideIcons.octagonAlert, '警告 · CAUTION'),
      _ => (t.statusSky, LucideIcons.info, '说明 · NOTE'),
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 9),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.09),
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
      t: t,
      baseFontSize: baseFontSize - 0.5,
      onHeading: (_, _) {},
      onCopyToast: onCopyToast,
    );
    if (w != null) innerWidgets.add(w);
  }

  return Container(
    margin: const EdgeInsets.symmetric(vertical: 9),
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
    decoration: BoxDecoration(
      color: t.accent.withValues(alpha: 0.07),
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
  required AnchorTokens t,
  required double baseFontSize,
  required int depth,
}) {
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
                  child: taskChecked
                      ? Icon(LucideIcons.check, size: 11, color: t.accentInk)
                      : null,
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
                        children: _buildInlineSpans(inlineNodes, t, baseFontSize),
                      ),
                    ),
                  ),
                ],
              ),
              ...nestedLists.map((nl) => _renderList(
                    node: nl,
                    ordered: nl.tag == 'ol',
                    t: t,
                    baseFontSize: baseFontSize,
                    depth: depth + 1,
                  )),
            ],
          ),
        );
      }),
    ),
  );
}

Widget _renderTable(md.Element table, AnchorTokens t, double baseFontSize) {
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
                            children: _buildInlineSpans(cell.children ?? const [], t, baseFontSize - 2.5),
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
                            children: _buildInlineSpans(cell.children ?? const [], t, baseFontSize - 2),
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

List<InlineSpan> _buildInlineSpans(
  List<md.Node> nodes,
  AnchorTokens t,
  double fontSize,
) {
  final spans = <InlineSpan>[];
  for (final n in nodes) {
    if (n is md.Text) {
      spans.add(TextSpan(text: n.text));
    } else if (n is md.Element) {
      switch (n.tag) {
        case 'strong':
          spans.add(TextSpan(
            style: const TextStyle(fontWeight: FontWeight.w700),
            children: _buildInlineSpans(n.children ?? const [], t, fontSize),
          ));
          break;
        case 'em':
          spans.add(TextSpan(
            style: const TextStyle(fontStyle: FontStyle.italic),
            children: _buildInlineSpans(n.children ?? const [], t, fontSize),
          ));
          break;
        case 'del':
          spans.add(TextSpan(
            style: TextStyle(decoration: TextDecoration.lineThrough, color: t.text3),
            children: _buildInlineSpans(n.children ?? const [], t, fontSize),
          ));
          break;
        case 'code':
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: t.accent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                n.textContent,
                style: TextStyle(
                  color: t.accent,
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
            children: _buildInlineSpans(n.children ?? const [], t, fontSize),
          ));
          break;
        case 'br':
          spans.add(const TextSpan(text: '\n'));
          break;
        default:
          spans.addAll(_buildInlineSpans(n.children ?? const [], t, fontSize));
      }
    }
  }
  return spans;
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.code,
    required this.lang,
    required this.tokens,
    this.onCopyToast,
  });

  final String code;
  final String lang;
  final AnchorTokens tokens;
  final void Function(String msg)? onCopyToast;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: t.codeCardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.codeCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: t.codeCardHeader.a == 0 ? t.bgSubtle : t.codeCardHeader,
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
                    onCopyToast?.call('已复制代码');
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.copy, size: 12, color: t.text3),
                      const SizedBox(width: 4),
                      Text('复制', style: TextStyle(color: t.text3, fontSize: 11)),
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
  });

  final String source;
  final double baseFontSize;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final parsed = buildAnchorMarkdownBlocks(
      source: source,
      tokens: t,
      context: context,
      baseFontSize: baseFontSize,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: parsed.blocks,
    );
  }
}
