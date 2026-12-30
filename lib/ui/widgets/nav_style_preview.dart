import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 设置页「导航样式」实时可交互预览卡（高度 200dp）。
///
/// 随当前选中的 [navStyle] 实时渲染对应样式的可交互迷你画布：
/// - `wave`：真实三圆弧 G1 相切凹湾几何（复用 [computeBottomWaveGeometry]）+ 渐变发光弧线
///   + 临界阻尼弹簧悬浮球 + 邻项水波排斥微交互，支持直接点按 5 个页签试手感；
/// - `capsule`：底部悬浮磨砂胶囊 + 临界阻尼弹簧滑动透镜，支持直接点按 5 个页签试手感；
/// - `assistive`：展示隐藏底栏后多出的全屏空间 + 左侧 9×42dp 贴边竖向圆柱 + 中央圆形五宫菜单示意
///   + 右下角迷你悬浮球。
class NavStylePreview extends StatefulWidget {
  const NavStylePreview({
    super.key,
    required this.navStyle,
    required this.strings,
    this.flatOverride,
  });

  final String navStyle;
  final AnchorStrings strings;
  final bool? flatOverride;

  @override
  State<NavStylePreview> createState() => _NavStylePreviewState();
}

class _NavStylePreviewState extends State<NavStylePreview> {
  int _previewTab = 2; // 默认落在中间「知识库」，两侧水波/排斥对称最直观

  List<WaterRippleNavItem> _items(AnchorStrings s) => <WaterRippleNavItem>[
        WaterRippleNavItem(label: s.tabTasks, icon: LucideIcons.circleCheck),
        WaterRippleNavItem(label: s.tabSchedule, icon: LucideIcons.calendarDays),
        WaterRippleNavItem(label: s.tabKnowledge, icon: LucideIcons.bookOpen),
        WaterRippleNavItem(label: s.tabNotes, icon: LucideIcons.lightbulb),
        WaterRippleNavItem(label: s.tabReview, icon: LucideIcons.chartColumn),
      ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFlat = widget.flatOverride ?? context.cardTokens.flat;
    final style = UiPrefs.normalizeNavStyle(widget.navStyle);
    final items = _items(widget.strings);
    final isAssistive = style == UiPrefs.navStyleAssistive;

    const previewRadius = BorderRadius.all(Radius.circular(20));

    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.05,
      child: Container(
        key: const ValueKey<String>('nav_style_preview_card'),
        height: 200.0,
        decoration: BoxDecoration(
          borderRadius: previewRadius,
          color: t.canvas,
          border: Border.all(
            color: isFlat ? t.line : t.hairline,
            width: 1.0,
          ),
          boxShadow: isFlat
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: previewRadius,
          child: Stack(
            children: [
              // 1. 微弱航海等高线底纹（pure-print 隐藏）
              if (!isFlat)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _MiniContourPainter(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.055)
                            : t.text1.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                ),

              // 2. 模拟内容占位卡（悬浮球模式下多显示第 3 张，直观展示释放的全屏高度）
              Positioned(
                left: 14,
                right: 14,
                top: 12,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MockContentBar(
                        widthFactor: 1.0,
                        opacity: 0.80,
                        surface: t.surface,
                        border: isFlat ? t.line : t.hairline,
                        accent: t.accent,
                      ),
                      const SizedBox(height: 8),
                      _MockContentBar(
                        widthFactor: 0.78,
                        opacity: 0.60,
                        surface: t.surface,
                        border: isFlat ? t.line : t.hairline,
                      ),
                      AnimatedOpacity(
                        opacity: isAssistive ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _MockContentBar(
                            widthFactor: 0.62,
                            opacity: 0.46,
                            surface: t.surface,
                            border: isFlat ? t.line : t.hairline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. 按当前 navStyle 渲染对应实时交互预览
              if (style == UiPrefs.navStyleWave)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _MiniWaveNavPreview(
                    key: const ValueKey<String>('nav_preview_wave'),
                    items: items,
                    selectedIndex: _previewTab,
                    flat: isFlat,
                    onSelect: (idx) => setState(() => _previewTab = idx),
                  ),
                )
              else if (style == UiPrefs.navStyleCapsule)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: _MiniCapsuleNavPreview(
                    key: const ValueKey<String>('nav_preview_capsule'),
                    items: items,
                    selectedIndex: _previewTab,
                    flat: isFlat,
                    onSelect: (idx) => setState(() => _previewTab = idx),
                  ),
                )
              else
                Positioned.fill(
                  child: _MiniAssistiveNavPreview(
                    key: const ValueKey<String>('nav_preview_assistive'),
                    items: items,
                    selectedIndex: _previewTab,
                    flat: isFlat,
                    onSelect: (idx) => setState(() => _previewTab = idx),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MockContentBar extends StatelessWidget {
  const _MockContentBar({
    required this.widthFactor,
    required this.opacity,
    required this.surface,
    required this.border,
    this.accent,
  });

  final double widthFactor;
  final double opacity;
  final Color surface;
  final Color border;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Opacity(
        opacity: opacity,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 0.8),
          ),
          child: Row(
            children: [
              if (accent != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.45,
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniContourPainter extends CustomPainter {
  const _MiniContourPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..isAntiAlias = true;

    final groups = <(Offset, List<(double, double)>)>[
      (
        Offset(size.width * 0.18, size.height * 0.22),
        const [(44, 28), (78, 50), (114, 72)],
      ),
      (
        Offset(size.width * 0.84, size.height * 0.68),
        const [(46, 30), (82, 54), (118, 78)],
      ),
    ];

    for (final (center, ellipses) in groups) {
      for (final (rx, ry) in ellipses) {
        canvas.drawOval(
          Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniContourPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 真实三圆弧 G1 相切水波底栏可交互迷你预览（直接复用 [computeBottomWaveGeometry] 与临界阻尼弹簧）。
class _MiniWaveNavPreview extends StatefulWidget {
  const _MiniWaveNavPreview({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.flat,
    required this.onSelect,
  });

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final bool flat;
  final ValueChanged<int> onSelect;

  @override
  State<_MiniWaveNavPreview> createState() => _MiniWaveNavPreviewState();
}

class _MiniWaveNavPreviewState extends State<_MiniWaveNavPreview>
    with SingleTickerProviderStateMixin {
  static const double _barHeight = 54.0;
  static const double _orbRadius = 20.0;
  static const double _coveGap = 3.2;
  static const double _shoulderRadius = 15.5;
  static const double _orbCy = 11.5;

  late final Ticker _ticker;
  late final ValueNotifier<double> _curX;

  CriticallyDampedSpring? _spring;
  Duration _startElapsed = Duration.zero;
  bool _hasStarted = false;
  double _lastVel = 0.0;
  double _lastWidth = 0.0;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _curX = ValueNotifier<double>(0.0);
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _curX.dispose();
    super.dispose();
  }

  double _tabCenterX(int index, double width) {
    final count = widget.items.length;
    if (count <= 0 || width <= 0) return 0.0;
    return (index.clamp(0, count - 1) + 0.5) * (width / count);
  }

  void _startSpringTo(double targetX) {
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || (targetX - _curX.value).abs() < 0.01) {
      _ticker.stop();
      _spring = null;
      _lastVel = 0.0;
      _curX.value = targetX;
      return;
    }
    _spring = CriticallyDampedSpring(
      start: _curX.value,
      target: targetX,
      initialVelocity: _lastVel,
      omega: kWaterRippleNavSpringOmega,
    );
    _hasStarted = false;
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final spring = _spring;
    if (spring == null) {
      _ticker.stop();
      return;
    }
    if (!_hasStarted) {
      _startElapsed = elapsed;
      _hasStarted = true;
    }
    final dt = (elapsed - _startElapsed).inMicroseconds / 1e6;
    if (spring.isSettled(dt)) {
      _curX.value = spring.target;
      _lastVel = 0.0;
      _spring = null;
      _ticker.stop();
      return;
    }
    _curX.value = spring.positionAt(dt);
    _lastVel = spring.velocityAt(dt);
  }

  @override
  void didUpdateWidget(_MiniWaveNavPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_initialized && _lastWidth > 0 && oldWidget.selectedIndex != widget.selectedIndex) {
      _startSpringTo(_tabCenterX(widget.selectedIndex, _lastWidth));
    }
  }

  void _syncWidth(double width) {
    if (width <= 0) return;
    if (!_initialized) {
      _initialized = true;
      _lastWidth = width;
      _curX.value = _tabCenterX(widget.selectedIndex, width);
      return;
    }
    if ((width - _lastWidth).abs() > 0.5) {
      _lastWidth = width;
      _curX.value = _tabCenterX(widget.selectedIndex, width);
      _spring = null;
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final brightness = Theme.of(context).brightness;
    final palette = WaterRippleNavPalette.resolve(
      tokens,
      brightness: brightness,
      flat: widget.flat,
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeIdx = widget.selectedIndex.clamp(0, widget.items.length - 1);
    final activeItem = widget.items[safeIdx];

    return SizedBox(
      height: _barHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final tabStep = width / widget.items.length;
          _syncWidth(width);

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. 真实三圆弧 G1 相切凹湾毛玻璃本体 + 渐变发光弧线
              Positioned.fill(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _curX,
                    builder: (context, curX, _) {
                      final geo = computeBottomWaveGeometry(
                        width: width,
                        curX: curX,
                        tabCount: widget.items.length,
                        orbRadius: _orbRadius,
                        coveGap: _coveGap,
                        preferredShoulderRadius: _shoulderRadius,
                        orbCy: _orbCy,
                      );
                      final fill = DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.flat ? palette.barFill : null,
                          gradient: palette.flat
                              ? null
                              : LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [palette.barTopSheen, palette.barFill],
                                  stops: const [0.0, 0.45],
                                ),
                        ),
                        child: const SizedBox.expand(),
                      );
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipPath(
                            clipper: _MiniWaveClipper(geometry: geo),
                            child: palette.flat
                                ? fill
                                : BackdropFilter(
                                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                                    child: fill,
                                  ),
                          ),
                          CustomPaint(
                            painter: _MiniWaveStrokePainter(
                              geometry: geo,
                              palette: palette,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),

              // 2. 5 个可点击预览槽位（带水波排斥微交互）
              Positioned.fill(
                child: Row(
                  children: List<Widget>.generate(widget.items.length, (i) {
                    final item = widget.items[i];
                    final selected = i == safeIdx;
                    final center = _tabCenterX(i, width);

                    final slot = PressableScale(
                      pressedScale: 0.90,
                      onTap: () => widget.onSelect(i),
                      child: AnimatedOpacity(
                        opacity: selected ? 0.0 : 1.0,
                        duration: const Duration(milliseconds: 160),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(item.icon, size: 15, color: palette.inactiveForeground),
                            const SizedBox(height: 1.5),
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.inactiveForeground,
                                fontSize: 9.0,
                                fontWeight: FontWeight.w500,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );

                    return Expanded(
                      child: disableAnimations
                          ? slot
                          : ValueListenableBuilder<double>(
                              valueListenable: _curX,
                              builder: (context, curX, child) {
                                final shift = selected
                                    ? 0.0
                                    : computeTabRepulsionOffsetX(
                                        tabCenterX: center,
                                        orbX: curX,
                                        tabStep: tabStep,
                                        index: i,
                                        count: widget.items.length,
                                        maxPush: 7.0,
                                      );
                                return Transform.translate(
                                  offset: Offset(shift, 0),
                                  child: child,
                                );
                              },
                              child: slot,
                            ),
                    );
                  }),
                ),
              ),

              // 3. 同心迷你悬浮正圆岛（40×40）
              ValueListenableBuilder<double>(
                valueListenable: _curX,
                builder: (context, curX, child) {
                  return Positioned(
                    left: curX - _orbRadius,
                    top: _orbCy - _orbRadius,
                    width: _orbRadius * 2,
                    height: _orbRadius * 2,
                    child: child!,
                  );
                },
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.flat ? palette.orbBaseFill : null,
                      gradient: palette.flat
                          ? null
                          : RadialGradient(
                              center: const Alignment(-0.30, -0.44),
                              radius: 1.05,
                              colors: [
                                palette.orbRadialHighlight,
                                palette.orbRadialMid,
                                palette.orbRadialEdge,
                              ],
                              stops: const [0.0, 0.56, 1.0],
                            ),
                      border: Border.all(
                        color: palette.orbBorder,
                        width: palette.flat ? 1.2 : 1.1,
                      ),
                      boxShadow: palette.flat
                          ? null
                          : [
                              BoxShadow(
                                color: palette.orbGlow,
                                blurRadius: 11,
                                offset: const Offset(0, 2),
                              ),
                              BoxShadow(
                                color: palette.orbShadow,
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                    ),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(activeItem.icon, size: 14, color: palette.orbForeground),
                        const SizedBox(height: 1),
                        Text(
                          activeItem.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.orbForeground,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            height: 1.05,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MiniWaveClipper extends CustomClipper<Path> {
  const _MiniWaveClipper({required this.geometry});
  final BottomWaveGeometry geometry;

  @override
  Path getClip(Size size) => geometry.buildFillPath(size.height);

  @override
  bool shouldReclip(covariant _MiniWaveClipper old) =>
      old.geometry.curX != geometry.curX ||
      old.geometry.width != geometry.width ||
      old.geometry.r2 != geometry.r2;
}

class _MiniWaveStrokePainter extends CustomPainter {
  const _MiniWaveStrokePainter({
    required this.geometry,
    required this.palette,
  });

  final BottomWaveGeometry geometry;
  final WaterRippleNavPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;

    if (palette.flat) {
      paint.color = palette.waveEdgeStroke;
    } else {
      final cxNorm = (geometry.curX / size.width).clamp(0.0, 1.0);
      final span = ((geometry.dx * 1.55) / size.width).clamp(0.14, 0.36);
      paint.shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          palette.waveEdgeStroke,
          palette.waveMidStroke,
          palette.wavePeakStroke,
          palette.waveMidStroke,
          palette.waveEdgeStroke,
        ],
        stops: [
          0.0,
          (cxNorm - span).clamp(0.0, cxNorm),
          cxNorm,
          (cxNorm + span).clamp(cxNorm, 1.0),
          1.0,
        ],
      ).createShader(Offset.zero & size);
    }

    canvas.drawPath(geometry.buildTopWavePath(), paint);
  }

  @override
  bool shouldRepaint(covariant _MiniWaveStrokePainter old) =>
      old.geometry.curX != geometry.curX ||
      old.geometry.width != geometry.width ||
      old.palette.wavePeakStroke != palette.wavePeakStroke ||
      old.palette.flat != palette.flat;
}

/// 液态胶囊可交互迷你预览（临界阻尼弹簧透镜 + 5 页签点击试手感）。
class _MiniCapsuleNavPreview extends StatefulWidget {
  const _MiniCapsuleNavPreview({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.flat,
    required this.onSelect,
  });

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final bool flat;
  final ValueChanged<int> onSelect;

  @override
  State<_MiniCapsuleNavPreview> createState() => _MiniCapsuleNavPreviewState();
}

class _MiniCapsuleNavPreviewState extends State<_MiniCapsuleNavPreview>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final ValueNotifier<({double x, double vel})> _motion;

  CriticallyDampedSpring? _spring;
  Duration _startElapsed = Duration.zero;
  bool _hasStarted = false;
  double _lastInnerWidth = 0.0;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _motion = ValueNotifier<({double x, double vel})>((x: 0.0, vel: 0.0));
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motion.dispose();
    super.dispose();
  }

  double _slotLeft(int idx, double innerWidth) {
    final count = widget.items.length;
    if (count <= 0 || innerWidth <= 0) return 0.0;
    return idx.clamp(0, count - 1) * (innerWidth / count);
  }

  void _startSpringTo(double targetX) {
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || (targetX - _motion.value.x).abs() < 0.01) {
      _ticker.stop();
      _spring = null;
      _motion.value = (x: targetX, vel: 0.0);
      return;
    }
    _spring = CriticallyDampedSpring(
      start: _motion.value.x,
      target: targetX,
      initialVelocity: _motion.value.vel,
      omega: 10.5,
    );
    _hasStarted = false;
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final spring = _spring;
    if (spring == null) {
      _ticker.stop();
      return;
    }
    if (!_hasStarted) {
      _startElapsed = elapsed;
      _hasStarted = true;
    }
    final dt = (elapsed - _startElapsed).inMicroseconds / 1e6;
    if (spring.isSettled(dt)) {
      _motion.value = (x: spring.target, vel: 0.0);
      _spring = null;
      _ticker.stop();
      return;
    }
    _motion.value = (x: spring.positionAt(dt), vel: spring.velocityAt(dt));
  }

  @override
  void didUpdateWidget(_MiniCapsuleNavPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_initialized && _lastInnerWidth > 0 && oldWidget.selectedIndex != widget.selectedIndex) {
      _startSpringTo(_slotLeft(widget.selectedIndex, _lastInnerWidth));
    }
  }

  void _syncWidth(double innerWidth) {
    if (innerWidth <= 0) return;
    if (!_initialized) {
      _initialized = true;
      _lastInnerWidth = innerWidth;
      _motion.value = (x: _slotLeft(widget.selectedIndex, innerWidth), vel: 0.0);
      return;
    }
    if ((innerWidth - _lastInnerWidth).abs() > 0.5) {
      _lastInnerWidth = innerWidth;
      _motion.value = (x: _slotLeft(widget.selectedIndex, innerWidth), vel: 0.0);
      _spring = null;
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeIdx = widget.selectedIndex.clamp(0, widget.items.length - 1);
    const pillRadius = BorderRadius.all(Radius.circular(999));

    final lensBase = Color.lerp(t.surface, t.accent, isDark ? 0.22 : 0.12)!
        .withValues(alpha: isDark ? 0.92 : 0.96);
    final lensPeak = Color.lerp(
      lensBase,
      Color.lerp(t.accent, Colors.white, isDark ? 0.34 : 0.45)!,
      isDark ? 0.30 : 0.24,
    )!
        .withValues(alpha: isDark ? 0.95 : 0.98);
    final lensBorder = widget.flat
        ? t.accent
        : t.accent.withValues(alpha: isDark ? 0.56 : 0.44);

    final shell = Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: pillRadius,
        color: widget.flat ? t.surface : t.glass.withValues(alpha: isDark ? 0.76 : 0.86),
        border: Border.all(
          color: widget.flat
              ? t.line
              : (isDark ? Colors.white.withValues(alpha: 0.14) : t.hairline),
          width: 0.9,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final innerW = constraints.maxWidth;
          final slotW = innerW / widget.items.length;
          _syncWidth(innerW);

          return Stack(
            clipBehavior: Clip.none,
            children: [
              ValueListenableBuilder<({double x, double vel})>(
                valueListenable: _motion,
                builder: (context, m, child) {
                  final stretchX = disableAnimations
                      ? 1.0
                      : 1.0 + math.min(0.08, m.vel.abs() / 3600.0);
                  return Positioned(
                    left: m.x,
                    top: 0,
                    bottom: 0,
                    width: slotW,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(stretchX, 1.0, 1.0),
                      child: child,
                    ),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: pillRadius,
                    color: widget.flat ? t.accentSoft : null,
                    gradient: widget.flat
                        ? null
                        : RadialGradient(
                            center: const Alignment(-0.32, -0.65),
                            radius: 1.35,
                            colors: [lensPeak, lensBase],
                          ),
                    border: Border.all(color: lensBorder, width: 1.0),
                  ),
                ),
              ),
              Row(
                children: List<Widget>.generate(widget.items.length, (i) {
                  final item = widget.items[i];
                  final sel = i == safeIdx;
                  final fg = sel ? t.accent : t.text3;
                  return Expanded(
                    child: PressableScale(
                      pressedScale: 0.92,
                      onTap: () => widget.onSelect(i),
                      child: AnimatedScale(
                        scale: sel ? 1.04 : 1.0,
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(item.icon, size: 14, color: fg),
                            const SizedBox(height: 1),
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 8.5,
                                fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );

    return ClipRRect(
      borderRadius: pillRadius,
      child: widget.flat
          ? shell
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: shell,
            ),
    );
  }
}

/// 悬浮球模式迷你预览：左侧 9×42dp 贴边圆柱 + 中央圆形五宫菜单示意 + 右下角迷你悬浮球。
class _MiniAssistiveNavPreview extends StatelessWidget {
  const _MiniAssistiveNavPreview({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.flat,
    required this.onSelect,
  });

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final bool flat;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeIdx = selectedIndex.clamp(0, items.length - 1);
    final activeItem = items[safeIdx];
    final borderCol = flat ? t.accent : t.accent.withValues(alpha: isDark ? 0.56 : 0.44);
    final glassFill = flat ? t.surface : t.glass.withValues(alpha: isDark ? 0.86 : 0.92);

    const discSize = 116.0;
    const discCenter = discSize / 2.0;
    const radialR = 39.0;

    return Stack(
      children: [
        // 1. 左侧边缘 9×42dp 贴边竖向圆柱
        Positioned(
          left: 6,
          top: (200.0 - 42.0) / 2.0,
          child: Container(
            key: const ValueKey<String>('nav_preview_assistive_pill'),
            width: 9,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: glassFill,
              border: Border.all(color: borderCol, width: 1.0),
              boxShadow: flat
                  ? null
                  : [
                      BoxShadow(
                        color: t.accent.withValues(alpha: isDark ? 0.24 : 0.16),
                        blurRadius: 8,
                      ),
                    ],
            ),
            alignment: Alignment.center,
            child: Container(
              width: 2.5,
              height: 18,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: t.accent,
              ),
            ),
          ),
        ),

        // 2. 中央圆形五宫菜单示意（支持点击 5 项切换预览激活项）
        Center(
          child: Container(
            key: const ValueKey<String>('nav_preview_assistive_disc'),
            width: discSize,
            height: discSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: glassFill,
              border: Border.all(color: borderCol, width: 1.25),
              boxShadow: flat
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                      BoxShadow(
                        color: t.accent.withValues(alpha: isDark ? 0.22 : 0.14),
                        blurRadius: 16,
                      ),
                    ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 内环呼应线
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: t.accent.withValues(alpha: flat ? 0.55 : 0.32),
                      width: 1.0,
                    ),
                  ),
                ),
                // 中心微缩关闭键
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.surface,
                    border: Border.all(color: t.hairline, width: 0.8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(LucideIcons.x, size: 11, color: t.text2),
                ),
                // 五边形 5 项图标
                for (var i = 0; i < items.length; i++)
                  Builder(
                    builder: (context) {
                      final ang = (-90.0 + i * (360.0 / items.length)) * math.pi / 180.0;
                      final x = discCenter + radialR * math.cos(ang);
                      final y = discCenter + radialR * math.sin(ang);
                      final sel = i == safeIdx;
                      return Positioned(
                        left: x - 14,
                        top: y - 14,
                        width: 28,
                        height: 28,
                        child: PressableScale(
                          pressedScale: 0.90,
                          onTap: () => onSelect(i),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: sel ? t.accentSoft : Colors.transparent,
                              border: Border.all(
                                color: sel ? borderCol : Colors.transparent,
                                width: 0.9,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              items[i].icon,
                              size: 13,
                              color: sel ? t.accent : t.text2,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),

        // 3. 右下角迷你悬浮球（36×36）
        Positioned(
          right: 12,
          bottom: 12,
          child: PressableScale(
            pressedScale: 0.90,
            onTap: () => onSelect((safeIdx + 1) % items.length),
            child: Container(
              key: const ValueKey<String>('nav_preview_assistive_ball'),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: glassFill,
                border: Border.all(color: borderCol, width: 1.2),
                boxShadow: flat
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                        BoxShadow(
                          color: t.accent.withValues(alpha: isDark ? 0.24 : 0.14),
                          blurRadius: 10,
                        ),
                      ],
              ),
              alignment: Alignment.center,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.accentSoft,
                  border: Border.all(color: borderCol, width: 0.9),
                ),
                alignment: Alignment.center,
                child: Icon(activeItem.icon, size: 12, color: t.accent),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
