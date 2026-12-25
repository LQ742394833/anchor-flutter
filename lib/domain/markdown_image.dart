/// Markdown 图片语法容错扫描与安全 HTML 排版块解析（对齐 Anchor PC v1.8.3）。
///
/// 职责：
/// 1. [scanMarkdownImageAt]：按平衡括号规则扫描单个 `![alt](target){attrs}`，兼容目标路径含成对 `(...)`、`<...>` 尖括号包裹以及 alt 含嵌套 `[...]`；
/// 2. [extractMarkdownImageTargets]：提取文档中全部唯一安全图片目标（跳过围栏代码块与行内代码），同时覆盖 Markdown 图片与安全 HTML `<img src>`；
/// 3. [normalizeMarkdownImagesForParser]：把 `package:markdown` 无法解析的括号/嵌套方括号图片改写为可解析形式；
/// 4. 块级 HTML 解析器：[matchHtmlBlockHeading]、[matchHtmlParagraphBlock]、[matchHtmlContainerBlock]、[matchStandaloneHtmlImageBlock]；
/// 5. [parseSafeHtmlImgTag]、[parseSafeHtmlAlign]：仅提取白名单属性，丢弃事件与未知属性。
///
/// 协作对象：`ui/widgets/anchor_markdown.dart`（块级预处理与渲染）、`ui/sheets/doc_reader_sheet.dart`（图片字节加载）。
/// 全部为纯 Dart 实现，无 Flutter / IO 依赖，便于单测。
library;

/// HTML 文本/媒体对齐三态
enum HtmlAlign { left, center, right }

String htmlAlignName(HtmlAlign? a) => switch (a) {
      HtmlAlign.left => 'left',
      HtmlAlign.center => 'center',
      HtmlAlign.right => 'right',
      null => '',
    };

HtmlAlign? parseHtmlAlignValue(String raw) => switch (raw.trim().toLowerCase()) {
      'left' => HtmlAlign.left,
      'center' => HtmlAlign.center,
      'right' => HtmlAlign.right,
      _ => null,
    };

/// 反转义 HTML 属性或标签文本中的基础字符实体，避免安全重拼装时发生双重转义
String decodeBasicHtmlEntities(String raw) {
  if (raw.isEmpty || !raw.contains('&')) return raw;
  return raw
      .replaceAll(RegExp(r'&quot;', caseSensitive: false), '"')
      .replaceAll(RegExp(r'&#39;|&#x27;|&apos;', caseSensitive: false), "'")
      .replaceAll(RegExp(r'&lt;', caseSensitive: false), '<')
      .replaceAll(RegExp(r'&gt;', caseSensitive: false), '>')
      .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'&amp;', caseSensitive: false), '&');
}

/// 从 HTML 标签属性串中大小写不敏感地读取指定属性值（兼容双引号、单引号与无引号写法）
String extractHtmlAttr(String attrStr, String name) {
  if (attrStr.isEmpty) return '';
  final re = RegExp(
    '(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s"\'=<>`]+))',
    caseSensitive: false,
  );
  final m = re.firstMatch(attrStr);
  if (m == null) return '';
  final val = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
  return decodeBasicHtmlEntities(val).trim();
}

/// 从 HTML 标签属性或内联样式中提取合法的三态对齐值
HtmlAlign? parseSafeHtmlAlign(String attrStr) {
  if (attrStr.isEmpty) return null;
  final direct = parseHtmlAlignValue(extractHtmlAttr(attrStr, 'align'));
  if (direct != null) return direct;
  final styleVal = extractHtmlAttr(attrStr, 'style');
  if (styleVal.isNotEmpty) {
    final m = RegExp(r'\btext-align\s*:\s*(left|center|right)\b', caseSensitive: false).firstMatch(styleVal);
    if (m != null) return parseHtmlAlignValue(m.group(1)!);
  }
  return null;
}

/// 图片安全目标校验：仅放行 data:image、http(s)、工作区相对路径，阻断 javascript: 等协议
String? sanitizeImageSrc(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^data:image/(png|jpe?g|gif|webp|svg\+xml|bmp|avif);base64,', caseSensitive: false).hasMatch(s)) {
    return s;
  }
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) return s;
  if (RegExp(r'^file://', caseSensitive: false).hasMatch(s)) return s;
  if (RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(s)) return s;
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(s) && !s.startsWith('//')) {
    return s;
  }
  return null;
}

/// 解析图片目标中的路径、可选标题及尾部 `{width=... align=...}` 扩展属性
class ParsedImageSpec {
  const ParsedImageSpec({
    required this.src,
    this.title = '',
    this.width = '',
    this.align,
  });

  final String src;
  final String title;
  final String width;
  final HtmlAlign? align;
}

ParsedImageSpec parseMarkdownImageSpec(String rawTarget, [String? rawAttrs]) {
  final cleaned = rawTarget.trim();
  var src = '';
  var rest = '';
  if (cleaned.startsWith('<')) {
    final closeIdx = cleaned.indexOf('>');
    if (closeIdx > 0) {
      src = cleaned.substring(1, closeIdx).trim();
      rest = cleaned.substring(closeIdx + 1).trim();
    } else {
      src = cleaned;
    }
  } else {
    final titleMatch = RegExp(r'''\s+["']''').firstMatch(cleaned);
    if (titleMatch != null && titleMatch.start > 0) {
      src = cleaned.substring(0, titleMatch.start).trim();
      rest = cleaned.substring(titleMatch.start).trim();
    } else {
      src = cleaned;
    }
  }

  var title = '';
  final tMatch = RegExp(r'''^["']([\s\S]*?)["']$''').firstMatch(rest);
  if (tMatch != null) {
    title = tMatch.group(1)!.replaceAll(RegExp(r'''\\(["'\\])'''), r'$1').trim();
  }

  var width = '';
  var align = null as HtmlAlign?;
  if (rawAttrs != null && rawAttrs.isNotEmpty) {
    final w = RegExp(r'''\bwidth\s*=\s*["']?(\d{1,4}(?:%|px))["']?''', caseSensitive: false).firstMatch(rawAttrs);
    if (w != null) width = w.group(1)!.toLowerCase();
    final a = RegExp(r'''\balign\s*=\s*["']?(left|center|right)["']?''', caseSensitive: false).firstMatch(rawAttrs);
    if (a != null) align = parseHtmlAlignValue(a.group(1)!);
  }
  return ParsedImageSpec(src: src, title: title, width: width, align: align);
}

/// 安全解析 HTML `<img>` 标签属性（仅提取 src/alt/title/width/align）
class SafeHtmlImg {
  const SafeHtmlImg({
    required this.src,
    required this.alt,
    required this.spec,
  });

  final String src;
  final String alt;
  final ParsedImageSpec spec;
}

SafeHtmlImg? parseSafeHtmlImgTag(String attrStr, {HtmlAlign? fallbackAlign}) {
  final src = extractHtmlAttr(attrStr, 'src');
  if (src.isEmpty) return null;
  final alt = extractHtmlAttr(attrStr, 'alt');
  final title = extractHtmlAttr(attrStr, 'title');

  var width = '';
  final rawWidth = extractHtmlAttr(attrStr, 'width');
  if (rawWidth.isNotEmpty) {
    if (RegExp(r'^\d{1,4}$').hasMatch(rawWidth)) {
      width = '${rawWidth}px';
    } else if (RegExp(r'^\d{1,4}(?:%|px)$', caseSensitive: false).hasMatch(rawWidth)) {
      width = rawWidth.toLowerCase();
    }
  }
  final rawStyle = extractHtmlAttr(attrStr, 'style');
  if (width.isEmpty && rawStyle.isNotEmpty) {
    final wStyle = RegExp(r'(?:^|;|\s)width\s*:\s*(\d{1,4}(?:%|px))\b', caseSensitive: false).firstMatch(rawStyle);
    if (wStyle != null) {
      width = wStyle.group(1)!.toLowerCase();
    } else {
      final zStyle = RegExp(r'\bzoom\s*:\s*(\d{1,3}(?:\.\d+)?)(%)?', caseSensitive: false).firstMatch(rawStyle);
      if (zStyle != null) {
        final num = double.tryParse(zStyle.group(1)!) ?? 0;
        if (num > 0) {
          var pct = num;
          if (zStyle.group(2) == null && num <= 10) pct = num * 100;
          final clamped = pct.round().clamp(5, 100);
          width = '$clamped%';
        }
      }
    }
  }

  final align = parseSafeHtmlAlign(attrStr) ?? fallbackAlign;
  return SafeHtmlImg(
    src: src,
    alt: alt,
    spec: ParsedImageSpec(src: src, title: title, width: width, align: align),
  );
}

/// 单个 Markdown 图片语法扫描结果
class ScannedMarkdownImage {
  const ScannedMarkdownImage({
    required this.start,
    required this.end,
    required this.alt,
    required this.rawTarget,
    this.rawAttrs,
  });

  final int start;
  final int end;
  final String alt;
  final String rawTarget;
  final String? rawAttrs;
}

bool _isEscapedAt(String text, int index) {
  var slashes = 0;
  var k = index - 1;
  while (k >= 0 && text[k] == '\\') {
    slashes += 1;
    k -= 1;
  }
  return slashes.isOdd;
}

/// 从指定叹号索引处按平衡括号规则扫描单个 Markdown 图片语法 `![alt](target){attrs}`，
/// 兼容 `alt` 内含成对 `[...]` 以及路径内含成对 `(...)` 或 `<...>` 包裹。
ScannedMarkdownImage? scanMarkdownImageAt(String src, int bangIdx) {
  final len = src.length;
  if (bangIdx < 0 || bangIdx + 4 >= len) return null;
  if (src[bangIdx] != '!' || src[bangIdx + 1] != '[') return null;
  if (_isEscapedAt(src, bangIdx)) return null;

  // 1. 扫描成对方括号闭合的 alt 文本（不跨行）
  var i = bangIdx + 2;
  var bracketDepth = 1;
  while (i < len) {
    final ch = src[i];
    if (ch == '\n') return null;
    if (ch == '\\') {
      i += 2;
      continue;
    }
    if (ch == '[') {
      bracketDepth += 1;
    } else if (ch == ']') {
      bracketDepth -= 1;
      if (bracketDepth == 0) break;
    }
    i += 1;
  }
  if (bracketDepth != 0 || i + 1 >= len || src[i + 1] != '(') return null;
  final alt = src.substring(bangIdx + 2, i);

  // 2. 扫描括号内的目标路径（支持 `<含括号路径>` 与普通成对圆括号路径）
  final targetStart = i + 2;
  var j = targetStart;
  while (j < len && (src[j] == ' ' || src[j] == '\t')) {
    j += 1;
  }
  if (j >= len || src[j] == '\n') return null;

  var closeParenIdx = -1;
  if (src[j] == '<') {
    j += 1;
    while (j < len && src[j] != '\n') {
      if (src[j] == '\\') {
        j += 2;
        continue;
      }
      if (src[j] == '>') {
        j += 1;
        break;
      }
      j += 1;
    }
    var quoteChar = '';
    while (j < len && src[j] != '\n') {
      final ch = src[j];
      if (ch == '\\') {
        j += 2;
        continue;
      }
      if (quoteChar.isNotEmpty) {
        if (ch == quoteChar) quoteChar = '';
      } else if (ch == '"' || ch == "'") {
        quoteChar = ch;
      } else if (ch == ')') {
        closeParenIdx = j;
        break;
      }
      j += 1;
    }
  } else {
    var parenDepth = 1;
    var quoteChar = '';
    while (j < len && src[j] != '\n') {
      final ch = src[j];
      if (ch == '\\') {
        j += 2;
        continue;
      }
      if (quoteChar.isNotEmpty) {
        if (ch == quoteChar) quoteChar = '';
        j += 1;
        continue;
      }
      if ((ch == '"' || ch == "'") && j > targetStart && RegExp(r'\s').hasMatch(src[j - 1])) {
        quoteChar = ch;
        j += 1;
        continue;
      }
      if (ch == '(') {
        parenDepth += 1;
      } else if (ch == ')') {
        parenDepth -= 1;
        if (parenDepth == 0) {
          closeParenIdx = j;
          break;
        }
      }
      j += 1;
    }
  }

  if (closeParenIdx < 0) return null;
  final rawTarget = src.substring(targetStart, closeParenIdx);
  var end = closeParenIdx + 1;
  String? rawAttrs;

  // 3. 扫描紧随其后的可选 `{width=... align=...}` 扩展属性块
  if (end < len && src[end] == '{') {
    final closeBrace = src.indexOf('}', end + 1);
    if (closeBrace > end) {
      final candidate = src.substring(end + 1, closeBrace);
      if (!candidate.contains('\n') && !candidate.contains('{')) {
        rawAttrs = candidate;
        end = closeBrace + 1;
      }
    }
  }
  return ScannedMarkdownImage(start: bangIdx, end: end, alt: alt, rawTarget: rawTarget, rawAttrs: rawAttrs);
}

/// 剔除围栏代码块与行内代码片段后的可扫描文本
String _stripCodeForImageScan(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').split('\n');
  final out = <String>[];
  RegExp? fenceRe;
  for (final line in lines) {
    if (fenceRe != null) {
      if (fenceRe.hasMatch(line)) fenceRe = null;
      continue;
    }
    final open = RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').firstMatch(line);
    if (open != null) {
      final marker = open.group(1)!;
      final ch = marker[0] == '`' ? '`' : '~';
      fenceRe = RegExp('^[ ]{0,3}$ch{${marker.length},}[ \\t]*\$');
      continue;
    }
    out.add(line);
  }
  return out.join('\n').replaceAll(RegExp(r'`+[^`\n]*`+'), '');
}

/// 提取 Markdown 文档中引用到的全部唯一安全图片目标路径（与 PWA 侧 extractMarkdownImageTargets 语义一致）
List<String> extractMarkdownImageTargets(String markdown) {
  if (markdown.isEmpty || (!markdown.contains('![') && !RegExp(r'<img\b', caseSensitive: false).hasMatch(markdown))) {
    return <String>[];
  }
  final cleaned = _stripCodeForImageScan(markdown);
  final results = <String>[];
  final seen = <String>{};
  void pushSafe(String rawSrc) {
    final safe = sanitizeImageSrc(rawSrc);
    if (safe != null && seen.add(safe)) results.add(safe);
  }

  // 1. 平衡括号扫描全部 Markdown 图片
  var cursor = 0;
  while (cursor < cleaned.length) {
    final bang = cleaned.indexOf('![', cursor);
    if (bang < 0) break;
    final hit = scanMarkdownImageAt(cleaned, bang);
    if (hit == null) {
      cursor = bang + 2;
      continue;
    }
    pushSafe(parseMarkdownImageSpec(hit.rawTarget, hit.rawAttrs).src);
    cursor = hit.end;
  }

  // 2. 全部安全 HTML <img src>（含 <picture> 内部 <img>）
  for (final m in RegExp(r'<img\b([\s\S]*?)/?>', caseSensitive: false).allMatches(cleaned)) {
    final parsed = parseSafeHtmlImgTag(m.group(1) ?? '');
    if (parsed != null) pushSafe(parsed.src);
  }
  return results;
}

/// 把 `package:markdown` 无法解析的图片语法（目标含成对圆括号或 alt 含嵌套方括号）改写为可解析形式：
/// 目标路径去除首尾尖括号、以 `<...>` 包裹并转义空格与圆括号；alt 压平嵌套方括号。
String normalizeMarkdownImagesForParser(String source) {
  if (!source.contains('![')) return source;
  final buf = StringBuffer();
  var cursor = 0;
  final len = source.length;
  while (cursor < len) {
    final bang = source.indexOf('![', cursor);
    if (bang < 0) {
      buf.write(source.substring(cursor));
      break;
    }
    final hit = scanMarkdownImageAt(source, bang);
    if (hit == null) {
      buf.write(source.substring(cursor, bang + 2));
      cursor = bang + 2;
      continue;
    }
    buf.write(source.substring(cursor, bang));
    final spec = parseMarkdownImageSpec(hit.rawTarget, hit.rawAttrs);
    var src = spec.src.replaceAll('<', '%3C').replaceAll('>', '%3E').replaceAll(' ', '%20');
    // 仅当原路径含圆括号或 alt 含方括号时才改写，避免干扰常规语法
    final needsParenEncode = src.contains('(') || src.contains(')');
    if (needsParenEncode) {
      src = src.replaceAll('(', '%28').replaceAll(')', '%29');
    }
    final safeAlt = hit.alt.replaceAll('[', '').replaceAll(']', '');
    buf.write('![$safeAlt]($src)');
    cursor = hit.end;
  }
  return buf.toString();
}

/// 识别块级 HTML 标题 `<h1~h6 ...>...</h1~h6>`（单行或跨行，最多向下看 6 行）
class MatchedHtmlBlockHeading {
  const MatchedHtmlBlockHeading({
    required this.level,
    required this.align,
    required this.innerRaw,
    required this.plainText,
    required this.endIdx,
  });

  final int level;
  final HtmlAlign? align;
  final String innerRaw;
  final String plainText;
  final int endIdx;
}

String stripHtmlTagsToPlain(String raw) {
  return decodeBasicHtmlEntities(raw.replaceAll(RegExp(r'<[^>]+>'), ''))
      .replaceAll(RegExp(r'`([^`]+)`'), r'$1')
      .replaceAll(RegExp(r'\*\*([^*]+)\*\*'), r'$1')
      .replaceAll(RegExp(r'\[([^\]]+)\]\([^)]+\)'), r'$1')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

MatchedHtmlBlockHeading? matchHtmlBlockHeading(List<String> lines, int startIdx) {
  if (startIdx < 0 || startIdx >= lines.length) return null;
  final open = RegExp(r'^[ ]{0,3}<h([1-6])((?:\s[^>]*)?)>(.*)$', caseSensitive: false).firstMatch(lines[startIdx]);
  if (open == null) return null;
  final level = int.parse(open.group(1)!);
  final attrStr = open.group(2) ?? '';
  final closeRe = RegExp('([\\s\\S]*?)</h$level>\\s*\$', caseSensitive: false);

  var innerRaw = '';
  var endIdx = -1;
  final sameLine = closeRe.firstMatch(open.group(3)!);
  if (sameLine != null) {
    innerRaw = sameLine.group(1)!;
    endIdx = startIdx;
  } else {
    final chunks = <String>[open.group(3)!];
    final maxLook = (lines.length - 1).clamp(0, startIdx + 6);
    for (var j = startIdx + 1; j <= maxLook; j++) {
      final cur = lines[j];
      if (cur.trim().isEmpty || RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').hasMatch(cur)) break;
      final hit = closeRe.firstMatch(cur);
      if (hit != null) {
        chunks.add(hit.group(1)!);
        innerRaw = chunks.join(' ');
        endIdx = j;
        break;
      }
      chunks.add(cur);
    }
  }
  if (endIdx < 0) return null;
  final plainText = stripHtmlTagsToPlain(innerRaw);
  return MatchedHtmlBlockHeading(
    level: level,
    align: parseSafeHtmlAlign(attrStr),
    innerRaw: innerRaw.trim(),
    plainText: plainText,
    endIdx: endIdx,
  );
}

/// 段落块 `<p ...>...</p>`
class MatchedHtmlParagraph {
  const MatchedHtmlParagraph({required this.align, required this.innerRaw, required this.endIdx});
  final HtmlAlign? align;
  final String innerRaw;
  final int endIdx;
}

MatchedHtmlParagraph? matchHtmlParagraphBlock(List<String> lines, int startIdx) {
  if (startIdx < 0 || startIdx >= lines.length) return null;
  final open = RegExp(r'^[ ]{0,3}<p((?:\s[^>]*)?)>(.*)$', caseSensitive: false).firstMatch(lines[startIdx]);
  if (open == null) return null;
  final align = parseSafeHtmlAlign(open.group(1) ?? '');
  final firstBody = open.group(2) ?? '';
  final sameLine = RegExp(r'^([\s\S]*?)</p>\s*$', caseSensitive: false).firstMatch(firstBody);
  if (sameLine != null && !RegExp(r'<p(?:\s|>)', caseSensitive: false).hasMatch(sameLine.group(1)!)) {
    return MatchedHtmlParagraph(align: align, innerRaw: sameLine.group(1)!, endIdx: startIdx);
  }
  final chunks = <String>[firstBody];
  for (var j = startIdx + 1; j < lines.length; j++) {
    final cur = lines[j];
    if (RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').hasMatch(cur) || RegExp(r'^[ ]{0,3}<p(?:\s|>)', caseSensitive: false).hasMatch(cur)) {
      return null;
    }
    final close = RegExp(r'^([\s\S]*?)</p>\s*$', caseSensitive: false).firstMatch(cur);
    if (close != null) {
      chunks.add(close.group(1)!);
      // 与 PWA 一致：单行 `<p ...>` 后的首行起始换行统一裁剪，保留多行内容本身
      final joined = chunks.join('\n').trim();
      return MatchedHtmlParagraph(align: align, innerRaw: joined, endIdx: j);
    }
    chunks.add(cur);
  }
  return null;
}

/// 容器块 `<div ...>` / `<center>`
class MatchedHtmlContainer {
  const MatchedHtmlContainer({required this.align, required this.bodyLines, required this.endIdx});
  final HtmlAlign? align;
  final List<String> bodyLines;
  final int endIdx;
}

MatchedHtmlContainer? matchHtmlContainerBlock(List<String> lines, int startIdx) {
  if (startIdx < 0 || startIdx >= lines.length) return null;
  final single = RegExp(r'^[ ]{0,3}<(div|center)((?:\s[^>]*)?)>([\s\S]*?)</\1>\s*$', caseSensitive: false)
      .firstMatch(lines[startIdx]);
  if (single != null) {
    final tag = single.group(1)!.toLowerCase();
    final inner = single.group(3)!;
    if (!RegExp('<$tag(?:\\s|>)', caseSensitive: false).hasMatch(inner)) {
      var align = parseSafeHtmlAlign(single.group(2) ?? '');
      if (tag == 'center') align = HtmlAlign.center;
      return MatchedHtmlContainer(align: align, bodyLines: <String>[inner], endIdx: startIdx);
    }
  }

  final openOnly = RegExp(r'^[ ]{0,3}<(div|center)((?:\s[^>]*)?)>\s*$', caseSensitive: false).firstMatch(lines[startIdx]);
  if (openOnly == null) return null;
  final tag = openOnly.group(1)!.toLowerCase();
  var align = parseSafeHtmlAlign(openOnly.group(2) ?? '');
  if (tag == 'center') align = HtmlAlign.center;

  final openLineRe = RegExp('^[ ]{0,3}<$tag(?:\\s[^>]*)?>\\s*\$', caseSensitive: false);
  final closeLineRe = RegExp('^[ ]{0,3}</$tag>\\s*\$', caseSensitive: false);
  var depth = 1;
  RegExp? innerFence;
  for (var j = startIdx + 1; j < lines.length; j++) {
    final cur = lines[j];
    if (innerFence != null) {
      if (innerFence.hasMatch(cur)) innerFence = null;
      continue;
    }
    final f = RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').firstMatch(cur);
    if (f != null) {
      final marker = f.group(1)!;
      final ch = marker[0] == '`' ? '`' : '~';
      innerFence = RegExp('^[ ]{0,3}$ch{${marker.length},}[ \\t]*\$');
      continue;
    }
    if (openLineRe.hasMatch(cur)) {
      depth += 1;
    } else if (closeLineRe.hasMatch(cur)) {
      depth -= 1;
      if (depth == 0) {
        return MatchedHtmlContainer(align: align, bodyLines: lines.sublist(startIdx + 1, j), endIdx: j);
      }
    }
  }
  return null;
}

/// 独立单张 HTML `<img>` 或 `<picture>` 块
class MatchedHtmlImageBlock {
  const MatchedHtmlImageBlock({required this.img, required this.endIdx});
  final SafeHtmlImg img;
  final int endIdx;
}

MatchedHtmlImageBlock? matchStandaloneHtmlImageBlock(List<String> lines, int startIdx) {
  if (startIdx < 0 || startIdx >= lines.length) return null;
  final firstTrim = lines[startIdx].trim();
  if (RegExp(r'^<img\b', caseSensitive: false).hasMatch(firstTrim)) {
    final chunks = <String>[];
    final maxEnd = (lines.length - 1).clamp(0, startIdx + 12);
    for (var j = startIdx; j <= maxEnd; j++) {
      if (j > startIdx && (lines[j].trim().isEmpty || RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').hasMatch(lines[j]))) break;
      chunks.add(lines[j]);
      final joined = chunks.join(' ').trim();
      final m = RegExp(r'^<img\b([\s\S]*?)/?>$', caseSensitive: false).firstMatch(joined);
      if (m != null && RegExp(r'<img\b', caseSensitive: false).allMatches(joined).length == 1) {
        final parsed = parseSafeHtmlImgTag(m.group(1)!);
        if (parsed != null) return MatchedHtmlImageBlock(img: parsed, endIdx: j);
        return null;
      }
      if (joined.contains('>')) break;
    }
    return null;
  }
  if (RegExp(r'^<picture\b', caseSensitive: false).hasMatch(firstTrim)) {
    final chunks = <String>[];
    final maxEnd = (lines.length - 1).clamp(0, startIdx + 20);
    for (var j = startIdx; j <= maxEnd; j++) {
      if (j > startIdx && RegExp(r'^[ ]{0,3}(`{3,}|~{3,})').hasMatch(lines[j])) break;
      chunks.add(lines[j]);
      final joined = chunks.join(' ').trim();
      final m = RegExp(r'^<picture\b[^>]*>([\s\S]*?)</picture>$', caseSensitive: false).firstMatch(joined);
      if (m != null) {
        final imgHit = RegExp(r'<img\b([\s\S]*?)/?>', caseSensitive: false).firstMatch(m.group(1)!);
        if (imgHit != null) {
          final parsed = parseSafeHtmlImgTag(imgHit.group(1)!);
          if (parsed != null) return MatchedHtmlImageBlock(img: parsed, endIdx: j);
        }
        return null;
      }
    }
  }
  return null;
}

/// 独立 Markdown 图片行 `![alt](src){attrs}`
MatchedHtmlImageBlock? matchStandaloneMarkdownImageBlock(List<String> lines, int startIdx) {
  if (startIdx < 0 || startIdx >= lines.length) return null;
  final trimmed = lines[startIdx].trim();
  if (!trimmed.startsWith('![')) return null;
  final hit = scanMarkdownImageAt(trimmed, 0);
  if (hit == null || hit.end != trimmed.length) return null;
  final spec = parseMarkdownImageSpec(hit.rawTarget, hit.rawAttrs);
  return MatchedHtmlImageBlock(
    img: SafeHtmlImg(src: spec.src, alt: hit.alt, spec: spec),
    endIdx: startIdx,
  );
}

/// 块级 HTML 注释 `<!-- ... -->` 闭合行下标，未闭合返回 -1
int matchHtmlCommentBlockEnd(List<String> lines, int startIdx) {
  if (!lines[startIdx].trimLeft().startsWith('<!--')) return -1;
  for (var j = startIdx; j < lines.length; j++) {
    final cur = lines[j];
    final closePos = cur.indexOf('-->');
    if (closePos >= 0) {
      final trailing = cur.substring(closePos + 3).trim();
      return trailing.isEmpty ? j : -1;
    }
  }
  return -1;
}

/// 解析行内 HTML 安全标签（`<mark>`/`<u>`/`<br>`/`<sup>`/`<sub>`/`<kbd>`/`<strong>`/`<em>`），
/// 返回按标签闭合切分的纯文本片段；供 Flutter 侧在缺少原始 HTML 支持时还原语义样式。
class InlineHtmlSegment {
  const InlineHtmlSegment(this.text, {this.bold = false, this.italic = false, this.underline = false, this.mark = false, this.sup = false, this.sub = false, this.kbd = false, this.lineBreak = false});
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool mark;
  final bool sup;
  final bool sub;
  final bool kbd;
  final bool lineBreak;
}

List<InlineHtmlSegment> splitInlineHtmlTags(String raw) {
  if (!raw.contains('<')) return <InlineHtmlSegment>[InlineHtmlSegment(raw)];
  final out = <InlineHtmlSegment>[];
  final re = RegExp(
    r'<(/?)(mark|u|br|sup|sub|kbd|strong|b|em|i|s|del)\s*/?>',
    caseSensitive: false,
  );
  final flags = <String, bool>{};
  var last = 0;
  for (final m in re.allMatches(raw)) {
    if (m.start > last) {
      final seg = raw.substring(last, m.start);
      if (seg.isNotEmpty) {
        out.add(InlineHtmlSegment(
          seg,
          bold: flags['strong'] ?? false,
          italic: flags['em'] ?? false,
          underline: flags['u'] ?? false,
          mark: flags['mark'] ?? false,
          sup: flags['sup'] ?? false,
          sub: flags['sub'] ?? false,
          kbd: flags['kbd'] ?? false,
        ));
      }
    }
    final closing = m.group(1) == '/';
    final tagRaw = m.group(2)!.toLowerCase();
    final tag = switch (tagRaw) {
      'b' => 'strong',
      'i' => 'em',
      's' || 'del' => 'del',
      _ => tagRaw,
    };
    if (tag == 'br') {
      out.add(const InlineHtmlSegment('', lineBreak: true));
    } else if (closing) {
      flags[tag] = false;
    } else if (tag == 'strong' || tag == 'em' || tag == 'del' || tag == 'u' || tag == 'mark' || tag == 'sup' || tag == 'sub' || tag == 'kbd') {
      flags[tag] = true;
    }
    last = m.end;
  }
  if (last < raw.length) {
    out.add(InlineHtmlSegment(
      raw.substring(last),
      bold: flags['strong'] ?? false,
      italic: flags['em'] ?? false,
      underline: flags['u'] ?? false,
      mark: flags['mark'] ?? false,
      sup: flags['sup'] ?? false,
      sub: flags['sub'] ?? false,
      kbd: flags['kbd'] ?? false,
    ));
  }
  return out;
}

/// 一个块内联片段：纯文本或安全图片
class InlineBodyPart {
  const InlineBodyPart.text(this.text) : image = null;
  const InlineBodyPart.image(this.image) : text = null;
  final String? text;
  final SafeHtmlImg? image;
}

/// 把一个 `<p>` 或 `<center>` 内部原始内容切分为纯文本片段与安全图片片段（按出现顺序）。
/// 支持 `<img>`（含 `<picture>` 内 `<img>`）与 `<br>`，其余标签交由行内渲染阶段作为文本保留；
/// 未闭合或被拒绝的图片标签会被丢弃而非裸露源码。
List<InlineBodyPart> splitInlineBodyParts(String raw) {
  final out = <InlineBodyPart>[];
  var cursor = 0;
  final tagRe = RegExp(r'<picture\b[\s\S]*?</picture>|<img\b[\s\S]*?/?>', caseSensitive: false);
  for (final m in tagRe.allMatches(raw)) {
    if (m.start > cursor) out.add(InlineBodyPart.text(raw.substring(cursor, m.start)));
    final tag = m.group(0)!;
    SafeHtmlImg? img;
    if (RegExp(r'^<picture\b', caseSensitive: false).hasMatch(tag)) {
      final inner = RegExp(r'<img\b([\s\S]*?)/?>', caseSensitive: false).firstMatch(tag);
      if (inner != null) img = parseSafeHtmlImgTag(inner.group(1)!);
    } else {
      final attrs = tag.replaceFirst(RegExp(r'^<img\b', caseSensitive: false), '').replaceFirst(RegExp(r'/?>$'), '');
      img = parseSafeHtmlImgTag(attrs);
    }
    if (img != null) out.add(InlineBodyPart.image(img));
    cursor = m.end;
  }
  if (cursor < raw.length) out.add(InlineBodyPart.text(raw.substring(cursor)));
  return out;
}
