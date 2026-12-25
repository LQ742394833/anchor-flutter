import 'package:anchor_mobile/domain/docs.dart';

/// Computes a relative POSIX path from directory [fromDir] to [targetRelPath].
String computeRelativeDocPath(String fromDir, String targetRelPath) {
  final fromParts = normalizeDocRelPath(fromDir)
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList();
  final toParts = normalizeDocRelPath(targetRelPath)
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList();

  var common = 0;
  while (common < fromParts.length &&
      common < toParts.length &&
      fromParts[common] == toParts[common]) {
    common++;
  }
  final ups = List<String>.filled(fromParts.length - common, '..');
  final rest = toParts.sublist(common);
  final combined = <String>[...ups, ...rest];
  return combined.isEmpty ? '.' : combined.join('/');
}

/// Resolves a relative link [href] inside a document located at [docRelPath]
/// to a normalized path rooted at the repo (`docs/...` or `attachments/...`).
String? resolveRepoPathFromDocLink(String docRelPath, String href) {
  final trimmed = href.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith('#') ||
      RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(trimmed)) {
    return null;
  }
  final hashIdx = trimmed.indexOf('#');
  final rawPath = hashIdx >= 0 ? trimmed.substring(0, hashIdx) : trimmed;
  if (rawPath.isEmpty) return null;

  final docDir = getParentRelPath(docRelPath);
  final baseSegments = <String>[
    'docs',
    ...docDir.split('/').where((s) => s.isNotEmpty),
  ];

  for (final seg in rawPath.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (baseSegments.isEmpty) return null;
      baseSegments.removeLast();
    } else {
      baseSegments.add(seg);
    }
  }
  return baseSegments.join('/');
}

/// Rewrites relative Markdown links/images inside a moved document whose path
/// changed from [oldDocRelPath] to [newDocRelPath] (adjusting `../` depth for
/// attachments and sibling docs).
String rewriteLinksInsideMovedDoc({
  required String markdown,
  required String oldDocRelPath,
  required String newDocRelPath,
}) {
  final oldDir = getParentRelPath(oldDocRelPath);
  final newDir = getParentRelPath(newDocRelPath);
  if (oldDir == newDir) return markdown;

  final linkRe = RegExp(r'(!?\[[^\]]*\]\()([^)\s]+)(\))');
  return markdown.replaceAllMapped(linkRe, (m) {
    final prefix = m.group(1)!;
    final href = m.group(2)!;
    final suffix = m.group(3)!;

    final hashIdx = href.indexOf('#');
    final fragment = hashIdx >= 0 ? href.substring(hashIdx) : '';
    final resolved = resolveRepoPathFromDocLink(oldDocRelPath, href);
    if (resolved == null) return m.group(0)!;

    final newFromRepoDir = newDir.isEmpty ? 'docs' : 'docs/$newDir';
    final nextRel = computeRelativeDocPath(newFromRepoDir, resolved);
    return '$prefix$nextRel$fragment$suffix';
  });
}

/// Builds a non-colliding duplicate path `<stem>-copy.md`, `<stem>-copy-2.md`, etc.
String buildDuplicateDocRelPath(String relPath, Set<String> existingPaths) {
  final norm = normalizeDocRelPath(relPath);
  final parent = getParentRelPath(norm);
  final base = getBaseName(norm);
  final dotIdx = base.lastIndexOf('.');
  final stem = dotIdx > 0 ? base.substring(0, dotIdx) : base;
  final ext = dotIdx > 0 ? base.substring(dotIdx) : '.md';

  var candidate = joinDocRelPath(parent, '$stem-copy$ext');
  var idx = 2;
  while (existingPaths.contains(candidate)) {
    candidate = joinDocRelPath(parent, '$stem-copy-$idx$ext');
    idx++;
  }
  return candidate;
}
