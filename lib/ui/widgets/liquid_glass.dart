import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Renders Anchor's signature nautical bathymetric contour wave pattern
/// behind the canvas (matching `anchor-pwa`'s `.ap-contour-bg`).
/// Wrapped in [RepaintBoundary] for 60fps scrolling performance.
class AnchorContourBackground extends StatelessWidget {
  const AnchorContourBackground({
    super.key,
    required this.skinId,
  });

  final String skinId;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (skinId == 'pure-print') {
      return ColoredBox(color: t.canvas);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strokeColor = isDark
        ? Colors.white.withValues(alpha: 0.055)
        : t.text1.withValues(alpha: 0.06);

    return RepaintBoundary(
      child: ColoredBox(
        color: t.canvas,
        child: CustomPaint(
          painter: _ContourWavePainter(color: strokeColor),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ContourWavePainter extends CustomPainter {
  const _ContourWavePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..isAntiAlias = true;

    // Three organic topographic contour centers tiled smoothly over viewport
    final centers = [
      (Offset(size.width * 0.22, size.height * 0.24), 7, 1.0),
      (Offset(size.width * 0.84, size.height * 0.52), 8, 1.15),
      (Offset(size.width * 0.30, size.height * 0.84), 6, 0.95),
    ];

    for (final (center, rings, scale) in centers) {
      for (var r = 1; r <= rings; r++) {
        final baseRadius = (26.0 + r * 30.0) * scale;
        final path = Path();
        const steps = 64;
        for (var i = 0; i <= steps; i++) {
          final theta = (i / steps) * math.pi * 2;
          // Organic bathymetric wobble using harmonic sine/cosine waves
          final wobble = 1.0 +
              0.12 * math.sin(theta * 2 + r * 0.45) +
              0.07 * math.cos(theta * 3 - r * 0.3) +
              0.04 * math.sin(theta * 5 + r * 0.2);
          final rad = baseRadius * wobble;
          final x = center.dx + rad * math.cos(theta) * 1.15;
          final y = center.dy + rad * math.sin(theta) * 0.88;
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        path.close();
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ContourWavePainter old) => old.color != color;
}

/// Implements Anchor PWA's `.ap-lg` Liquid Glass 4-part recipe:
/// 1. Real `BackdropFilter` frosted blur
/// 2. Top-left radial specular sheen
/// 3. Subtle refractive rim highlight border + elevation shadow
/// 4. **140° 折射描边层**（`.ap-lg::after` 的 `--lg-edge` 渐变描边，1px 沿圆角描边）
///
/// 第 4 层是 PWA 与 Flutter 观感差异的关键：PWA 用 `mask: content-box exclude`
/// 把 140° 四段白色渐变（0.65 → 0.06 → 0.04 → 0.4）裁成 1px 描边；
/// Flutter 侧用 [CustomPaint] 前景画同角度渐变描边，纯印皮肤（`pure-print`）不绘。
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.blur = 18.0,
    this.tint,
    this.padding,
    this.showShadow = true,
    this.isLens = false,
    this.showTopHighlight = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final Color? tint;
  final EdgeInsetsGeometry? padding;
  final bool showShadow;
  final bool isLens;

  /// 顶部 1px 内高光（`.ap-lg` 的 `inset 0 1px 0 rgba(255,255,255,var(--lg-hi))`），
  /// 目前仅看板页 TAB 栏等「字段级」玻璃需要显式打开。
  final bool showTopHighlight;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final flat = context.cardTokens.flat;
    final fillColor = tint ??
        (isLens
            ? t.lens.withValues(alpha: isDark ? 0.82 : 0.90)
            : t.glass.withValues(alpha: isDark ? 0.68 : 0.78));
    final rimColor = isDark
        ? Colors.white.withValues(alpha: isLens ? 0.20 : 0.13)
        : Colors.white.withValues(alpha: 0.85);
    final specularColor = isDark
        ? Colors.white.withValues(alpha: isLens ? 0.12 : 0.07)
        : Colors.white.withValues(alpha: isLens ? 0.55 : 0.38);

    // 140° 折射描边四段色（对齐 PWA `--lg-edge` 浅/深两套）
    final edgeColors = isDark
        ? <Color>[
            const Color(0xFFCEE8F8).withValues(alpha: 0.26),
            const Color(0xFFCEE8F8).withValues(alpha: 0.04),
            const Color(0xFFCEE8F8).withValues(alpha: 0.03),
            const Color(0xFFCEE8F8).withValues(alpha: 0.15),
          ]
        : <Color>[
            Colors.white.withValues(alpha: 0.65),
            Colors.white.withValues(alpha: 0.06),
            Colors.white.withValues(alpha: 0.04),
            Colors.white.withValues(alpha: 0.40),
          ];
    final stops = isDark
        ? const <double>[0.0, 0.38, 0.62, 1.0]
        : const <double>[0.0, 0.38, 0.62, 1.0];

    return Container(
      decoration: showShadow
          ? BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.09),
                  blurRadius: isLens ? 10 : 22,
                  offset: Offset(0, isLens ? 3 : 8),
                ),
              ],
            )
          : null,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: CustomPaint(
            // 前景绘制 1px 140° 渐变描边（PWA `.ap-lg::after`）；纯印皮肤不绘
            foregroundPainter: flat
                ? null
                : _LiquidEdgePainter(
                    radius: borderRadius,
                    colors: edgeColors,
                    stops: stops,
                    topHighlight: showTopHighlight
                        ? (isDark
                            ? const Color(0xFFD4ECFA).withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.90))
                        : null,
                  ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: borderRadius,
                border: Border.all(color: rimColor, width: 0.8),
                gradient: RadialGradient(
                  center: const Alignment(-0.65, -1.0),
                  radius: 1.5,
                  colors: [specularColor, Colors.transparent],
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 液态玻璃 140° 折射描边 + 可选顶部内高光（对齐 PWA `.ap-lg::after` / `.ap-lg` 的 inset shadow）。
class _LiquidEdgePainter extends CustomPainter {
  const _LiquidEdgePainter({
    required this.radius,
    required this.colors,
    required this.stops,
    this.topHighlight,
  });

  final BorderRadius radius;
  final List<Color> colors;
  final List<double> stops;
  final Color? topHighlight;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = radius.toRRect(Offset.zero & size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..isAntiAlias = true
      ..shader = LinearGradient(
        // CSS 140deg：从左上往右下偏（CSS 角度 0deg = 向上，顺时针递增）
        begin: Alignment.centerLeft,
        end: Alignment.bottomRight,
        colors: colors,
        stops: stops,
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect.deflate(0.5), paint);
    final top = topHighlight;
    if (top != null) {
      // 顶部 1px 内高光：裁掉左右圆角段，只保留顶边直线部分
      final clip = Path()..addRRect(rrect);
      canvas.save();
      canvas.clipPath(clip);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, 1),
        Paint()..color = top,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidEdgePainter old) =>
      old.radius != radius ||
      old.topHighlight != topHighlight ||
      old.colors != colors ||
      old.stops != stops;
}

/// 全圆角液态胶囊分段切换器（v1.11.1 升级）：
///
/// 特点：
/// - 外层轨道与内部激活滑块均采用饱满全圆角胶囊（`BorderRadius.circular(999)`），
///   外层液态磨砂 + 细描边（`pure-print` 退化为扁平实线框）；
/// - 独立激活滑块由内部 `Ticker` + 解析临界阻尼弹簧（`omega = 13.5`）连续物理驱动，
///   滑行过程中叠加速度比例横向液态拉伸 `scaleX = 1.0 + min(0.06, |vel| / 4200)`；
/// - 滑块带顶部折射高光、细腻投影与动态跟随 `tokens.accent` 的柔光描边，
///   100% 适配深浅模式、5 档强调色、11 套诗境皮肤与 `pure-print` 退化；
/// - 仅通过 `ValueListenableBuilder` 局部重绘滑块（零父级重建），并尊重
///   `MediaQuery.disableAnimationsOf(context)`。
class LiquidSegmentedBar<T> extends StatefulWidget {
  const LiquidSegmentedBar({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.icons,
    this.height = 40.0,
    this.flatOverride,
    this.commitAfterSettle = false,
  }) : assert(options.length > 0);

  final T value;
  final List<({T key, String label})> options;
  final ValueChanged<T> onChanged;

  /// 可选选项图标映射（展示在文案左侧，与文字同步跟随激活强调色）。
  final Map<T, IconData>? icons;

  /// 分段条总高度（含上下内边距），默认 `40.0`。
  final double height;

  /// 仅在需要显式覆盖皮肤平面模式（如单元测试）时传入；默认读取 `context.cardTokens.flat`。
  final bool? flatOverride;

  /// 仅用于全应用级重型切换（明暗模式 / 全局字号）：
  /// 开启后滑块先以干脆的快弹簧（omega = 16.5，~210ms 全程 120fps）完整滑到位停稳，
  /// 落位瞬间再提交 `onChanged`，彻底杜绝「滑一半空中卡死」的断帧感。
  final bool commitAfterSettle;

  @override
  State<LiquidSegmentedBar<T>> createState() => _LiquidSegmentedBarState<T>();
}

class _LiquidSegmentedBarState<T> extends State<LiquidSegmentedBar<T>>
    with SingleTickerProviderStateMixin {
  static const double _springOmega = 13.5;
  static const double _fastSettleOmega = 16.5;
  static const double _innerPadding = 3.5;
  static const BorderRadius _pillRadius = BorderRadius.all(Radius.circular(999));

  late final Ticker _ticker;
  late final ValueNotifier<({double x, double vel})> _thumbMotion;
  late T _activeValue;
  T? _pendingCommitValue;

  CriticallyDampedSpring? _spring;
  Duration _springStartElapsed = Duration.zero;
  bool _hasStartedElapsed = false;
  double _lastInnerWidth = 0.0;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _activeValue = widget.value;
    _thumbMotion = ValueNotifier<({double x, double vel})>((x: 0.0, vel: 0.0));
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _pendingCommitValue = null;
    _ticker.dispose();
    _thumbMotion.dispose();
    super.dispose();
  }

  int _selectedIndex() {
    final idx = widget.options.indexWhere((o) => o.key == _activeValue);
    return idx < 0 ? 0 : idx;
  }

  double _slotLeft(int index, double innerWidth) {
    final count = widget.options.length;
    if (count <= 0 || innerWidth <= 0) return 0.0;
    final clamped = index.clamp(0, count - 1);
    return clamped * (innerWidth / count);
  }

  void _startSpringTo(double targetX, {double? omega}) {
    final cur = _thumbMotion.value;
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || (targetX - cur.x).abs() < 0.01) {
      _ticker.stop();
      _spring = null;
      _thumbMotion.value = (x: targetX, vel: 0.0);
      _flushPendingCommit();
      return;
    }
    _spring = CriticallyDampedSpring(
      start: cur.x,
      target: targetX,
      initialVelocity: cur.vel,
      omega: omega ?? _springOmega,
    );
    if (!_ticker.isActive) {
      _springStartElapsed = Duration.zero;
      _hasStartedElapsed = true;
      _ticker.start();
    } else {
      _hasStartedElapsed = false;
    }
  }

  void _flushPendingCommit() {
    final pending = _pendingCommitValue;
    if (pending == null) return;
    _pendingCommitValue = null;
    if (mounted) {
      widget.onChanged(pending);
    }
  }

  void _onTick(Duration elapsed) {
    final spring = _spring;
    if (spring == null) {
      _ticker.stop();
      return;
    }
    if (!_hasStartedElapsed) {
      _springStartElapsed = elapsed;
      _hasStartedElapsed = true;
    }
    final dtSec = (elapsed - _springStartElapsed).inMicroseconds / 1e6;
    final pos = spring.positionAt(dtSec);
    final vel = spring.velocityAt(dtSec);
    // commitAfterSettle 模式下以 0.45px 视觉到位阈值即刻收口并触发回调，既完整丝滑又干脆不拖沓
    final isDone = _pendingCommitValue != null
        ? ((pos - spring.target).abs() < 0.45 && vel.abs() < 6.0)
        : spring.isSettled(dtSec);
    if (isDone) {
      _thumbMotion.value = (x: spring.target, vel: 0.0);
      _spring = null;
      _ticker.stop();
      _flushPendingCommit();
      return;
    }
    _thumbMotion.value = (x: pos, vel: vel);
  }

  @override
  void didUpdateWidget(LiquidSegmentedBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final valueChanged = oldWidget.value != widget.value;
    if (valueChanged) {
      _pendingCommitValue = null;
      _activeValue = widget.value;
    }
    if (_initialized && _lastInnerWidth > 0) {
      if (valueChanged || oldWidget.options.length != widget.options.length) {
        _startSpringTo(_slotLeft(_selectedIndex(), _lastInnerWidth));
      }
    }
  }

  void _syncInnerWidth(double innerWidth) {
    if (innerWidth <= 0) return;
    if (!_initialized) {
      _initialized = true;
      _lastInnerWidth = innerWidth;
      _thumbMotion.value = (
        x: _slotLeft(_selectedIndex(), innerWidth),
        vel: 0.0,
      );
      return;
    }
    if ((innerWidth - _lastInnerWidth).abs() > 0.5) {
      final oldW = _lastInnerWidth;
      _lastInnerWidth = innerWidth;
      final newTarget = _slotLeft(_selectedIndex(), innerWidth);
      if (_spring == null) {
        _thumbMotion.value = (x: newTarget, vel: 0.0);
      } else {
        final scaledX = oldW > 0 ? (_thumbMotion.value.x / oldW) * innerWidth : newTarget;
        _thumbMotion.value = (x: scaledX, vel: 0.0);
        _startSpringTo(newTarget);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFlat = widget.flatOverride ?? context.cardTokens.flat;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final selectedIdx = _selectedIndex();

    final trackBg = isFlat
        ? t.bgSubtle
        : (isDark
            ? Color.lerp(t.glass, const Color(0xFF070B10), 0.48)!
                .withValues(alpha: 0.78)
            : Color.lerp(t.bgSubtle, t.glass, 0.45)!.withValues(alpha: 0.86));
    final trackTopSheen = Color.alphaBlend(
      (isDark ? Colors.white : Colors.white)
          .withValues(alpha: isDark ? 0.05 : 0.30),
      trackBg,
    );
    final trackBorder = isFlat
        ? t.line
        : (isDark
            ? Colors.white.withValues(alpha: 0.11)
            : t.hairline.withValues(alpha: 0.92));

    // 对齐 PWA `.m-seg-thumb`：深色模式使用深邃暗调玻璃基底（绝不把 13% 透明的 t.lens 放大到 92%），
    // 保证强调色文字/图标在胶囊上清晰锐利，并带细腻强调色柔光描边与顶部高光。
    final thumbBase = isDark
        ? Color.lerp(t.glass, const Color(0xFF080D13), 0.42)!
            .withValues(alpha: 0.95)
        : t.surface;
    final thumbPeak = isDark
        ? Color.lerp(t.surface, t.text1, 0.09)!.withValues(alpha: 0.94)
        : Color.lerp(t.surface, Colors.white, 0.65)!;
    final thumbBorder = isFlat
        ? t.accent
        : (isDark
            ? Color.lerp(t.accent, t.hairline, 0.46)!.withValues(alpha: 0.82)
            : Color.lerp(t.accent, t.hairline, 0.62)!);

    final innerTrack = SizedBox(
      height: math.max(24.0, widget.height - _innerPadding * 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final innerWidth = constraints.maxWidth;
          final segWidth = innerWidth / widget.options.length;
          _syncInnerWidth(innerWidth);

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. 连续物理滑块胶囊（临界阻尼弹簧 + 横向液态拉伸，零父级重建）
              ValueListenableBuilder<({double x, double vel})>(
                valueListenable: _thumbMotion,
                builder: (context, motion, child) {
                  final scaleX = disableAnimations
                      ? 1.0
                      : 1.0 + math.min(0.06, motion.vel.abs() / 4200.0);
                  return Positioned(
                    left: motion.x,
                    top: 0,
                    bottom: 0,
                    width: segWidth,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(scaleX, 1.0, 1.0),
                      child: child,
                    ),
                  );
                },
                child: RepaintBoundary(
                  child: _LiquidSegmentedThumb(
                    key: const ValueKey<String>('liquid_segmented_thumb'),
                    flat: isFlat,
                    isDark: isDark,
                    flatFill: t.surface,
                    thumbPeak: thumbPeak,
                    thumbBase: thumbBase,
                    thumbBorder: thumbBorder,
                    accent: t.accent,
                  ),
                ),
              ),

              // 2. 分段选项行
              Row(
                children: List<Widget>.generate(widget.options.length, (i) {
                  final opt = widget.options[i];
                  final selected = i == selectedIdx;
                  final icon = widget.icons?[opt.key];
                  final fg = selected ? t.accent : t.text3;

                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: selected,
                      label: opt.label,
                      child: PressableScale(
                        pressedScale: 0.95,
                        onTap: () {
                          if (selected) return;
                          if (widget.commitAfterSettle && !disableAnimations) {
                            _pendingCommitValue = opt.key;
                            setState(() => _activeValue = opt.key);
                            if (_initialized && _lastInnerWidth > 0) {
                              _startSpringTo(
                                _slotLeft(i, _lastInnerWidth),
                                omega: _fastSettleOmega,
                              );
                            } else {
                              _flushPendingCommit();
                            }
                          } else {
                            _pendingCommitValue = null;
                            widget.onChanged(opt.key);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: AnimatedScale(
                              scale: selected ? 1.03 : 1.0,
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (icon != null) ...[
                                    Icon(icon, size: 14, color: fg),
                                    const SizedBox(width: 4),
                                  ],
                                  Flexible(
                                    child: AnimatedDefaultTextStyle(
                                      duration: disableAnimations
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      curve: Curves.easeOutCubic,
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 13,
                                        fontWeight:
                                            selected ? FontWeight.w700 : FontWeight.w500,
                                        height: 1.1,
                                      ),
                                      child: Text(
                                        opt.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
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
                  );
                }),
              ),
            ],
          );
        },
      ),
    );

    final trackShell = Container(
      padding: const EdgeInsets.all(_innerPadding),
      decoration: BoxDecoration(
        borderRadius: _pillRadius,
        color: isFlat ? trackBg : null,
        gradient: isFlat
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [trackTopSheen, trackBg],
                stops: const [0.0, 0.45],
              ),
        border: Border.all(color: trackBorder, width: isFlat ? 1.0 : 0.9),
      ),
      child: innerTrack,
    );

    // 去掉包裹整条滑块的逐帧 BackdropFilter 离屏模糊（安卓中端机高开销导致滑行掉帧），
    // 改用分层暗调渐变玻璃底 + 顶部折射高光，视觉对齐 PWA 且 60/120fps 零卡顿。
    return ClipRRect(
      borderRadius: _pillRadius,
      child: trackShell,
    );
  }
}

class _LiquidSegmentedThumb extends StatelessWidget {
  const _LiquidSegmentedThumb({
    super.key,
    required this.flat,
    required this.isDark,
    required this.flatFill,
    required this.thumbPeak,
    required this.thumbBase,
    required this.thumbBorder,
    required this.accent,
  });

  final bool flat;
  final bool isDark;
  final Color flatFill;
  final Color thumbPeak;
  final Color thumbBase;
  final Color thumbBorder;
  final Color accent;

  static const BorderRadius _pillRadius = BorderRadius.all(Radius.circular(999));

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: _pillRadius,
        color: flat ? flatFill : null,
        gradient: flat
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [thumbPeak, thumbBase],
              ),
        border: Border.all(
          color: thumbBorder,
          width: flat ? 1.15 : 1.0,
        ),
        boxShadow: flat
            ? null
            : [
                BoxShadow(
                  color: accent.withValues(alpha: isDark ? 0.18 : 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 1.5),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 2.5),
                ),
              ],
      ),
      child: flat
          ? null
          : ClipRRect(
              borderRadius: _pillRadius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 底部强调色柔和径向微光（对齐 PWA `.m-seg-thumb` radial-gradient 50% 88%）
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, 0.82),
                        radius: 1.05,
                        colors: [
                          accent.withValues(alpha: isDark ? 0.20 : 0.11),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // 顶部玻璃折射高光丝线
                  Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      height: 1.0,
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: isDark ? 0.24 : 0.92),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Standard Anchor card (`.ap-card`)：立体卡片（渐变纸面 + 描边 + 分级投影）。
///
/// 对齐 PWA v1.9.0 的立体卡片体系：渐变由 `surface / canvas` 派生（见 [AnchorCardTokens]），
/// 纯印皮肤自动退平面线框。长列表仍走实色渐变而非 `backdrop-filter`，保证 60fps。
BoxDecoration anchorCardDecoration(
  BuildContext context, {
  double radius = 15,
  Color? borderColor,
  bool pressed = false,
  bool small = false,
}) {
  return context.cardTokens.decoration(
    radius: radius,
    borderColor: borderColor,
    pressed: pressed,
    small: small,
  );
}

/// 可按压的立体卡片容器：按下时切换 `--card-sh-press` 投影 + 轻微缩放。
///
/// 适用场景：可点击的立体控件（如 [AnchorSquareIconButton] 方形圆角图标按钮）。
/// 与 [PressableScale] 的差异：本组件自身持有按压态，因此能把按下时的投影变化一并绘出
/// （对齐 PWA `.m-iconbtn:active { box-shadow: var(--card-hi), var(--card-sh-press) }`）。
class AnchorCardPressable extends StatefulWidget {
  const AnchorCardPressable({
    super.key,
    required this.child,
    this.onTap,
    this.radius = 12,
    this.small = true,
    this.pressedScale = 0.985,
    this.margin,
    this.haptics = true,
    this.pressed,
    this.borderColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  /// 使用 `--card-sh-sm` 小投影（密集列表行）
  final bool small;
  final double pressedScale;
  final EdgeInsetsGeometry? margin;
  final bool haptics;

  /// 外部强制按压态（拖拽悬停等场景），非空时忽略内部指针状态
  final bool? pressed;

  /// 覆盖描边色（默认取 `--card-bd`）
  final Color? borderColor;

  @override
  State<AnchorCardPressable> createState() => _AnchorCardPressableState();
}

class _AnchorCardPressableState extends State<AnchorCardPressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.pressed ?? _down;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTapCancel: widget.onTap == null ? null : () => setState(() => _down = false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptics) HapticTap.tap();
              widget.onTap!.call();
            },
      child: AnimatedScale(
        scale: active && widget.onTap != null ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          margin: widget.margin,
          decoration: context.cardTokens.decoration(
            radius: widget.radius,
            small: widget.small,
            pressed: active,
            borderColor: widget.borderColor,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 立体方形圆角图标按钮（对齐 PWA `.m-iconbtn`）：关闭 / 返回 / 取消等图标按钮统一外观。
///
/// 职责：
/// - 与卡片同一套立体令牌：顶部提亮渐变 + `--card-bd` 描边 + `--card-sh-sm` 小投影，
///   按压切 `--card-sh-press` 并缩放到 [pressedScale]（默认 0.94，对齐 PWA `scale(0.94)`）；
/// - 纯印皮肤下由 [AnchorCardTokens] 自动退为平面实色（无渐变、无投影）；
/// - 命中区固定 [size]×[size]（默认 36，与 PWA 一致），圆角默认 11。
///
/// 协作对象：`settings_sheet.dart`、`search_sheet.dart`、`doc_reader_sheet.dart`、
/// `knowledge_planet_page.dart` 等所有关闭 / 返回按钮；`anchor_card_tokens.dart` 提供视觉令牌。
class AnchorSquareIconButton extends StatelessWidget {
  const AnchorSquareIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 36,
    this.radius = 11,
    this.iconSize = 17,
    this.iconColor,
    this.backgroundColor,
    this.haptics = true,
  }) : customIcon = null;

  /// 自定义图标形态（不走 lucide 字体图标）：例如知识星球的横竖屏切换 / 聚焦准星，
  /// 传入的 [customIcon] 由调用方自行按 [size] 绘制，颜色由调用方决定。
  const AnchorSquareIconButton.custom({
    super.key,
    required Widget this.customIcon,
    required this.onTap,
    this.tooltip,
    this.size = 36,
    this.radius = 11,
    this.iconSize = 17,
    this.iconColor,
    this.backgroundColor,
    this.haptics = true,
  }) : icon = null;

  final IconData? icon;

  /// 自定义图标：非空时忽略 [icon] / [iconSize]，直接作为按钮内容居中渲染
  final Widget? customIcon;
  final VoidCallback? onTap;

  /// 无障碍描述 / 长按提示（同时作为语义标签）
  final String? tooltip;

  /// 命中区边长（默认 36，与 PWA `.m-iconbtn` 一致）
  final double size;

  /// 圆角（默认 11，与 PWA 一致）
  final double radius;

  final double iconSize;

  /// 图标颜色覆盖（如强调态、危险操作）；默认 `--text-2`
  final Color? iconColor;

  /// 背景覆盖（如激活态的 `accentSoft`）；默认使用卡片渐变
  final Color? backgroundColor;

  final bool haptics;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final enabled = onTap != null;
    final Widget inner = customIcon != null
        ? customIcon!
        : Icon(
            icon ?? Icons.circle,
            size: iconSize,
            color: enabled ? (iconColor ?? t.text2) : t.text4,
          );
    final child = SizedBox(
      width: size,
      height: size,
      child: Center(child: inner),
    );

    final button = AnchorCardPressable(
      onTap: onTap,
      radius: radius,
      small: true,
      pressedScale: 0.94,
      haptics: haptics,
      child: backgroundColor == null
          ? child
          : DecoratedBox(
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: child,
            ),
    );

    final labelled = tooltip == null
        ? button
        : Tooltip(message: tooltip!, child: button);
    return Semantics(button: true, label: tooltip, enabled: enabled, child: labelled);
  }
}
