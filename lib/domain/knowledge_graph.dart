import 'dart:math' as math;

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/domain/types.dart';

/// Minimum and maximum mobile camera zoom multipliers (20% ~ 300%).
const double kMinPlanetZoom = 0.2;
const double kMaxPlanetZoom = 3.0;

const double _kGoldenAngle = 2.399963229728653;

/// Celestial archetype classifying a document planet by connectivity and file type.
enum PlanetArchetype {
  /// High-authority hub document with tilted planetary ring.
  gasGiant,

  /// Connected document with an orbiting companion moon.
  terrestrial,

  /// Leaf or isolated document planetoid.
  rocky,

  /// PDF crystal planet with dual calibration rings.
  crystal,
}

/// Immutable document node in the knowledge graph.
class KnowledgeGraphNode {
  const KnowledgeGraphNode({
    required this.path,
    required this.folder,
    required this.title,
    required this.isPdf,
    this.isHtml = false,
    this.updatedAt = 0,
    this.size = 0,
    this.inDegree = 0,
    this.outDegree = 0,
  });

  final String path;
  final String folder;
  final String title;
  final bool isPdf;
  final bool isHtml;
  final int updatedAt;
  final int size;
  final int inDegree;
  final int outDegree;

  int get totalDegree => inDegree + outDegree;

  KnowledgeGraphNode copyWith({
    int? inDegree,
    int? outDegree,
  }) {
    return KnowledgeGraphNode(
      path: path,
      folder: folder,
      title: title,
      isPdf: isPdf,
      isHtml: isHtml,
      updatedAt: updatedAt,
      size: size,
      inDegree: inDegree ?? this.inDegree,
      outDegree: outDegree ?? this.outDegree,
    );
  }
}

/// Directed citation edge between two documents.
class KnowledgeGraphEdge {
  const KnowledgeGraphEdge({
    required this.source,
    required this.target,
    this.weight = 1,
  });

  final String source;
  final String target;
  final int weight;
}

/// Complete knowledge graph snapshot (nodes + directed edges).
class KnowledgeGraph {
  const KnowledgeGraph({
    required this.nodes,
    required this.edges,
  });

  final List<KnowledgeGraphNode> nodes;
  final List<KnowledgeGraphEdge> edges;
}

/// Physical layout state of a single planet in world coordinates.
class PlanetLayoutNode {
  PlanetLayoutNode({
    required this.node,
    required this.seed,
    required this.baseX,
    required this.baseY,
    required this.x,
    required this.y,
    this.vx = 0,
    this.vy = 0,
    required this.radius,
    required this.archetype,
    required this.hasRing,
    required this.ringTilt,
    required this.hasMoon,
    required this.moonSpeed,
    required this.moonPhase,
    required this.driftAmpX,
    required this.driftAmpY,
    required this.driftFreq,
    required this.driftPhase,
    Set<String>? outNeighbors,
    Set<String>? inNeighbors,
  })  : outNeighbors = outNeighbors ?? <String>{},
        inNeighbors = inNeighbors ?? <String>{};

  final KnowledgeGraphNode node;
  final int seed;
  double baseX;
  double baseY;
  double x;
  double y;
  double vx;
  double vy;
  final double radius;
  final PlanetArchetype archetype;
  final bool hasRing;
  final double ringTilt;
  final bool hasMoon;
  final double moonSpeed;
  final double moonPhase;
  final double driftAmpX;
  final double driftAmpY;
  final double driftFreq;
  final double driftPhase;
  final Set<String> outNeighbors;
  final Set<String> inNeighbors;

  String get path => node.path;
  String get folder => node.folder;
  String get title => node.title;
  bool get isPdf => node.isPdf;
  int get inDegree => node.inDegree;
  int get outDegree => node.outDegree;
  int get totalDegree => node.totalDegree;
}

/// Camera viewport state in world coordinates.
class PlanetCameraState {
  const PlanetCameraState({
    required this.x,
    required this.y,
    required this.scale,
  });

  final double x;
  final double y;
  final double scale;
}

/// Deterministic FNV-1a 32-bit hash returning a stable positive seed in `1..100000`.
int hashPathToSeed(String text) {
  var h = 2166136261;
  for (var i = 0; i < text.length; i++) {
    h ^= text.codeUnitAt(i);
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return (h % 100000) + 1;
}

/// Deterministic pseudo-random number in `[0, 1)`.
double seededNoise(int seed) {
  final v = math.sin(seed * 127.1 + 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Non-linear semantic planet scale so planets stay legible when zoomed out
/// and space out cleanly when zoomed in.
double computePlanetVisualScale(double cameraScale) {
  if (cameraScale <= 1.0) {
    return math.pow(math.max(kMinPlanetZoom, cameraScale), -0.18).toDouble();
  }
  return math.pow(cameraScale, -0.58).toDouble();
}

/// Classifies a document's celestial archetype and base radius (`6.8..21.0`).
({
  double radius,
  PlanetArchetype archetype,
  bool hasRing,
  bool hasMoon,
}) classifyPlanetArchetype({
  required bool isPdf,
  required int inDegree,
  required int outDegree,
}) {
  final totalDeg = inDegree + outDegree;
  final weight = inDegree * 2.6 + outDegree * 0.95;
  final radius = math.min(21.0, 6.8 + math.pow(weight, 0.64).toDouble() * 2.35);

  if (isPdf) {
    return (
      radius: radius,
      archetype: PlanetArchetype.crystal,
      hasRing: false,
      hasMoon: false,
    );
  }
  if (inDegree >= 4 || (inDegree >= 2 && weight >= 11.5)) {
    return (
      radius: radius,
      archetype: PlanetArchetype.gasGiant,
      hasRing: true,
      hasMoon: inDegree >= 5,
    );
  }
  if (totalDeg >= 2) {
    return (
      radius: radius,
      archetype: PlanetArchetype.terrestrial,
      hasRing: false,
      hasMoon: true,
    );
  }
  return (
    radius: radius,
    archetype: PlanetArchetype.rocky,
    hasRing: false,
    hasMoon: false,
  );
}

// ── Markdown Link Extraction ─────────────────────────────────────────────────

({String marker, int length})? _matchCodeFenceStart(String line) {
  final trimmed = line.trimLeft();
  if (trimmed.length < 3) return null;
  final first = trimmed[0];
  if (first != '`' && first != '~') return null;
  var count = 0;
  while (count < trimmed.length && trimmed[count] == first) {
    count++;
  }
  if (count < 3) return null;
  // Backtick info strings cannot contain backticks per CommonMark.
  if (first == '`' && trimmed.substring(count).contains('`')) return null;
  return (marker: first, length: count);
}

bool _isCodeFenceClose(String line, ({String marker, int length}) fence) {
  final trimmed = line.trim();
  if (trimmed.length < fence.length) return false;
  for (var i = 0; i < trimmed.length; i++) {
    if (trimmed[i] != fence.marker) return false;
  }
  return true;
}

bool _isImageBracketPrefix(String line, int closeBracketIdx) {
  var depth = 1;
  for (var i = closeBracketIdx - 1; i >= 0; i--) {
    final ch = line[i];
    if (ch == ']') {
      depth++;
    } else if (ch == '[') {
      depth--;
      if (depth == 0) {
        return i > 0 && line[i - 1] == '!';
      }
    }
  }
  return false;
}

int _findLinkCloseParen(String slice) {
  var idx = 0;
  var parenDepth = 0;
  var inAngle = false;
  var quoteChar = '';
  while (idx < slice.length) {
    final ch = slice[idx];
    if (quoteChar.isNotEmpty) {
      if (ch == '\\') {
        idx += 2;
        continue;
      }
      if (ch == quoteChar) quoteChar = '';
      idx++;
      continue;
    }
    if (inAngle) {
      if (ch == '>') inAngle = false;
      idx++;
      continue;
    }
    if (ch == '<' && idx == 0) {
      inAngle = true;
      idx++;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quoteChar = ch;
      idx++;
      continue;
    }
    if (ch == '(') {
      parenDepth++;
    } else if (ch == ')') {
      if (parenDepth == 0) return idx;
      parenDepth--;
    }
    idx++;
  }
  return -1;
}

String _unwrapLinkTarget(String rawInside) {
  final trimmed = rawInside.trim();
  if (trimmed.startsWith('<')) {
    final closeAngle = trimmed.indexOf('>');
    if (closeAngle > 0) {
      return trimmed.substring(1, closeAngle).trim();
    }
  }
  final titleMatch = RegExp(r'''^(.*?)\s+(?:"[^"]*"|'[^']*')\s*$''').firstMatch(trimmed);
  if (titleMatch != null) {
    return (titleMatch.group(1) ?? '').trim();
  }
  return trimmed;
}

String? _resolveRelativeDocTarget(String docRelPath, String rawTarget) {
  var cleaned = rawTarget.trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.startsWith('#') || cleaned.startsWith('/')) return null;
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(cleaned)) return null;

  final hashIdx = cleaned.indexOf('#');
  if (hashIdx >= 0) cleaned = cleaned.substring(0, hashIdx);
  final queryIdx = cleaned.indexOf('?');
  if (queryIdx >= 0) cleaned = cleaned.substring(0, queryIdx);
  cleaned = cleaned.trim();
  if (cleaned.isEmpty) return null;

  try {
    cleaned = Uri.decodeComponent(cleaned);
  } catch (_) {
    // Keep raw target if percent-encoding is malformed.
  }

  cleaned = cleaned.replaceAll('\\', '/');
  final parentDir = getParentRelPath(docRelPath);
  final stack = <String>[
    if (parentDir.isNotEmpty) ...parentDir.split('/'),
  ];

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
  final resolved = normalizeDocRelPath(stack.join('/'));
  if (!isManageableDocPath(resolved)) return null;
  return resolved;
}

/// Extracts relative Markdown document link targets from [markdown] located at [docRelPath].
/// Skips image embeds `![alt](...)`, fenced code blocks, inline code spans, and external URLs.
List<String> extractMarkdownDocTargets(String markdown, String docRelPath) {
  if (markdown.isEmpty) return const <String>[];
  final results = <String>[];
  final lines = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  ({String marker, int length})? fence;

  for (final line in lines) {
    if (fence != null) {
      if (_isCodeFenceClose(line, fence)) fence = null;
      continue;
    }
    final start = _matchCodeFenceStart(line);
    if (start != null) {
      fence = start;
      continue;
    }

    var cursor = 0;
    while (cursor < line.length) {
      if (line[cursor] == '`') {
        var tickCount = 0;
        while (cursor + tickCount < line.length && line[cursor + tickCount] == '`') {
          tickCount++;
        }
        var search = cursor + tickCount;
        var foundEnd = -1;
        while (search < line.length) {
          if (line[search] == '`') {
            var closeTicks = 0;
            while (search + closeTicks < line.length && line[search + closeTicks] == '`') {
              closeTicks++;
            }
            if (closeTicks == tickCount) {
              foundEnd = search + closeTicks;
              break;
            }
            search += closeTicks;
            continue;
          }
          search++;
        }
        cursor = foundEnd >= 0 ? foundEnd : cursor + tickCount;
        continue;
      }

      if (line[cursor] == ']' && cursor + 1 < line.length && line[cursor + 1] == '(') {
        if (!_isImageBracketPrefix(line, cursor)) {
          final closeRel = _findLinkCloseParen(line.substring(cursor + 2));
          if (closeRel >= 0) {
            final rawInside = line.substring(cursor + 2, cursor + 2 + closeRel);
            final rawTarget = _unwrapLinkTarget(rawInside);
            final resolved = _resolveRelativeDocTarget(docRelPath, rawTarget);
            if (resolved != null) {
              results.add(resolved);
            }
            cursor += 2 + closeRel + 1;
            continue;
          }
        }
      }
      cursor++;
    }
  }
  return results;
}

// ── Graph Building ───────────────────────────────────────────────────────────

/// Builds a directed [KnowledgeGraph] from [docsTree], cached Markdown contents
/// [docContentsByPath], and optional fallback [linkIndex].
KnowledgeGraph buildKnowledgeGraph({
  required List<DocEntry> docsTree,
  Map<String, String> docContentsByPath = const <String, String>{},
  Map<String, List<String>> linkIndex = const <String, List<String>>{},
}) {
  final docMap = <String, DocEntry>{};
  final lowerToCanonical = <String, String>{};

  for (final entry in docsTree) {
    if (entry.isDir) continue;
    final norm = normalizeDocRelPath(entry.relPath);
    if (!isManageableDocPath(norm)) continue;
    docMap[norm] = entry;
    lowerToCanonical.putIfAbsent(norm.toLowerCase(), () => norm);
  }

  final normalizedContents = <String, String>{};
  for (final e in docContentsByPath.entries) {
    normalizedContents[normalizeDocRelPath(e.key)] = e.value;
  }

  final edgeWeights = <String, int>{};
  final outCounts = <String, int>{};
  final inCounts = <String, int>{};

  final sortedPaths = docMap.keys.toList()..sort();
  for (final sourcePath in sortedPaths) {
    final List<String> rawTargets;
    final content = normalizedContents[sourcePath];
    if (content != null) {
      rawTargets = extractMarkdownDocTargets(content, sourcePath);
    } else if (linkIndex.containsKey(sourcePath)) {
      rawTargets = linkIndex[sourcePath]!
          .map(normalizeDocRelPath)
          .where((t) => t.isNotEmpty)
          .toList();
    } else {
      rawTargets = const <String>[];
    }

    for (final target in rawTargets) {
      final canonical = docMap.containsKey(target)
          ? target
          : lowerToCanonical[target.toLowerCase()];
      if (canonical == null || canonical == sourcePath) continue;
      final key = '$sourcePath\u0000$canonical';
      edgeWeights[key] = (edgeWeights[key] ?? 0) + 1;
    }
  }

  final edges = <KnowledgeGraphEdge>[];
  final sortedEdgeKeys = edgeWeights.keys.toList()..sort();
  for (final key in sortedEdgeKeys) {
    final sep = key.indexOf('\u0000');
    final source = key.substring(0, sep);
    final target = key.substring(sep + 1);
    final weight = edgeWeights[key]!;
    edges.add(KnowledgeGraphEdge(source: source, target: target, weight: weight));
    outCounts[source] = (outCounts[source] ?? 0) + 1;
    inCounts[target] = (inCounts[target] ?? 0) + 1;
  }

  final nodes = sortedPaths.map((path) {
    final entry = docMap[path]!;
    return KnowledgeGraphNode(
      path: path,
      folder: getParentRelPath(path),
      title: stripDocExtension(getBaseName(path)),
      isPdf: isPdfDocPath(path),
      isHtml: isHtmlDocPath(path),
      updatedAt: entry.updatedAt,
      size: entry.size,
      inDegree: inCounts[path] ?? 0,
      outDegree: outCounts[path] ?? 0,
    );
  }).toList();

  return KnowledgeGraph(nodes: nodes, edges: edges);
}

// ── Force-Directed Layout ────────────────────────────────────────────────────

/// Runs a deterministic force-directed layout for [nodes] and [edges] over [steps]
/// iterations (default 120), using spatial hash bucketing above 80 nodes so 300+
/// planets converge smoothly and evenly.
List<PlanetLayoutNode> layoutKnowledgePlanets(
  List<KnowledgeGraphNode> nodes,
  List<KnowledgeGraphEdge> edges, {
  int steps = 120,
}) {
  if (nodes.isEmpty) return const <PlanetLayoutNode>[];

  final ordered = List<KnowledgeGraphNode>.from(nodes)
    ..sort((a, b) => a.path.compareTo(b.path));
  final count = ordered.length;
  final spacing = 72.0 + math.min(24.0, math.sqrt(count) * 1.15);
  final approxRadius = math.max(160.0, 110.0 + math.sqrt(math.max(1, count)) * 88.0);

  final layoutNodes = <PlanetLayoutNode>[];
  final nodeMap = <String, PlanetLayoutNode>{};

  for (var idx = 0; idx < count; idx++) {
    final raw = ordered[idx];
    final seed = hashPathToSeed(raw.path);
    final spec = classifyPlanetArchetype(
      isPdf: raw.isPdf,
      inDegree: raw.inDegree,
      outDegree: raw.outDegree,
    );

    double baseX = 0;
    double baseY = 0;
    if (count > 1) {
      final angle = idx * _kGoldenAngle;
      final ring = 58.0 + math.sqrt(idx + 1) * spacing;
      baseX = math.cos(angle) * ring * 1.12;
      baseY = math.sin(angle) * ring * 0.92;
    }

    final ln = PlanetLayoutNode(
      node: raw,
      seed: seed,
      baseX: baseX,
      baseY: baseY,
      x: baseX,
      y: baseY,
      radius: spec.radius,
      archetype: spec.archetype,
      hasRing: spec.hasRing,
      ringTilt: -0.38 + (seededNoise(seed * 5) - 0.5) * 0.52,
      hasMoon: spec.hasMoon,
      moonSpeed: 0.45 + seededNoise(seed * 9) * 0.45,
      moonPhase: seededNoise(seed * 17) * math.pi * 2,
      driftAmpX: 3.2 + seededNoise(seed * 19) * 4.4,
      driftAmpY: 2.6 + seededNoise(seed * 23) * 3.8,
      driftFreq: 0.32 + seededNoise(seed * 29) * 0.32,
      driftPhase: seededNoise(seed * 31) * math.pi * 2,
    );
    layoutNodes.add(ln);
    nodeMap[raw.path] = ln;
  }

  for (final edge in edges) {
    final src = nodeMap[edge.source];
    final dst = nodeMap[edge.target];
    if (src != null && dst != null && src != dst) {
      src.outNeighbors.add(dst.path);
      dst.inNeighbors.add(src.path);
    }
  }

  if (count <= 1 || steps <= 0) return layoutNodes;

  final useGrid = count > 80;
  const cellSize = 360.0;
  const gridOffset = 16384;
  const gridStride = 32768;
  const halfNeighbors = <(int, int)>[
    (1, 0),
    (-1, 1),
    (0, 1),
    (1, 1),
  ];

  void applyPairRepulsion(PlanetLayoutNode a, PlanetLayoutNode b, double alpha) {
    var dx = b.baseX - a.baseX;
    var dy = b.baseY - a.baseY;
    var distSq = dx * dx + dy * dy;
    if (distSq < 1.0) {
      dx = 0.8;
      dy = 0.6;
      distSq = 1.0;
    }
    const cutoff = 640.0;
    if (distSq > cutoff * cutoff) return;
    final dist = math.sqrt(distSq);
    var force = (12000.0 * alpha) / distSq;
    final spanA = a.radius * (a.hasRing ? 1.75 : 1.15);
    final spanB = b.radius * (b.hasRing ? 1.75 : 1.15);
    final minGap = spanA + spanB + 118.0;
    if (dist < minGap) {
      force += (minGap - dist) * 0.24 * alpha;
    }
    final fx = (dx / dist) * force;
    final fy = (dy / dist) * force;
    a.vx -= fx * 1.1;
    a.vy -= fy * 0.94;
    b.vx += fx * 1.1;
    b.vy += fy * 0.94;
  }

  var alpha = 1.0;
  final softEnvelope = approxRadius * 0.85;

  for (var step = 0; step < steps; step++) {
    if (alpha <= 0.002) break;

    if (useGrid) {
      final grid = <int, List<PlanetLayoutNode>>{};
      for (final node in layoutNodes) {
        final gx = (node.baseX / cellSize).floor() + gridOffset;
        final gy = (node.baseY / cellSize).floor() + gridOffset;
        final key = gx * gridStride + gy;
        (grid[key] ??= <PlanetLayoutNode>[]).add(node);
      }
      for (final entry in grid.entries) {
        final key = entry.key;
        final bucket = entry.value;
        for (var i = 0; i < bucket.length; i++) {
          for (var j = i + 1; j < bucket.length; j++) {
            applyPairRepulsion(bucket[i], bucket[j], alpha);
          }
        }
        final gx = key ~/ gridStride;
        final gy = key - gx * gridStride;
        for (final (ox, oy) in halfNeighbors) {
          final other = grid[(gx + ox) * gridStride + (gy + oy)];
          if (other == null) continue;
          for (var i = 0; i < bucket.length; i++) {
            for (var j = 0; j < other.length; j++) {
              applyPairRepulsion(bucket[i], other[j], alpha);
            }
          }
        }
      }
    } else {
      for (var i = 0; i < count; i++) {
        for (var j = i + 1; j < count; j++) {
          applyPairRepulsion(layoutNodes[i], layoutNodes[j], alpha);
        }
      }
    }

    for (final edge in edges) {
      final src = nodeMap[edge.source];
      final dst = nodeMap[edge.target];
      if (src == null || dst == null || src == dst) continue;
      final dx = dst.baseX - src.baseX;
      final dy = dst.baseY - src.baseY;
      final dist = math.sqrt(dx * dx + dy * dy);
      final safeDist = dist == 0 ? 1.0 : dist;
      final degreeSpread =
          math.min(96.0, (src.outNeighbors.length + dst.inNeighbors.length) * 4.5);
      final ideal = 225.0 + (src.radius + dst.radius) * 2.4 + degreeSpread;
      final pull = (safeDist - ideal) * 0.018 * alpha;
      final fx = (dx / safeDist) * pull;
      final fy = (dy / safeDist) * pull;
      src.vx += fx;
      src.vy += fy;
      dst.vx -= fx;
      dst.vy -= fy;
    }

    for (final node in layoutNodes) {
      final cdx = -node.baseX;
      final cdy = -node.baseY;
      final centerDist = math.sqrt(cdx * cdx + cdy * cdy);
      final gravityK = centerDist > softEnvelope ? 0.0072 : 0.0016;
      node.vx += cdx * gravityK * alpha;
      node.vy += cdy * gravityK * alpha;
      node.vx *= 0.78;
      node.vy *= 0.78;
      node.baseX += node.vx;
      node.baseY += node.vy;
    }

    alpha *= 0.975;
  }

  for (final node in layoutNodes) {
    node.x = node.baseX;
    node.y = node.baseY;
  }

  return layoutNodes;
}

// ── Camera & Geometry Helpers ────────────────────────────────────────────────

/// Computes a fit-all camera framing all [nodes] within the viewport.
///
/// [insetTop] / [insetBottom] / [insetLeft] / [insetRight] 为被顶栏、底部信息卡、
/// 缩放条等悬浮控件遮挡的屏幕内边距（逻辑像素）。包围盒中心会映射到扣除遮挡后的
/// **可见区域中心**，而不是整个画布中心，避免点击「回到中心」后图谱整体偏上/偏下。
PlanetCameraState computeFitAllCamera(
  List<PlanetLayoutNode> nodes,
  double viewportWidth,
  double viewportHeight, {
  double insetTop = 0,
  double insetBottom = 0,
  double insetLeft = 0,
  double insetRight = 0,
}) {
  if (nodes.isEmpty || viewportWidth <= 0 || viewportHeight <= 0) {
    return const PlanetCameraState(x: 0, y: 0, scale: 0.92);
  }
  var minX = double.infinity;
  var maxX = double.negativeInfinity;
  var minY = double.infinity;
  var maxY = double.negativeInfinity;

  for (final n in nodes) {
    final pad = n.radius + (n.hasRing ? 28.0 : 16.0);
    if (n.baseX - pad < minX) minX = n.baseX - pad;
    if (n.baseX + pad > maxX) maxX = n.baseX + pad;
    if (n.baseY - pad < minY) minY = n.baseY - pad;
    if (n.baseY + pad > maxY) maxY = n.baseY + pad;
  }

  final worldW = math.max(240.0, maxX - minX + 160.0);
  final worldH = math.max(200.0, maxY - minY + 160.0);
  final usableW = math.max(160.0, viewportWidth - insetLeft - insetRight - 40.0);
  final usableH = math.max(140.0, viewportHeight - insetTop - insetBottom - 40.0);
  final rawScale = math.min(usableW / worldW, usableH / worldH);
  final scale = rawScale.clamp(kMinPlanetZoom, 1.25).toDouble();

  // 可见区域中心（扣除顶栏 / 底部控件遮挡）；相机把包围盒中心落在该点
  final centerX = insetLeft + (viewportWidth - insetLeft - insetRight) / 2;
  final centerY = insetTop + (viewportHeight - insetTop - insetBottom) / 2;
  return PlanetCameraState(
    x: (minX + maxX) / 2 + (viewportWidth / 2 - centerX) / scale,
    y: (minY + maxY) / 2 + (viewportHeight / 2 - centerY) / scale,
    scale: scale,
  );
}

/// Computes the quadratic Bezier control point for a route between two planets.
({double cx, double cy}) computeArcControlPoint(
  double x0,
  double y0,
  double x1,
  double y1,
  bool isMutual,
) {
  final mx = (x0 + x1) / 2;
  final my = (y0 + y1) / 2;
  final dx = x1 - x0;
  final dy = y1 - y0;
  final len = math.sqrt(dx * dx + dy * dy);
  final safeLen = len == 0 ? 1.0 : len;
  final nx = -dy / safeLen;
  final ny = dx / safeLen;
  final bend = isMutual ? math.min(30.0, safeLen * 0.16) : math.min(18.0, safeLen * 0.09);
  return (cx: mx + nx * bend, cy: my + ny * bend);
}

/// Samples a quadratic Bezier curve at `u` in `[0, 1]` with unit tangent vector.
({double x, double y, double ux, double uy}) sampleQuadraticBezier(
  double x0,
  double y0,
  double cx,
  double cy,
  double x1,
  double y1,
  double u,
) {
  final inv = 1.0 - u;
  final x = inv * inv * x0 + 2 * inv * u * cx + u * u * x1;
  final y = inv * inv * y0 + 2 * inv * u * cy + u * u * y1;
  final tx = 2 * inv * (cx - x0) + 2 * u * (x1 - cx);
  final ty = 2 * inv * (cy - y0) + 2 * u * (y1 - cy);
  final len = math.sqrt(tx * tx + ty * ty);
  final safeLen = len == 0 ? 1.0 : len;
  return (x: x, y: y, ux: tx / safeLen, uy: ty / safeLen);
}
