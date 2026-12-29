/// 待办内容摘要派生工具（对齐 PWA 端 `src/domain/taskContent.ts` 的展示口径）。
///
/// 职责：
/// 1. [taskSecondaryPreview]：从待办 `note` 派生「除首行标题外」的单行纯文本摘要，
///    供待办卡片 secondory 行展示，让用户不用点开就大致知道正文写了什么；
/// 2. 首行与 `title` 相同 / 互含时不重复展示，避免单行待办在卡片上出现两遍同样文字。
///
/// 纯 Dart 实现，无 Flutter 依赖，便于单测。
library;

/// 待办卡片副标题摘要：去掉 Markdown 标记后取「除首行标题外」的全部行并用 ` · ` 连接。
///
/// 入参 [title] 为待办标题，[note] 为统一正文（可能为空）。
/// 返回值可能为空串 —— 调用方需自行判断是否渲染副标题行。
String taskSecondaryPreview({required String title, required String note}) {
  final raw = note.trim();
  if (raw.isEmpty) return '';

  final plainLines = _stripMarkdown(raw)
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (plainLines.isEmpty) return '';

  final cleanTitle = title.trim();
  final first = plainLines.first;
  final startsWithTitle = cleanTitle.isNotEmpty &&
      (first == cleanTitle || first.startsWith(cleanTitle) || cleanTitle.startsWith(first));

  final rest = startsWithTitle ? plainLines.skip(1) : plainLines;
  return rest.join(' · ').trim();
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
  out = out.replaceAll(RegExp(r'^\s{0,3}(?:[-*+]|\d+[.、)])\s+(?:\[[ xX]\]\s*)?', multiLine: true), '');
  // 强调与行内代码标记
  out = out.replaceAllMapped(RegExp(r'`{1,3}([^`]*)`{1,3}'), (m) => m.group(1) ?? '');
  out = out.replaceAll(RegExp(r'\*\*|\*|__|_|~~'), '');
  return out;
}
