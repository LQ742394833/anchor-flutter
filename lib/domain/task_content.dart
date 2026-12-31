/// 待办内容摘要派生工具（对齐 PWA 端 `src/domain/taskContent.ts` 的展示口径）。
///
/// 职责：
/// 1. [taskSecondaryPreview]：连续剥离待办 `note` 开头与主标题重复的前段
///    （含完全重合、完整标题 + `· / : / ： / - / |` 分隔符、大小写不敏感、截断前缀、
///    高重合前缀及连续多行重复标题），仅保留有价值的元信息或正文；
/// 2. [markdownFirstPlainLine]：提取 Markdown 正文首行纯文本摘要。
///
/// 纯 Dart 实现，无 Flutter 依赖，便于单测。
library;

import 'dart:math' as math;

final RegExp _leadingSepRe = RegExp(r'^[\s·•‧・|｜/\\\-–—:：,，;；。.、]+');
final RegExp _segmentSepRe = RegExp(r'(?:\s*[·•‧・|｜]\s*|\s+[-–—]\s+|[:：]\s*)');

int _longestCommonPrefixLen(String a, String b) {
  final maxLen = math.min(a.length, b.length);
  var i = 0;
  while (i < maxLen && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i += 1;
  }
  return i;
}

/// 剔除副文本单行开头与主标题重复的前段，仅保留后续元信息或正文。
String _stripDuplicateTitleFromLine(String line, String cleanTitle) {
  if (cleanTitle.isEmpty || line.isEmpty) return line;

  final lineLower = line.toLowerCase();
  final titleLower = cleanTitle.toLowerCase();

  // 1) 首行与标题完全一致，或首行只是标题的更短前缀 -> 整行视为重复
  if (lineLower == titleLower || titleLower.startsWith(lineLower)) {
    return '';
  }

  // 2) 首行以完整标题开头：紧跟分隔符/空白或标题长度 >= 6 时剥离标题与前导分隔符
  if (lineLower.startsWith(titleLower)) {
    final after = line.substring(cleanTitle.length);
    if (_leadingSepRe.hasMatch(after) || cleanTitle.length >= 6) {
      return after.replaceFirst(_leadingSepRe, '').trim();
    }
    return line;
  }

  // 3) 首行按常见分隔符（· / | / - / : / ：）分段：首段是标题前缀或与标题高度重合时，仅保留后续段
  final sepMatch = _segmentSepRe.firstMatch(line);
  if (sepMatch != null && sepMatch.start > 0) {
    final head = line.substring(0, sepMatch.start).trim();
    final headLower = head.toLowerCase();
    final tail = line
        .substring(sepMatch.end)
        .replaceFirst(_leadingSepRe, '')
        .trim();
    final lcp = _longestCommonPrefixLen(headLower, titleLower);
    final minLen = math.min(headLower.length, titleLower.length);
    final headDuplicatesTitle = headLower.length >= 3 &&
        (titleLower.startsWith(headLower) ||
            headLower.startsWith(titleLower) ||
            (lcp >= 4 && minLen > 0 && lcp / minLen >= 0.65));
    if (headDuplicatesTitle) {
      return tail;
    }
  }

  // 4) 无显式分隔符但首行前段与较长主标题高度重合
  final lcp = _longestCommonPrefixLen(lineLower, titleLower);
  if (lcp >= 6 && titleLower.isNotEmpty && lcp / titleLower.length >= 0.65) {
    final after = line.substring(lcp);
    if (after.trim().isEmpty || _leadingSepRe.hasMatch(after)) {
      return after.replaceFirst(_leadingSepRe, '').trim();
    }
  }

  return line;
}

/// 待办卡片副标题摘要：去掉 Markdown 标记并连续剥离与主标题重复的前导行/前缀，
/// 仅保留有效元信息或正文并用 ` · ` 连接；无剩余有效信息时返回 `''`。
String taskSecondaryPreview({required String title, required String note}) {
  final raw = note.trim();
  if (raw.isEmpty) return '';

  final cleanTitle = title.replaceAll(RegExp(r'\s+'), ' ').trim();
  final plainLines = _stripMarkdown(raw)
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (plainLines.isEmpty) return '';

  final rest = <String>[];
  var strippingHead = true;
  for (final line in plainLines) {
    if (strippingHead) {
      final cleaned = _stripDuplicateTitleFromLine(line, cleanTitle);
      if (cleaned.isEmpty) continue;
      rest.add(cleaned);
      strippingHead = false;
    } else {
      rest.add(line);
    }
  }

  return rest.join(' · ').replaceFirst(_leadingSepRe, '').trim();
}

/// 取 Markdown 正文的「第一行纯文本」（对齐 PWA `markdownToPlainText(text).split('\n')[0]`）。
///
/// 用途：复盘页「周期灵感」卡每条随手记只展示首行摘要，过长由外层 `maxLines` 截断。
String markdownFirstPlainLine(String src) {
  final lines = _stripMarkdown(src)
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();
  return lines.isEmpty ? '' : lines.first;
}

/// 轻量 Markdown → 纯文本清洗：去掉标题井号、引用符、列表符号、任务清单勾选框、
/// 行内代码/加粗/斜体/删除线标记与链接语法，保留文字本身。
String _stripMarkdown(String src) {
  var out = src;
  // 图片 ![alt](url) → alt；链接 [text](url) → text
  out = out.replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1) ?? '');
  out = out.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1) ?? '');
  // 行首块级标记：标题 / 引用 / 列表 / 任务清单
  out = out.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true), '');
  out = out.replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '');
  out = out.replaceAll(
    RegExp(r'^\s{0,3}(?:[-*+]|\d+[.、)])\s+(?:\[[ xX]\]\s*)?', multiLine: true),
    '',
  );
  // 强调与行内代码标记
  out = out.replaceAllMapped(RegExp(r'`{1,3}([^`]*)`{1,3}'), (m) => m.group(1) ?? '');
  out = out.replaceAll(RegExp(r'\*\*|\*|__|_|~~'), '');
  return out;
}
