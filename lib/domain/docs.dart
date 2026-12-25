import 'package:anchor_mobile/domain/types.dart';

String normalizeDocRelPath(String raw) {
  return raw
      .trim()
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'^/+|/+$'), '')
      .replaceAll(RegExp(r'/{2,}'), '/');
}

String getParentRelPath(String relPath) {
  final norm = normalizeDocRelPath(relPath);
  final idx = norm.lastIndexOf('/');
  return idx == -1 ? '' : norm.substring(0, idx);
}

String getBaseName(String relPath) {
  final norm = normalizeDocRelPath(relPath);
  final idx = norm.lastIndexOf('/');
  return idx == -1 ? norm : norm.substring(idx + 1);
}

String stripMdExtension(String name) => name.replaceFirst(RegExp(r'\.(?:md|markdown)$', caseSensitive: false), '');

String stripDocExtension(String name) =>
    name.replaceFirst(RegExp(r'\.(?:md|markdown|pdf|html?)$', caseSensitive: false), '');

String joinDocRelPath(String parentDir, String name) {
  final p = normalizeDocRelPath(parentDir);
  final n = normalizeDocRelPath(name);
  if (p.isEmpty) return n;
  if (n.isEmpty) return p;
  return '$p/$n';
}

class DocTreeNode {
  DocTreeNode({required this.entry, List<DocTreeNode>? children}) : children = children ?? <DocTreeNode>[];

  final DocEntry entry;
  final List<DocTreeNode> children;
}

List<DocTreeNode> buildDocTree(
  List<DocEntry> entries, {
  String sortBy = 'manual',
  Map<String, List<String>>? docOrder,
}) {
  final nodeMap = <String, DocTreeNode>{};
  final roots = <DocTreeNode>[];

  for (final entry in entries) {
    nodeMap[entry.relPath] = DocTreeNode(entry: entry);
  }
  for (final entry in entries) {
    final node = nodeMap[entry.relPath]!;
    final parentPath = getParentRelPath(entry.relPath);
    final parent = parentPath.isNotEmpty ? nodeMap[parentPath] : null;
    if (parent != null) {
      parent.children.add(node);
    } else {
      roots.add(node);
    }
  }

  void sortList(List<DocTreeNode> list, String parentPath) {
    final saved = sortBy == 'manual' && docOrder != null ? docOrder[parentPath] : null;
    final rankMap = <String, int>{};
    if (saved != null) {
      for (var i = 0; i < saved.length; i++) {
        rankMap.putIfAbsent(saved[i], () => i);
      }
    }
    list.sort((a, b) {
      if (a.entry.isDir != b.entry.isDir) return a.entry.isDir ? -1 : 1;
      if (sortBy == 'manual' && rankMap.isNotEmpty) {
        final ra = rankMap[a.entry.name];
        final rb = rankMap[b.entry.name];
        if (ra != null && rb != null && ra != rb) return ra.compareTo(rb);
        if (ra != null && rb == null) return -1;
        if (ra == null && rb != null) return 1;
      }
      if (sortBy == 'updated' && !a.entry.isDir && b.entry.updatedAt != a.entry.updatedAt) {
        return b.entry.updatedAt.compareTo(a.entry.updatedAt);
      }
      return a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase());
    });
    for (final n in list) {
      if (n.children.isNotEmpty) sortList(n.children, n.entry.relPath);
    }
  }

  sortList(roots, '');
  return roots;
}
