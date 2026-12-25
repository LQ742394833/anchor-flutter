import 'package:anchor_mobile/domain/docs.dart';

const double kDirEdgeRatio = 0.2;

sealed class DropZone {
  const DropZone();
  Map<String, dynamic> toJson();
}

class DropZoneInside extends DropZone {
  const DropZoneInside(this.dirRelPath);
  final String dirRelPath;

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': 'inside',
        'dirRelPath': dirRelPath,
      };
}

class DropZoneSibling extends DropZone {
  const DropZoneSibling({
    required this.kind,
    required this.targetRelPath,
    required this.parentDir,
  });

  final String kind; // 'before' | 'after'
  final String targetRelPath;
  final String parentDir;

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind,
        'targetRelPath': targetRelPath,
        'parentDir': parentDir,
      };
}

/// Resolves knowledge-base drag-and-drop drop zone intent, matching `src/domain/docDrag.ts`.
DropZone? resolveDropZone({
  required String srcRelPath,
  required bool srcIsDir,
  required String targetRelPath,
  required bool targetIsDir,
  required double ratio,
}) {
  if (srcRelPath == targetRelPath) return null;
  if (srcIsDir && targetRelPath.startsWith('$srcRelPath/')) return null;

  final clamped = ratio.clamp(0.0, 1.0);
  final targetParent = getParentRelPath(targetRelPath);

  if (targetIsDir) {
    // Directories always accept files directly inside; directories use 20%/60%/20% bands.
    if (!srcIsDir) {
      return DropZoneInside(targetRelPath);
    }
    if (clamped < kDirEdgeRatio) {
      return DropZoneSibling(kind: 'before', targetRelPath: targetRelPath, parentDir: targetParent);
    }
    if (clamped > 1.0 - kDirEdgeRatio) {
      return DropZoneSibling(kind: 'after', targetRelPath: targetRelPath, parentDir: targetParent);
    }
    return DropZoneInside(targetRelPath);
  }

  // Target is a file: if dragging a dir over a file, only allow sibling reorder in same kind? No,
  // files split 50/50 before/after.
  if (srcIsDir) {
    return DropZoneInside(targetParent);
  }
  return DropZoneSibling(
    kind: clamped < 0.5 ? 'before' : 'after',
    targetRelPath: targetRelPath,
    parentDir: targetParent,
  );
}

String dropZoneKey(DropZone? zone) {
  if (zone == null) return '';
  return switch (zone) {
    DropZoneInside(:final dirRelPath) => 'in:$dirRelPath',
    DropZoneSibling(:final kind, :final targetRelPath) => '$kind:$targetRelPath',
  };
}
