import 'dart:math' as math;

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/knowledge_graph.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/sheets/doc_reader_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class KnowledgePlanetPage extends ConsumerStatefulWidget {
  const KnowledgePlanetPage({super.key});

  @override
  ConsumerState<KnowledgePlanetPage> createState() => _KnowledgePlanetPageState();
}

class _KnowledgePlanetPageState extends ConsumerState<KnowledgePlanetPage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  double _elapsedSec = 0;

  Map<String, String> _docContents = const <String, String>{};
  KnowledgeGraph _graph = const KnowledgeGraph(
    nodes: <KnowledgeGraphNode>[],
    edges: <KnowledgeGraphEdge>[],
  );
  List<PlanetLayoutNode> _layoutNodes = const <PlanetLayoutNode>[];
  Map<String, PlanetLayoutNode> _nodeMap = const <String, PlanetLayoutNode>{};
  Set<String> _mutualEdgeKeys = const <String>{};

  // Camera state
  double _camX = 0;
  double _camY = 0;
  double _camScale = 0.85;
  bool _hasFittedInitial = false;
  Size _viewportSize = Size.zero;

  // Smooth fly-to animation target
  double? _targetCamX;
  double? _targetCamY;
  double? _targetCamScale;

  // Pan inertia velocity (screen px/s)
  Offset _panVelocity = Offset.zero;

  // Gesture baseline
  double _gestureStartScale = 1.0;
  Offset _lastFocalPoint = Offset.zero;

  // UI toggles & state
  String? _selectedPath;
  bool _orbitMotion = true;
  bool _hideOrphans = false;
  bool _loadingInitial = true;
  bool _scanning = false;
  bool _scanCancelled = false;
  double _scanPulseSec = 0;
  int _scanDone = 0;
  int _scanTotal = 0;

  /// 当前是否已放开横屏（知识星球是全应用唯一允许横屏的页面）
  bool _landscapeEnabled = false;

  /// 顶栏容器 key：用于测量实际高度，作为「回到中心」计算可见区域时的顶部遮挡
  final GlobalKey _topBarKey = GlobalKey();

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _searchCtrl.addListener(_onSearchChanged);
    _loadInitialGraph();
    // 进入页面即放开横竖屏（默认仍由系统保持竖屏，只有用户点「切换横屏」才真的转）
    _applyOrientation(landscape: false, allowLandscape: true);
  }

  @override
  void dispose() {
    // 离开页面必须恢复全局竖屏限制，否则其他页签会被转动成横屏
    _applyOrientation(landscape: false, allowLandscape: false);
    _ticker.dispose();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// 搜索框内容变化（含程序清空）统一走监听刷新，保证下拉浮层随输入即时显示/收起
  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  /// 设置系统屏幕方向：
  /// - [allowLandscape] = false → 恢复全局仅竖屏（离开本页时调用）
  /// - [allowLandscape] = true，[landscape] = true → 锁横屏（左右都允许）
  /// - [allowLandscape] = true，[landscape] = false → 放开四方向，随系统重力感应
  Future<void> _applyOrientation({required bool landscape, required bool allowLandscape}) async {
    if (!allowLandscape) {
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
      return;
    }
    if (landscape) {
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      return;
    }
    await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  /// 顶栏「切换横屏 / 恢复竖屏」：切到横屏后视口尺寸变化由 LayoutBuilder 触发全图重排
  Future<void> _toggleLandscape() async {
    final next = !_landscapeEnabled;
    setState(() => _landscapeEnabled = next);
    await _applyOrientation(landscape: next, allowLandscape: true);
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;

    var needsRepaint = false;

    if (_orbitMotion && _layoutNodes.isNotEmpty) {
      _elapsedSec += dt;
      needsRepaint = true;
    }

    if (_scanning) {
      _scanPulseSec += dt;
      needsRepaint = true;
    }

    // Smooth camera fly-to interpolation
    if (_targetCamX != null && _targetCamY != null && _targetCamScale != null) {
      final k = 1.0 - math.exp(-dt * 9.5);
      _camX += (_targetCamX! - _camX) * k;
      _camY += (_targetCamY! - _camY) * k;
      _camScale += (_targetCamScale! - _camScale) * k;
      if ((_targetCamX! - _camX).abs() < 0.35 &&
          (_targetCamY! - _camY).abs() < 0.35 &&
          (_targetCamScale! - _camScale).abs() < 0.002) {
        _camX = _targetCamX!;
        _camY = _targetCamY!;
        _camScale = _targetCamScale!;
        _targetCamX = null;
        _targetCamY = null;
        _targetCamScale = null;
      }
      needsRepaint = true;
    } else if (_panVelocity.distance > 12.0) {
      // Pan inertia decay
      _camX -= (_panVelocity.dx * dt) / _camScale;
      _camY -= (_panVelocity.dy * dt) / _camScale;
      final damp = math.exp(-dt * 6.5);
      _panVelocity = _panVelocity * damp;
      if (_panVelocity.distance <= 12.0) {
        _panVelocity = Offset.zero;
      }
      needsRepaint = true;
    }

    if (needsRepaint && mounted) {
      setState(() {});
    }
  }

  Future<void> _loadInitialGraph() async {
    final cached = await ref.read(workbenchProvider.notifier).loadAllCachedDocContents();
    if (!mounted) return;
    _docContents = cached;
    _rebuildGraph(fitCamera: true);
    setState(() => _loadingInitial = false);
  }

  Future<void> _scanFullLibrary(AnchorStrings s) async {
    if (_scanning) {
      _scanCancelled = true;
      return;
    }
    final notifier = ref.read(workbenchProvider.notifier);
    setState(() {
      _scanning = true;
      _scanCancelled = false;
      _scanPulseSec = 0;
      _scanDone = 0;
      _scanTotal = 0;
    });
    var wasRateLimited = false;
    var wasCancelled = false;
    var usedArchive = false;
    var summaryFetched = 0;
    var summaryRemaining = 0;
    try {
      final allContents = await notifier.indexAllDocsForGraph(
        isCancelled: () => _scanCancelled || !mounted,
        onArchiveComplete: (_) => usedArchive = true,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _scanDone = done;
            _scanTotal = total;
          });
        },
        onSummary: ({
          required int fetchedCount,
          required int failedCount,
          required int remainingCount,
          required bool rateLimited,
          required bool cancelled,
        }) {
          wasRateLimited = rateLimited;
          wasCancelled = cancelled;
          summaryFetched = fetchedCount;
          summaryRemaining = remainingCount;
        },
      );
      if (!mounted) return;
      _docContents = allContents;
      _rebuildGraph(fitCamera: false);
      if (wasRateLimited) {
        notifier.showToast(
          s.t(
            '远端接口触发限流已暂停，请 1 分钟后继续扫描',
            'Remote rate limit reached; paused. Please resume scanning in 1 minute.',
          ),
          isError: true,
        );
      } else if (wasCancelled) {
        notifier.showToast(
          s.t(
            '已暂停扫描（本次补全 $summaryFetched 篇，剩余 $summaryRemaining 篇）',
            'Scan paused ($summaryFetched fetched, $summaryRemaining remaining)',
          ),
        );
      } else if (!usedArchive) {
        notifier.showToast(
          s.t(
            '全库扫描完成 · ${_graph.nodes.length} 颗星球 · ${_graph.edges.length} 条航线',
            'Library scanned · ${_graph.nodes.length} planets · ${_graph.edges.length} routes',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _scanning = false;
          _scanCancelled = false;
        });
      }
    }
  }

  void _rebuildGraph({required bool fitCamera}) {
    final wbState = ref.read(workbenchProvider);
    final graph = buildKnowledgeGraph(
      docsTree: wbState.docsTree,
      docContentsByPath: _docContents,
      linkIndex: wbState.syncState.linkIndex,
    );
    final layout = layoutKnowledgePlanets(graph.nodes, graph.edges, steps: 120);
    final map = <String, PlanetLayoutNode>{
      for (final n in layout) n.path: n,
    };

    final directedKeys = <String>{
      for (final e in graph.edges) '${e.source}\u0000${e.target}',
    };
    final mutual = <String>{};
    for (final e in graph.edges) {
      if (directedKeys.contains('${e.target}\u0000${e.source}')) {
        mutual.add('${e.source}\u0000${e.target}');
      }
    }

    _graph = graph;
    _layoutNodes = layout;
    _nodeMap = map;
    _mutualEdgeKeys = mutual;

    if (_selectedPath != null && !_nodeMap.containsKey(_selectedPath)) {
      _selectedPath = null;
    }

    if (fitCamera && _viewportSize.width > 0 && _viewportSize.height > 0) {
      _fitAll(animated: false);
      _hasFittedInitial = true;
    }
  }

  List<PlanetLayoutNode> get _visibleNodes {
    if (!_hideOrphans) return _layoutNodes;
    return _layoutNodes.where((n) => n.totalDegree > 0).toList();
  }

  /// 尚未缓存正文的 Markdown 文档星球数量（对齐 PWA `uncachedMdPaths.length`）：
  /// 副标题里的「K 篇待扫描」据此显示，0 时隐藏
  int get _uncachedMdCount {
    var count = 0;
    for (final n in _graph.nodes) {
      if (isMarkdownDocPath(n.path) && !_docContents.containsKey(n.path)) count++;
    }
    return count;
  }

  /// 计算当前可见区域的遮挡内边距：顶部是悬浮顶栏（含安全区与 8px 外边距），
  /// 底部是常驻缩放条（约 66）或选中星球时的信息卡（约 190）。
  ({double top, double bottom}) _fitInsets() {
    final box = _topBarKey.currentContext?.findRenderObject() as RenderBox?;
    // v1.9.5：新顶栏是贴顶全宽玻璃条，key 挂在最外层 Container 上，高度已包含状态栏安全区
    final barHeight = (box != null && box.hasSize) ? box.size.height : 108.0;
    return (
      top: barHeight + 8,
      bottom: _selectedPath != null ? 190.0 : 66.0,
    );
  }

  void _fitAll({bool animated = true}) {
    final targets = _visibleNodes.isNotEmpty ? _visibleNodes : _layoutNodes;
    final insets = _fitInsets();
    final cam = computeFitAllCamera(
      targets,
      _viewportSize.width,
      _viewportSize.height,
      insetTop: insets.top,
      insetBottom: insets.bottom,
    );
    _panVelocity = Offset.zero;
    if (animated) {
      _targetCamX = cam.x;
      _targetCamY = cam.y;
      _targetCamScale = cam.scale;
    } else {
      _targetCamX = null;
      _targetCamY = null;
      _targetCamScale = null;
      _camX = cam.x;
      _camY = cam.y;
      _camScale = cam.scale;
    }
    setState(() {});
  }

  void _flyToNode(PlanetLayoutNode node, {bool select = true}) {
    _panVelocity = Offset.zero;
    _targetCamX = node.baseX;
    _targetCamY = node.baseY;
    _targetCamScale = math.max(_camScale, 0.95).clamp(kMinPlanetZoom, kMaxPlanetZoom).toDouble();
    setState(() {
      if (select) _selectedPath = node.path;
    });
  }

  void _zoomBy(double factor) {
    _panVelocity = Offset.zero;
    final base = _targetCamScale ?? _camScale;
    final next = (base * factor).clamp(kMinPlanetZoom, kMaxPlanetZoom).toDouble();
    _targetCamX = _targetCamX ?? _camX;
    _targetCamY = _targetCamY ?? _camY;
    _targetCamScale = next;
    setState(() {});
  }

  Offset _nodeWorldPosition(PlanetLayoutNode n) {
    if (!_orbitMotion) return Offset(n.baseX, n.baseY);
    final dx = math.sin(_elapsedSec * n.driftFreq + n.driftPhase) * n.driftAmpX;
    final dy = math.cos(_elapsedSec * n.driftFreq * 0.85 + n.driftPhase) * n.driftAmpY;
    return Offset(n.baseX + dx, n.baseY + dy);
  }

  Offset _worldToScreen(Offset world) {
    return Offset(
      (world.dx - _camX) * _camScale + _viewportSize.width / 2,
      (world.dy - _camY) * _camScale + _viewportSize.height / 2,
    );
  }

  void _handleTapUp(TapUpDetails details) {
    if (_searchFocus.hasFocus) _searchFocus.unfocus();
    final tap = details.localPosition;
    final visualScale = computePlanetVisualScale(_camScale);
    final visible = _visibleNodes;

    PlanetLayoutNode? best;
    var bestDist = double.infinity;
    for (final n in visible) {
      final pos = _worldToScreen(_nodeWorldPosition(n));
      final screenR = n.radius * visualScale * _camScale;
      final hitR = math.max(24.0, screenR + 12.0);
      final d = (tap - pos).distance;
      if (d <= hitR && d < bestDist) {
        bestDist = d;
        best = n;
      }
    }

    if (best != null) {
      _flyToNode(best, select: true);
    } else if (_selectedPath != null) {
      setState(() => _selectedPath = null);
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _targetCamX = null;
    _targetCamY = null;
    _targetCamScale = null;
    _panVelocity = Offset.zero;
    _gestureStartScale = _camScale;
    _lastFocalPoint = details.localFocalPoint;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    final focal = details.localFocalPoint;
    final delta = focal - _lastFocalPoint;
    _lastFocalPoint = focal;

    // World point under previous focal position
    final prevScale = _camScale;
    final nextScale = (_gestureStartScale * details.scale)
        .clamp(kMinPlanetZoom, kMaxPlanetZoom)
        .toDouble();

    // Pan by focal delta
    var nextX = _camX - delta.dx / prevScale;
    var nextY = _camY - delta.dy / prevScale;

    // Keep world point under focal stationary during pinch zoom
    if ((nextScale - prevScale).abs() > 1e-5) {
      final fx = focal.dx - _viewportSize.width / 2;
      final fy = focal.dy - _viewportSize.height / 2;
      final worldFx = fx / prevScale + nextX;
      final worldFy = fy / prevScale + nextY;
      nextX = worldFx - fx / nextScale;
      nextY = worldFy - fy / nextScale;
    }

    setState(() {
      _camX = nextX;
      _camY = nextY;
      _camScale = nextScale;
    });
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    final v = details.velocity.pixelsPerSecond;
    if (v.distance > 40) {
      _panVelocity = Offset(
        v.dx.clamp(-2400.0, 2400.0),
        v.dy.clamp(-2400.0, 2400.0),
      );
    }
  }

  String _archetypeLabel(PlanetArchetype archetype, AnchorStrings s) {
    return switch (archetype) {
      PlanetArchetype.gasGiant => s.t('枢纽行星', 'Hub Gas Giant'),
      PlanetArchetype.terrestrial => s.t('伴飞卫星行星', 'Terrestrial'),
      PlanetArchetype.crystal => s.t('PDF 晶星', 'PDF Crystal'),
      PlanetArchetype.rocky => s.t('孤星', 'Rocky Planet'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final wbState = ref.watch(workbenchProvider);
    final s = AnchorStrings(wbState.uiPrefs.lang);
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visibleNodes = _visibleNodes;
    final visibleSet = <String>{for (final n in visibleNodes) n.path};
    final visibleEdges = _graph.edges
        .where((e) => visibleSet.contains(e.source) && visibleSet.contains(e.target))
        .toList();
    final selectedNode = _selectedPath != null ? _nodeMap[_selectedPath] : null;

    final query = _searchCtrl.text.trim().toLowerCase();
    final searchMatches = query.isEmpty
        ? const <PlanetLayoutNode>[]
        : _layoutNodes
            .where((n) =>
                n.title.toLowerCase().contains(query) ||
                n.path.toLowerCase().contains(query))
            .take(8)
            .toList();

    return Scaffold(
      backgroundColor: t.canvas,
      body: Stack(
        children: [
          // 1. Nautical bathymetric contour backdrop
          Positioned.fill(
            child: AnchorContourBackground(skinId: wbState.uiPrefs.skinId),
          ),

          // 2. Interactive planet canvas
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                final prevSize = _viewportSize;
                if (prevSize != size) {
                  _viewportSize = size;
                  if (_layoutNodes.isNotEmpty && size.width > 0 && size.height > 0) {
                    final wasLandscape = prevSize.width > prevSize.height;
                    final nowLandscape = size.width > size.height;
                    // 首次布局或横竖屏发生翻转：延迟一帧按新视口重算全图适配，避免相机停在旧中心
                    if (!_hasFittedInitial || wasLandscape != nowLandscape) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _layoutNodes.isNotEmpty) {
                          _fitAll(animated: _hasFittedInitial);
                          _hasFittedInitial = true;
                        }
                      });
                    }
                  }
                }

                if (_loadingInitial) {
                  return Center(
                    child: CircularProgressIndicator(color: t.accent, strokeWidth: 2.4),
                  );
                }

                if (_layoutNodes.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.orbit, size: 42, color: t.text3),
                          const SizedBox(height: 12),
                          Text(
                            s.t('知识库暂无文档星球', 'No document planets yet'),
                            style: TextStyle(color: t.text2, fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.t('新建或同步 Markdown / PDF 文档后即可探索关系图谱', 'Create or sync Markdown / PDF docs to explore the graph'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: t.text3, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: _handleTapUp,
                  onScaleStart: _handleScaleStart,
                  onScaleUpdate: _handleScaleUpdate,
                  onScaleEnd: _handleScaleEnd,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: size,
                      painter: _KnowledgePlanetPainter(
                        nodes: visibleNodes,
                        nodeMap: _nodeMap,
                        edges: visibleEdges,
                        mutualEdgeKeys: _mutualEdgeKeys,
                        camera: PlanetCameraState(x: _camX, y: _camY, scale: _camScale),
                        elapsedSec: _elapsedSec,
                        orbitMotion: _orbitMotion,
                        selectedPath: _selectedPath,
                        tokens: t,
                        isDark: isDark,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // 2.5. 扫描进行时星图中央扩散的雷达扫描脉冲光环动效（尊重 disableAnimations）
          if (_scanning)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _RadarScanPulsePainter(
                      elapsedSec: _scanPulseSec,
                      accent: t.accent,
                      disableAnimations: MediaQuery.disableAnimationsOf(context),
                    ),
                  ),
                ),
              ),
            ),

          // 3. Top full-width glass header bar（单一关闭入口，避免返回与关闭重复）
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              key: _topBarKey,
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 10,
                left: 12,
                right: 12,
                bottom: 10,
              ),
              decoration: BoxDecoration(
                color: t.glass.withValues(alpha: isDark ? 0.62 : 0.78),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? Colors.white.withValues(alpha: 0.08) : t.hairlineSoft,
                    width: 0.5,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      // 星球轨道徽章：30×30 圆角 9，accentSoft 底 + accent 图标（对齐 PWA）
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: t.accentSoft,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(LucideIcons.orbit, size: 17, color: t.accent),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              s.t('知识星球', 'Knowledge Planet'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.text1,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              _scanning
                                  ? s.t('扫描中 $_scanDone/$_scanTotal…', 'Scanning $_scanDone/$_scanTotal…')
                                  : s.isEn
                                      ? '${visibleNodes.length} planets · ${visibleEdges.length} routes'
                                          '${_uncachedMdCount > 0 ? ' · $_uncachedMdCount to scan' : ''}'
                                      : '${visibleNodes.length} 星球 · ${visibleEdges.length} 航线'
                                          '${_uncachedMdCount > 0 ? ' · $_uncachedMdCount 篇待扫描' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: t.text3, fontSize: 11, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      // 关闭按钮：与 PWA 一致的 X（右上角固定）
                      AnchorSquareIconButton(
                        icon: LucideIcons.x,
                        tooltip: s.t('关闭知识星球', 'Close Planet'),
                        size: 34,
                        radius: 10,
                        iconSize: 16,
                        iconColor: t.text1,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 第二行：搜索框 + 功能按钮同一行，窄屏搜索框自适应收缩，按钮不换行
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 32,
                          decoration: BoxDecoration(
                            color: t.bgSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: t.hairlineSoft, width: 0.8),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          child: Row(
                            children: [
                              Icon(LucideIcons.search, size: 13, color: t.text3),
                              const SizedBox(width: 5),
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  focusNode: _searchFocus,
                                  onTap: () => setState(() {}),
                                  textInputAction: TextInputAction.search,
                                  style: TextStyle(
                                    color: t.text1,
                                    fontSize: 12,
                                    height: 1.2,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: EdgeInsets.zero,
                                    hintText: s.t('搜索飞跃定位…', 'Search and fly to…'),
                                    hintStyle: TextStyle(color: t.text3, fontSize: 12, height: 1.2),
                                  ),
                                ),
                              ),
                              if (_searchCtrl.text.isNotEmpty)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: Icon(LucideIcons.x, size: 13, color: t.text3),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // 横竖屏切换：实线竖屏矩形 + 虚线横屏矩形（参考设计图）
                      _ControlIconBtn(
                        customIcon: RotateDeviceGlyph(
                          size: 17,
                          color: _landscapeEnabled ? t.accent : t.text2,
                        ),
                        tooltip: _landscapeEnabled
                            ? s.t('恢复竖屏', 'Portrait')
                            : s.t('切换横屏', 'Landscape'),
                        active: _landscapeEnabled,
                        onPressed: _toggleLandscape,
                      ),
                      const SizedBox(width: 6),
                      _ControlIconBtn(
                        icon: LucideIcons.sparkles,
                        tooltip: s.t('星轨律动', 'Orbit Motion'),
                        active: _orbitMotion,
                        onPressed: () => setState(() => _orbitMotion = !_orbitMotion),
                      ),
                      const SizedBox(width: 6),
                      // 隐藏孤星：固定用 eyeOff 图标（对齐 PWA），激活时 accent 高亮
                      _ControlIconBtn(
                        icon: LucideIcons.eyeOff,
                        tooltip: _hideOrphans
                            ? s.t('显示孤星', 'Show Orphans')
                            : s.t('隐藏孤星', 'Hide Orphans'),
                        active: _hideOrphans,
                        onPressed: () {
                          setState(() {
                            _hideOrphans = !_hideOrphans;
                            if (_hideOrphans &&
                                _selectedPath != null &&
                                (_nodeMap[_selectedPath]?.totalDegree ?? 0) == 0) {
                              _selectedPath = null;
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 6),
                      // 回到中心（聚焦）：圆环 + 四向内刻度准星
                      _ControlIconBtn(
                        customIcon: FocusCenterGlyph(size: 17, color: t.text2),
                        tooltip: s.t('回到中心', 'Center Focus'),
                        active: false,
                        onPressed: () => _fitAll(animated: true),
                      ),
                      const SizedBox(width: 6),
                      _ControlIconBtn(
                        icon: LucideIcons.radar,
                        tooltip: s.t('扫描全图', 'Scan Library'),
                        active: _scanning,
                        loading: _scanning,
                        onPressed: _scanning ? null : () => _scanFullLibrary(s),
                      ),
                    ],
                  ),
                  // 搜索结果下拉浮层（有输入时展开，对齐 PWA 绝对定位在搜索框下方）
                  if (_searchCtrl.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(12),
                        blur: 18,
                        padding: const EdgeInsets.all(4),
                        child: searchMatches.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                                child: Center(
                                  child: Text(
                                    s.t('未找到匹配的文档星球', 'No matching planets'),
                                    style: TextStyle(color: t.text3, fontSize: 12),
                                  ),
                                ),
                              )
                            : ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 240),
                                child: ListView.builder(
                                  shrinkWrap: true,
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  itemCount: searchMatches.length,
                                  itemBuilder: (ctx, i) {
                                    final item = searchMatches[i];
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () {
                                        if (_hideOrphans && item.totalDegree == 0) {
                                          _hideOrphans = false;
                                        }
                                        _searchCtrl.clear();
                                        _searchFocus.unfocus();
                                        _flyToNode(item, select: true);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    item.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: t.text1,
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                  Text(
                                                    // v1.9.6：先取语言相关的标签文本，再拼入 s.t，避免英文界面混入中文「根目录」
                                                    s.t(
                                                      '${item.folder.isEmpty ? s.t('根目录', 'Root') : item.folder} · 出 ${item.outDegree} / 入 ${item.inDegree}',
                                                      '${item.folder.isEmpty ? s.t('根目录', 'Root') : item.folder} · out ${item.outDegree} / in ${item.inDegree}',
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(color: t.text3, fontSize: 10.5),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Icon(
                                              item.isPdf ? LucideIcons.fileText : LucideIcons.orbit,
                                              size: 14,
                                              color: t.accent,
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 3.5. 未扫描文档底部居中磨砂引导胶囊
          if (_layoutNodes.isNotEmpty &&
              (_uncachedMdCount > 0 || _scanning) &&
              selectedNode == null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 68,
              child: SafeArea(
                top: false,
                child: Center(
                  child: GestureDetector(
                    onTap: () => _scanFullLibrary(s),
                    child: LiquidGlassSurface(
                      borderRadius: BorderRadius.circular(999),
                      blur: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_scanning)
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: t.accent,
                              ),
                            )
                          else
                            Icon(LucideIcons.radar, size: 14, color: t.accent),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              _scanning
                                  ? s.t(
                                      '正在扫描构建星图 $_scanDone/$_scanTotal · 点击停止',
                                      'Scanning graph $_scanDone/$_scanTotal · Tap to stop',
                                    )
                                  : s.t(
                                      '发现 $_uncachedMdCount 篇未关联文档 · 点击扫描构建星图',
                                      '$_uncachedMdCount unlinked docs · Tap to scan graph',
                                    ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.text1,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 4. Bottom-right zoom control pill
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            right: 14,
            bottom: selectedNode != null ? 168 : 20,
            child: SafeArea(
              top: false,
              child: LiquidGlassSurface(
                borderRadius: BorderRadius.circular(22),
                blur: 16,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnchorSquareIconButton(
                      icon: LucideIcons.minus,
                      tooltip: s.t('缩小', 'Zoom out'),
                      iconSize: 15,
                      iconColor: t.text1,
                      onTap: () => _zoomBy(1 / 1.25),
                    ),
                    GestureDetector(
                      onTap: () => _fitAll(animated: true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '${(_camScale * 100).round()}%',
                          style: TextStyle(
                            color: t.text2,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    AnchorSquareIconButton(
                      icon: LucideIcons.plus,
                      tooltip: s.t('放大', 'Zoom in'),
                      iconSize: 15,
                      iconColor: t.text1,
                      onTap: () => _zoomBy(1.25),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 5. Bottom floating selected-planet LiquidGlass info card
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: 14,
            right: 14,
            bottom: selectedNode != null ? 14 : -200,
            child: SafeArea(
              top: false,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: selectedNode != null ? 1.0 : 0.0,
                child: selectedNode == null
                    ? const SizedBox.shrink()
                    : LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(20),
                        blur: 20,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.folder, size: 13, color: t.text3),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    selectedNode.folder.isEmpty
                                        ? s.t('根目录', 'Root')
                                        : selectedNode.folder,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: t.text3, fontSize: 11.5),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: t.accentSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _archetypeLabel(selectedNode.archetype, s),
                                    style: TextStyle(
                                      color: t.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              selectedNode.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.text1,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                _LinkStatBadge(
                                  label: s.t('→ 出链 ${selectedNode.outDegree}', '→ Out ${selectedNode.outDegree}'),
                                  color: t.accent,
                                  bgColor: t.accentSoft,
                                ),
                                const SizedBox(width: 8),
                                _LinkStatBadge(
                                  label: s.t('← 入链 ${selectedNode.inDegree}', '← In ${selectedNode.inDegree}'),
                                  color: t.statusOrange,
                                  bgColor: t.statusOrangeSoft,
                                ),
                                const Spacer(),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: t.accent,
                                    foregroundColor: t.accentInk,
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () {
                                    final targetPath = selectedNode.path;
                                    showAnchorPage<void>(
                                      context: context,
                                      builder: (_) => DocReaderPage(relPath: targetPath),
                                    );
                                  },
                                  icon: const Icon(LucideIcons.bookOpen, size: 15),
                                  label: Text(
                                    s.t('打开文档', 'Open Doc'),
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarScanPulsePainter extends CustomPainter {
  const _RadarScanPulsePainter({
    required this.elapsedSec,
    required this.accent,
    required this.disableAnimations,
  });

  final double elapsedSec;
  final Color accent;
  final bool disableAnimations;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.42;

    if (disableAnimations) {
      // 降低动效模式：渲染静态柔和同心光环
      for (final f in const [0.35, 0.65, 0.95]) {
        canvas.drawCircle(
          center,
          maxR * f,
          Paint()
            ..color = accent.withValues(alpha: 0.18 * (1.1 - f))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..isAntiAlias = true,
        );
      }
      return;
    }

    // 3 道错峰向外扩散的雷达脉冲光环（周期 2.1s，0.7s 错峰）
    const period = 2.1;
    for (var i = 0; i < 3; i++) {
      final phase = ((elapsedSec + i * 0.7) % period) / period;
      final radius = 24.0 + (maxR - 24.0) * phase;
      final alpha = (1.0 - phase) * (1.0 - phase) * 0.48;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = accent.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 - phase * 0.8
          ..isAntiAlias = true,
      );
    }

    // 中央轻柔雷达扫掠扇形
    final sweepAngle = (elapsedSec * 1.6) % (math.pi * 2);
    final sweepRect = Rect.fromCircle(center: center, radius: maxR * 0.68);
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 0.45,
        colors: [
          accent.withValues(alpha: 0.0),
          accent.withValues(alpha: 0.16),
        ],
        transform: GradientRotation(sweepAngle),
      ).createShader(sweepRect);
    canvas.drawArc(sweepRect, sweepAngle, math.pi * 0.45, true, sweepPaint);
  }

  @override
  bool shouldRepaint(covariant _RadarScanPulsePainter oldDelegate) =>
      oldDelegate.elapsedSec != elapsedSec ||
      oldDelegate.accent != accent ||
      oldDelegate.disableAnimations != disableAnimations;
}

class _ControlIconBtn extends StatelessWidget {
  const _ControlIconBtn({
    this.icon,
    this.customIcon,
    required this.tooltip,
    required this.active,
    required this.onPressed,
    this.loading = false,
  }) : assert(icon != null || customIcon != null, '_ControlIconBtn 需要 icon 或 customIcon 之一');

  /// lucide 字体图标；传了 [customIcon] 时忽略
  final IconData? icon;

  /// 自定义自绘图标（横竖屏切换 / 聚焦准星），非空时优先于 [icon]
  final Widget? customIcon;
  final String tooltip;
  final bool active;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (loading) {
      return AnchorSquareIconButton(
        icon: LucideIcons.radar,
        tooltip: tooltip,
        size: 32,
        iconSize: 15,
        radius: 10,
        onTap: null,
        backgroundColor: t.accentSoft,
        iconColor: t.accent,
      );
    }
    if (customIcon != null) {
      return AnchorSquareIconButton.custom(
        customIcon: customIcon!,
        tooltip: tooltip,
        size: 32,
        radius: 10,
        onTap: onPressed,
        backgroundColor: active ? t.accentSoft : null,
        iconColor: active ? t.accent : t.text2,
      );
    }
    return AnchorSquareIconButton(
      icon: icon!,
      tooltip: tooltip,
      size: 32,
      iconSize: 15,
      radius: 10,
      onTap: onPressed,
      backgroundColor: active ? t.accentSoft : null,
      iconColor: active ? t.accent : t.text2,
    );
  }
}

/// 横竖屏切换图标：左侧实线竖屏矩形（带底部按键点）+ 右侧虚线横屏矩形（对齐 PWA `RotateDeviceIcon`）
class RotateDeviceGlyph extends StatelessWidget {
  const RotateDeviceGlyph({super.key, this.size = 17, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _RotateDevicePainter(color)),
    );
  }
}

class _RotateDevicePainter extends CustomPainter {
  const _RotateDevicePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // 竖屏手机：实线圆角矩形 + 底部按键短线
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(3 * s, 3 * s, 11.5 * s, 21 * s),
        Radius.circular(2 * s),
      ),
      stroke,
    );
    canvas.drawLine(Offset(6.4 * s, 17.6 * s), Offset(8.1 * s, 17.6 * s), stroke);

    // 横屏手机：右侧虚线圆角矩形
    final dashed = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(13.2 * s, 7.5 * s, 21.2 * s, 18 * s),
          Radius.circular(1.8 * s),
        ),
      );
    _drawDashedPath(canvas, dashed, stroke, dash: 2.4 * s, gap: 2.2 * s);
  }

  @override
  bool shouldRepaint(covariant _RotateDevicePainter oldDelegate) => oldDelegate.color != color;
}

/// 回到中心（聚焦）图标：圆环 + 上下左右四个向内刻度线（准星，对齐 PWA `FocusCenterIcon`）
class FocusCenterGlyph extends StatelessWidget {
  const FocusCenterGlyph({super.key, this.size = 17, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _FocusCenterPainter(color)),
    );
  }
}

class _FocusCenterPainter extends CustomPainter {
  const _FocusCenterPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * s
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    canvas.drawCircle(Offset(12 * s, 12 * s), 7 * s, stroke);
    // 四向内刻度：上 / 下 / 左 / 右各一条短线
    canvas.drawLine(Offset(12 * s, 2.8 * s), Offset(12 * s, 6.2 * s), stroke);
    canvas.drawLine(Offset(12 * s, 17.8 * s), Offset(12 * s, 21.2 * s), stroke);
    canvas.drawLine(Offset(2.8 * s, 12 * s), Offset(6.2 * s, 12 * s), stroke);
    canvas.drawLine(Offset(17.8 * s, 12 * s), Offset(21.2 * s, 12 * s), stroke);
  }

  @override
  bool shouldRepaint(covariant _FocusCenterPainter oldDelegate) => oldDelegate.color != color;
}

/// 沿路径画虚线（用于横屏手机虚框）：按 dash / gap 逐段抽取路径
void _drawDashedPath(
  Canvas canvas,
  Path path,
  Paint paint, {
  required double dash,
  required double gap,
}) {
  for (final metric in path.computeMetrics()) {
    var distance = 0.0;
    while (distance < metric.length) {
      final next = math.min(distance + dash, metric.length);
      canvas.drawPath(metric.extractPath(distance, next), paint);
      distance = next + gap;
    }
  }
}

class _LinkStatBadge extends StatelessWidget {
  const _LinkStatBadge({
    required this.label,
    required this.color,
    required this.bgColor,
  });

  final String label;
  final Color color;
  final Color bgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _KnowledgePlanetPainter extends CustomPainter {
  _KnowledgePlanetPainter({
    required this.nodes,
    required this.nodeMap,
    required this.edges,
    required this.mutualEdgeKeys,
    required this.camera,
    required this.elapsedSec,
    required this.orbitMotion,
    required this.selectedPath,
    required this.tokens,
    required this.isDark,
  });

  final List<PlanetLayoutNode> nodes;
  final Map<String, PlanetLayoutNode> nodeMap;
  final List<KnowledgeGraphEdge> edges;
  final Set<String> mutualEdgeKeys;
  final PlanetCameraState camera;
  final double elapsedSec;
  final bool orbitMotion;
  final String? selectedPath;
  final AnchorTokens tokens;
  final bool isDark;

  static const List<Color> _darkPalette = <Color>[
    Color(0xFF4CC9F0),
    Color(0xFF63D49E),
    Color(0xFFF5A962),
    Color(0xFFA78BFA),
    Color(0xFFF472B6),
    Color(0xFF38BDF8),
    Color(0xFFFBBF24),
  ];

  static const List<Color> _lightPalette = <Color>[
    Color(0xFF0284C7),
    Color(0xFF059669),
    Color(0xFFD97706),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
    Color(0xFF2563EB),
    Color(0xFF0D9488),
  ];

  Offset _worldPos(PlanetLayoutNode n) {
    if (!orbitMotion) return Offset(n.baseX, n.baseY);
    final dx = math.sin(elapsedSec * n.driftFreq + n.driftPhase) * n.driftAmpX;
    final dy = math.cos(elapsedSec * n.driftFreq * 0.85 + n.driftPhase) * n.driftAmpY;
    return Offset(n.baseX + dx, n.baseY + dy);
  }

  Offset _toScreen(Offset world, Size size) {
    return Offset(
      (world.dx - camera.x) * camera.scale + size.width / 2,
      (world.dy - camera.y) * camera.scale + size.height / 2,
    );
  }

  Color _planetBaseColor(PlanetLayoutNode n) {
    if (n.archetype == PlanetArchetype.crystal) {
      return isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7);
    }
    final palette = isDark ? _darkPalette : _lightPalette;
    final folderSeed = n.folder.isEmpty ? n.seed : hashPathToSeed(n.folder);
    return palette[folderSeed % palette.length];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final visualScale = computePlanetVisualScale(camera.scale);
    final selected = selectedPath != null ? nodeMap[selectedPath] : null;
    final highlightSet = <String>{};
    if (selected != null) {
      highlightSet.add(selected.path);
      highlightSet.addAll(selected.outNeighbors);
      highlightSet.addAll(selected.inNeighbors);
    }

    // Precompute screen positions
    final screenPositions = <String, Offset>{};
    final screenRadii = <String, double>{};
    for (final n in nodes) {
      final wp = _worldPos(n);
      screenPositions[n.path] = _toScreen(wp, size);
      screenRadii[n.path] = n.radius * visualScale * camera.scale;
    }

    // 1. Nautical radar azimuth rings
    _drawRadarAzimuth(canvas, size);

    // 2. Quadratic Bezier routes
    _drawEdges(canvas, size, screenPositions, screenRadii, selected);

    // 3. Planets (draw dimmed first, highlighted/selected on top)
    final orderedNodes = List<PlanetLayoutNode>.from(nodes);
    if (selected != null) {
      orderedNodes.sort((a, b) {
        final aScore = a.path == selected.path ? 2 : (highlightSet.contains(a.path) ? 1 : 0);
        final bScore = b.path == selected.path ? 2 : (highlightSet.contains(b.path) ? 1 : 0);
        return aScore.compareTo(bScore);
      });
    }

    for (final n in orderedNodes) {
      final pos = screenPositions[n.path]!;
      final r = screenRadii[n.path]!;
      // Viewport culling with generous ring/glow padding
      final cullPad = r * 3.5 + 36;
      if (pos.dx < -cullPad ||
          pos.dx > size.width + cullPad ||
          pos.dy < -cullPad ||
          pos.dy > size.height + cullPad) {
        continue;
      }
      final dimmed = selected != null && !highlightSet.contains(n.path);
      final isSelected = selected != null && n.path == selected.path;
      _drawPlanet(canvas, n, pos, r, dimmed: dimmed, isSelected: isSelected);
    }

    // 4. Anti-overlap title labels
    _drawLabels(canvas, size, screenPositions, screenRadii, selected, highlightSet);
  }

  void _drawRadarAzimuth(Canvas canvas, Size size) {
    final center = _toScreen(Offset.zero, size);
    final baseColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : tokens.text1.withValues(alpha: 0.08);
    final ringPaint = Paint()
      ..color = baseColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final maxWorldR = math.max(280.0, 140.0 + math.sqrt(math.max(1, nodes.length)) * 95.0);
    final ringFactors = <double>[0.36, 0.68, 1.0];
    final outerScreenR = maxWorldR * camera.scale;

    for (final f in ringFactors) {
      final sr = outerScreenR * f;
      if (sr < 18 || sr > size.longestSide * 3.5) continue;
      canvas.drawCircle(center, sr, ringPaint);
    }

    // Subtle cardinal axis lines & ticks on outer ring
    if (outerScreenR >= 50 && outerScreenR <= size.longestSide * 2.5) {
      final axisPaint = Paint()
        ..color = baseColor.withValues(alpha: baseColor.a * 0.7)
        ..strokeWidth = 0.8;
      canvas.drawLine(
        Offset(center.dx - outerScreenR - 14, center.dy),
        Offset(center.dx + outerScreenR + 14, center.dy),
        axisPaint,
      );
      canvas.drawLine(
        Offset(center.dx, center.dy - outerScreenR - 14),
        Offset(center.dx, center.dy + outerScreenR + 14),
        axisPaint,
      );

      // Cardinal azimuth labels: 000° N / 090° E / 180° S / 270° W
      final labelStyle = TextStyle(
        color: isDark
            ? Colors.white.withValues(alpha: 0.34)
            : tokens.text3.withValues(alpha: 0.58),
        fontSize: 10,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
      );
      final labels = <(String, Offset)>[
        ('000° N', Offset(center.dx, center.dy - outerScreenR - 18)),
        ('090° E', Offset(center.dx + outerScreenR + 28, center.dy)),
        ('180° S', Offset(center.dx, center.dy + outerScreenR + 18)),
        ('270° W', Offset(center.dx - outerScreenR - 28, center.dy)),
      ];
      for (final (text, pos) in labels) {
        if (pos.dx < -40 || pos.dx > size.width + 40 || pos.dy < -30 || pos.dy > size.height + 30) {
          continue;
        }
        final tp = TextPainter(
          text: TextSpan(text: text, style: labelStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
      }
    }
  }

  void _drawEdges(
    Canvas canvas,
    Size size,
    Map<String, Offset> screenPositions,
    Map<String, double> screenRadii,
    PlanetLayoutNode? selected,
  ) {
    final baseEdgeColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : tokens.text2.withValues(alpha: 0.18);
    final outColor = tokens.accent;
    final inColor = tokens.statusOrange;

    for (final edge in edges) {
      final p0 = screenPositions[edge.source];
      final p1 = screenPositions[edge.target];
      if (p0 == null || p1 == null) continue;

      final isOut = selected != null && edge.source == selected.path;
      final isIn = selected != null && edge.target == selected.path;
      final isHighlighted = isOut || isIn;
      final isMutual = mutualEdgeKeys.contains('${edge.source}\u0000${edge.target}');

      final ctrl = computeArcControlPoint(p0.dx, p0.dy, p1.dx, p1.dy, isMutual);
      final path = Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo(ctrl.cx, ctrl.cy, p1.dx, p1.dy);

      final Color strokeColor;
      final double strokeWidth;
      if (selected == null) {
        strokeColor = baseEdgeColor;
        strokeWidth = 1.0 + math.min(1.2, (edge.weight - 1) * 0.35);
      } else if (isOut) {
        strokeColor = outColor.withValues(alpha: 0.90);
        strokeWidth = 2.0;
      } else if (isIn) {
        strokeColor = inColor.withValues(alpha: 0.90);
        strokeWidth = 2.0;
      } else {
        strokeColor = baseEdgeColor.withValues(alpha: isDark ? 0.05 : 0.06);
        strokeWidth = 0.8;
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );

      // Draw crisp directional arrowhead on highlighted routes
      if (isHighlighted) {
        final targetR = screenRadii[edge.target] ?? 8.0;
        final segLen = (p1 - p0).distance;
        final u = segLen > 1 ? (1.0 - (targetR + 8.0) / segLen).clamp(0.45, 0.88) : 0.65;
        final sample = sampleQuadraticBezier(
          p0.dx,
          p0.dy,
          ctrl.cx,
          ctrl.cy,
          p1.dx,
          p1.dy,
          u,
        );
        const arrowLen = 8.5;
        const arrowHalfW = 4.2;
        final tip = Offset(sample.x, sample.y);
        final back = Offset(sample.x - sample.ux * arrowLen, sample.y - sample.uy * arrowLen);
        final perp = Offset(-sample.uy * arrowHalfW, sample.ux * arrowHalfW);

        final arrowPath = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(back.dx + perp.dx, back.dy + perp.dy)
          ..lineTo(back.dx - perp.dx, back.dy - perp.dy)
          ..close();

        canvas.drawPath(
          arrowPath,
          Paint()
            ..color = strokeColor
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  void _drawPlanet(
    Canvas canvas,
    PlanetLayoutNode n,
    Offset center,
    double r, {
    required bool dimmed,
    required bool isSelected,
  }) {
    final baseColor = _planetBaseColor(n);
    final opacity = dimmed ? 0.24 : 1.0;

    // 1. Soft atmospheric radial glow
    final glowRadius = r * (isSelected ? 2.6 : 1.9);
    final glowColor = (isSelected ? tokens.accent : baseColor)
        .withValues(alpha: (isSelected ? 0.34 : 0.20) * opacity);
    canvas.drawCircle(
      center,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [glowColor, glowColor.withValues(alpha: 0.0)],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius)),
    );

    // 2. Back half of tilted ring for gasGiant
    if (n.hasRing) {
      _drawPlanetaryRing(canvas, center, r, n.ringTilt, baseColor, opacity, frontHalf: false);
    }

    // 3. Dual calibration rings for PDF crystal planet
    if (n.archetype == PlanetArchetype.crystal) {
      _drawCrystalRings(canvas, center, r, baseColor, opacity);
    }

    // 4. 3D-shaded sphere body
    final highlightColor = Color.lerp(baseColor, Colors.white, isDark ? 0.52 : 0.62)!
        .withValues(alpha: opacity);
    final midColor = baseColor.withValues(alpha: opacity);
    final shadowColor = Color.lerp(baseColor, Colors.black, isDark ? 0.55 : 0.35)!
        .withValues(alpha: opacity);

    final spherePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.38, -0.42),
        radius: 1.05,
        colors: [highlightColor, midColor, shadowColor],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, spherePaint);

    // Subtle rim light
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: (isDark ? 0.24 : 0.42) * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    // 5. Front half of tilted ring for gasGiant (overlaps sphere cleanly)
    if (n.hasRing) {
      _drawPlanetaryRing(canvas, center, r, n.ringTilt, baseColor, opacity, frontHalf: true);
    }

    // 6. Companion moon for terrestrial (and high-degree gasGiant)
    if (n.hasMoon) {
      final orbitR = r * 1.62 + 2.5;
      canvas.drawCircle(
        center,
        orbitR,
        Paint()
          ..color = baseColor.withValues(alpha: 0.22 * opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7,
      );
      final angle = n.moonPhase + (orbitMotion ? elapsedSec * n.moonSpeed : 0.0);
      final moonPos = Offset(
        center.dx + math.cos(angle) * orbitR,
        center.dy + math.sin(angle) * orbitR * 0.82,
      );
      final moonR = math.max(1.8, r * 0.22);
      canvas.drawCircle(
        moonPos,
        moonR,
        Paint()..color = Color.lerp(baseColor, Colors.white, 0.65)!.withValues(alpha: opacity),
      );
    }

    // 7. Selection halo
    if (isSelected) {
      canvas.drawCircle(
        center,
        r + 5.5,
        Paint()
          ..color = tokens.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
  }

  void _drawPlanetaryRing(
    Canvas canvas,
    Offset center,
    double r,
    double tilt,
    Color baseColor,
    double opacity, {
    required bool frontHalf,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);

    final rx = r * 2.05;
    final ry = r * 0.56;
    final rect = Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2);
    final startAngle = frontHalf ? 0.0 : math.pi;
    const sweepAngle = math.pi;

    canvas.drawArc(
      rect,
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..color = Color.lerp(baseColor, Colors.white, 0.35)!
            .withValues(alpha: (frontHalf ? 0.72 : 0.38) * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, r * 0.19)
        ..strokeCap = StrokeCap.round,
    );

    final innerRect = Rect.fromCenter(
      center: Offset.zero,
      width: rx * 1.62,
      height: ry * 1.62,
    );
    canvas.drawArc(
      innerRect,
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: (frontHalf ? 0.36 : 0.18) * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    canvas.restore();
  }

  void _drawCrystalRings(
    Canvas canvas,
    Offset center,
    double r,
    Color baseColor,
    double opacity,
  ) {
    final outerR = r * 1.55;
    final innerR = r * 1.26;
    final ringPaint = Paint()
      ..color = baseColor.withValues(alpha: 0.45 * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawCircle(center, outerR, ringPaint);
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );
    // 8 calibration ticks between inner and outer crystal rings
    for (var i = 0; i < 8; i++) {
      final a = (i / 8) * math.pi * 2;
      final p1 = Offset(center.dx + math.cos(a) * innerR, center.dy + math.sin(a) * innerR);
      final p2 = Offset(center.dx + math.cos(a) * outerR, center.dy + math.sin(a) * outerR);
      canvas.drawLine(p1, p2, ringPaint);
    }
  }

  void _drawLabels(
    Canvas canvas,
    Size size,
    Map<String, Offset> screenPositions,
    Map<String, double> screenRadii,
    PlanetLayoutNode? selected,
    Set<String> highlightSet,
  ) {
    // Priority order: selected -> direct neighbors -> highest degree & radius
    final candidates = List<PlanetLayoutNode>.from(nodes)
      ..sort((a, b) {
        final aSel = selected != null && a.path == selected.path ? 1 : 0;
        final bSel = selected != null && b.path == selected.path ? 1 : 0;
        if (aSel != bSel) return bSel.compareTo(aSel);
        final aNbr = highlightSet.contains(a.path) ? 1 : 0;
        final bNbr = highlightSet.contains(b.path) ? 1 : 0;
        if (aNbr != bNbr) return bNbr.compareTo(aNbr);
        final degCmp = b.totalDegree.compareTo(a.totalDegree);
        if (degCmp != 0) return degCmp;
        return b.radius.compareTo(a.radius);
      });

    final placed = <Rect>[];
    final maxLabels = camera.scale < 0.45 ? 28 : (camera.scale < 0.85 ? 56 : 110);
    var drawn = 0;

    for (final n in candidates) {
      if (drawn >= maxLabels) break;
      final pos = screenPositions[n.path]!;
      final r = screenRadii[n.path]!;
      if (pos.dx < -30 || pos.dx > size.width + 30 || pos.dy < -30 || pos.dy > size.height + 30) {
        continue;
      }

      final isSelected = selected != null && n.path == selected.path;
      final isNeighbor = selected != null && highlightSet.contains(n.path);
      final dimmed = selected != null && !isNeighbor;
      if (dimmed && camera.scale < 0.75) continue;

      final labelText = n.title.length > 18 ? '${n.title.substring(0, 17)}…' : n.title;
      final fontSize = isSelected ? 12.0 : (isNeighbor ? 11.0 : 10.5);
      final textColor = isSelected
          ? tokens.text1
          : (dimmed
              ? tokens.text3.withValues(alpha: 0.35)
              : tokens.text2.withValues(alpha: isDark ? 0.88 : 0.92));

      final tp = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            color: textColor,
            fontSize: fontSize,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 136);

      final top = pos.dy + r + (n.hasRing ? 7.0 : 5.0);
      final left = pos.dx - tp.width / 2;
      final box = Rect.fromLTWH(left, top, tp.width, tp.height);

      var overlaps = false;
      if (!isSelected) {
        for (final prev in placed) {
          if (box.left < prev.right + 6 &&
              box.right > prev.left - 6 &&
              box.top < prev.bottom + 3 &&
              box.bottom > prev.top - 3) {
            overlaps = true;
            break;
          }
        }
      }
      if (overlaps) continue;

      placed.add(box);
      drawn++;

      // Subtle translucent backdrop pill for selected/neighbor labels
      if (isSelected || isNeighbor) {
        final pill = RRect.fromRectAndRadius(
          box.inflate(4),
          const Radius.circular(6),
        );
        canvas.drawRRect(
          pill,
          Paint()
            ..color = tokens.bgCard.withValues(alpha: isDark ? 0.76 : 0.86),
        );
      }
      tp.paint(canvas, Offset(left, top));
    }
  }

  @override
  bool shouldRepaint(covariant _KnowledgePlanetPainter old) {
    return old.nodes != nodes ||
        old.edges != edges ||
        old.camera.x != camera.x ||
        old.camera.y != camera.y ||
        old.camera.scale != camera.scale ||
        old.elapsedSec != elapsedSec ||
        old.orbitMotion != orbitMotion ||
        old.selectedPath != selectedPath ||
        old.isDark != isDark;
  }
}
