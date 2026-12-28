import 'package:anchor_mobile/domain/docs.dart';

const String kDocDirPlaceholderName = '.keep';

/// 空目录占位文件的远端内容。
/// Gitee contents API 拒绝空 content（400 `{"messages":["content is empty"]}`），
/// 占位文件必须写入单个换行符，否则补建目录的远端写入必然失败。
const String kDocDirPlaceholderContent = '\n';

/// 计算推送到远端时应写入的文档正文：空正文改写为单个换行，避免 Gitee 拒绝空内容。
String remoteDocContent(String content) =>
    content.isEmpty ? kDocDirPlaceholderContent : content;

/// 新建目录时需写入远端的 `.keep` 占位文件路径（`docs/<dir>/.keep`），按目录层级由外到内排序。
/// 远端仓库无法存放空目录，必须靠占位文件让目录在远端树里存活。
List<String> buildFolderPlaceholderPaths(Iterable<String> missingDirs) {
  final normed = missingDirs
      .map(normalizeDocRelPath)
      .where((d) => d.isNotEmpty)
      .toSet()
      .toList()
    ..sort((a, b) {
      final da = '/'.allMatches(a).length;
      final db = '/'.allMatches(b).length;
      return da != db ? da.compareTo(db) : a.compareTo(b);
    });
  return normed.map((d) => 'docs/$d/$kDocDirPlaceholderName').toList();
}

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

/// Supported image attachment extensions aligned with Anchor PC v1.8.1+.
const Set<String> kImageAttachmentExtensions = <String>{
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.svg',
  '.bmp',
  '.avif',
};

/// Supported image attachment MIME types aligned with Anchor PC v1.8.1+.
const Set<String> kImageAttachmentMimeTypes = <String>{
  'image/png',
  'image/jpeg',
  'image/jpg',
  'image/gif',
  'image/webp',
  'image/svg+xml',
  'image/bmp',
  'image/x-ms-bmp',
  'image/avif',
};

const Set<String> _kNativelyDecodableImageExtensions = <String>{
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
};

const Set<String> _kNativelyDecodableImageMimes = <String>{
  'image/png',
  'image/jpeg',
  'image/jpg',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/x-ms-bmp',
};

String _extractCleanExtension(String pathOrName) {
  var cleaned = pathOrName.trim();
  final qIdx = cleaned.indexOf('?');
  if (qIdx >= 0) cleaned = cleaned.substring(0, qIdx);
  final hIdx = cleaned.indexOf('#');
  if (hIdx >= 0) cleaned = cleaned.substring(0, hIdx);
  final slashIdx = cleaned.lastIndexOf('/');
  final backslashIdx = cleaned.lastIndexOf('\\');
  final sepIdx = slashIdx > backslashIdx ? slashIdx : backslashIdx;
  final base = sepIdx >= 0 ? cleaned.substring(sepIdx + 1) : cleaned;
  final dotIdx = base.lastIndexOf('.');
  if (dotIdx <= 0 || dotIdx == base.length - 1) return '';
  return base.substring(dotIdx).toLowerCase();
}

String _normalizeMime(String? mimeType) {
  if (mimeType == null) return '';
  final base = mimeType.split(';').first.trim().toLowerCase();
  return base;
}

/// Infers canonical MIME type from an image file path/name, or null if unknown.
String? inferImageMimeFromPath(String pathOrName) {
  return switch (_extractCleanExtension(pathOrName)) {
    '.png' => 'image/png',
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.gif' => 'image/gif',
    '.webp' => 'image/webp',
    '.svg' => 'image/svg+xml',
    '.bmp' => 'image/bmp',
    '.avif' => 'image/avif',
    _ => null,
  };
}

/// Returns true if [pathOrName] has a recognized image attachment extension.
bool isImageAttachmentPath(String pathOrName) {
  final ext = _extractCleanExtension(pathOrName);
  return ext.isNotEmpty && kImageAttachmentExtensions.contains(ext);
}

/// Returns true if [mimeType] represents a recognized image attachment MIME type.
bool isImageAttachmentMime(String? mimeType) {
  final norm = _normalizeMime(mimeType);
  if (norm.isEmpty) return false;
  return kImageAttachmentMimeTypes.contains(norm) || norm.startsWith('image/');
}

/// Returns true if an attachment should be treated as an image based on kind, MIME, or path.
bool isImageAttachment({String? pathOrName, String? mimeType, String? kind}) {
  if (kind == 'image') return true;
  if (isImageAttachmentMime(mimeType)) return true;
  if (pathOrName != null && isImageAttachmentPath(pathOrName)) return true;
  return false;
}

/// Returns true if Flutter's built-in raster image codec can natively decode this image.
/// Formats such as `.avif` (`image/avif`) and `.svg` (`image/svg+xml`) return `false`
/// so callers can gracefully fall back to a placeholder card or external viewer.
bool isNativelyDecodableImage({String? pathOrName, String? mimeType}) {
  final normMime = _normalizeMime(mimeType);
  if (normMime.isNotEmpty) {
    if (_kNativelyDecodableImageMimes.contains(normMime)) return true;
    if (normMime == 'image/avif' || normMime == 'image/svg+xml') return false;
  }
  if (pathOrName != null) {
    final ext = _extractCleanExtension(pathOrName);
    if (ext.isNotEmpty) {
      return _kNativelyDecodableImageExtensions.contains(ext);
    }
  }
  return false;
}

/// Returns a short uppercase badge label for graceful image fallback rendering.
String describeImageFallbackLabel({String? pathOrName, String? mimeType}) {
  final normMime = _normalizeMime(mimeType);
  if (normMime == 'image/avif') return 'AVIF';
  if (normMime == 'image/svg+xml') return 'SVG';
  if (normMime == 'image/bmp' || normMime == 'image/x-ms-bmp') return 'BMP';
  if (pathOrName != null) {
    final ext = _extractCleanExtension(pathOrName);
    if (ext.length > 1) return ext.substring(1).toUpperCase();
  }
  return 'IMAGE';
}
