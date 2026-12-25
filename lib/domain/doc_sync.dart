import 'package:anchor_mobile/domain/docs.dart';

const String kDocDirPlaceholderName = '.keep';

String formatConflictStamp([DateTime? now]) {
  final d = now ?? DateTime.now();
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${d.year}${p2(d.month)}${p2(d.day)}-${p2(d.hour)}${p2(d.minute)}${p2(d.second)}';
}

String buildConflictCopyRelPath(
  String docRelPath, {
  DateTime? now,
  List<String> existingRelPaths = const <String>[],
}) {
  final norm = normalizeDocRelPath(docRelPath);
  final parent = getParentRelPath(norm);
  final base = getBaseName(norm);
  final stem = stripMdExtension(base);
  final stamp = formatConflictStamp(now);
  final lowerExisting = existingRelPaths.map((p) => normalizeDocRelPath(p).toLowerCase()).toSet();

  for (var i = 1; i <= 1000; i++) {
    final suffix = i == 1 ? '' : '-$i';
    final candidateName = '$stem.conflict-$stamp$suffix.md';
    final candidate = joinDocRelPath(parent, candidateName);
    if (!lowerExisting.contains(candidate.toLowerCase())) {
      return candidate;
    }
  }
  return joinDocRelPath(parent, '$stem.conflict-$stamp-${DateTime.now().millisecondsSinceEpoch}.md');
}

bool isMarkdownDocPath(String relPath) => RegExp(r'\.(?:md|markdown)$', caseSensitive: false).hasMatch(relPath);
bool isHtmlDocPath(String relPath) => RegExp(r'\.html?$', caseSensitive: false).hasMatch(relPath);
bool isPdfDocPath(String relPath) => RegExp(r'\.pdf$', caseSensitive: false).hasMatch(relPath);

bool isManageableDocPath(String relPath) {
  final norm = normalizeDocRelPath(relPath);
  if (norm.isEmpty || norm.toLowerCase() == 'meta.json') return false;
  return isMarkdownDocPath(norm) || isHtmlDocPath(norm) || isPdfDocPath(norm);
}

String buildAttachmentLinkFromDoc(String docRelPath, String attachmentRelPath) {
  final normDoc = normalizeDocRelPath(docRelPath);
  final normAtt = normalizeDocRelPath(attachmentRelPath);
  final depth = normDoc.isEmpty ? 1 : normDoc.split('/').length;
  return '${'../' * depth}$normAtt';
}

String? resolveDocAssetRelPath(String docRelPath, String rawSrc) {
  var cleaned = rawSrc.trim();
  if (cleaned.startsWith('<') && cleaned.endsWith('>')) {
    cleaned = cleaned.substring(1, cleaned.length - 1).trim();
  }
  final spaceIdx = cleaned.indexOf(' ');
  if (spaceIdx > 0) cleaned = cleaned.substring(0, spaceIdx);
  cleaned = cleaned.replaceAll('\\', '/');
  if (cleaned.isEmpty || RegExp(r'^(?:https?:|data:|blob:|mailto:|#)', caseSensitive: false).hasMatch(cleaned)) {
    return null;
  }
  if (cleaned.startsWith('/')) return null;

  final normDoc = normalizeDocRelPath(docRelPath);
  final parentDir = getParentRelPath(normDoc);
  // Start inside `docs/<parentDir>`
  final stack = <String>['docs', if (parentDir.isNotEmpty) ...parentDir.split('/')];
  for (final seg in cleaned.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (stack.isEmpty) return null;
      stack.removeLast();
    } else {
      stack.add(seg);
    }
  }
  if (stack.isEmpty) return null;
  final full = stack.join('/');
  if (full.startsWith('attachments/')) return full;
  if (full.startsWith('docs/')) return full.substring('docs/'.length);
  return full;
}
