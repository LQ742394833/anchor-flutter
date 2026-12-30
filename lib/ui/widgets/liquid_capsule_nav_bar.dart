import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 悬浮液态玻璃胶囊导航栏（iOS 26 风格）常量。
const double kLiquidCapsuleNavHeight = 62.0;
const double kLiquidCapsuleNavHorizontalMargin = 14.0;
const double kLiquidCapsuleNavBottomGap = 10.0;
const double kLiquidCapsuleNavInnerPadding = 5.0;
const double kLiquidCapsuleNavSpringOmega = 10.5;

/// 模式 2 (`capsule`)：悬浮液态玻璃胶囊导航栏（iOS 26 风格）。
///
/// 特点：
/// - 底部悬浮磨砂胶囊（左右 14dp，底距 10dp + safeBottom，高 62dp，全圆角，内边距 5dp）；
/// - 临界阻尼弹簧（`omega = 10.5`）驱动滑动液态透镜，滑行时按速度做横向液态拉伸
///   `scaleX = 1.0 + min(0.08, |velX| / 3600)`；
/// - 全动态跟随 `AnchorTokens.accent`、11 套诗境皮肤及 `pure-print` 墨水屏扁平退化；
/// - 动画由内部 `Ticker` + `ValueNotifier` 局部重绘，零父级重建。
class LiquidCapsuleNavBar extends StatefulWidget {
  const LiquidCapsuleNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.flatOverride,
  }) : assert(items.length > 0);

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final bool? flatOverride;

  @override
  State<LiquidCapsuleNavBar> createState() => _LiquidCapsuleNavBarState();
}

class _LiquidCapsuleNavBarState extends State<LiquidCapsuleNavBar>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final ValueNotifier<({double x, double vel})> _lensMotion;

  CriticallyDampedSpring? _spring;
  Duration _springStartElapsed = Duration.zero;
  bool _hasStartedElapsed = false;
  double _lastInnerWidth = 0.0;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _lensMotion = ValueNotifier<({double x, double vel})>((x: 0.0, vel: 0.0));
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lensMotion.dispose();
    super.dispose();
  }

  double _slotLeft(int index, double innerWidth) {
    final count = widget.items.length;
    if (count <= 0 || innerWidth <= 0) return 0.0;
    final safeIdx = index.clamp(0, count - 1);
    return safeIdx * (innerWidth / count);
  }

  void _startSpringTo(double targetX) {
    final cur = _lensMotion.value;
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || (targetX - cur.x).abs() < 0.01) {
      _ticker.stop();
      _spring = null;
      _lensMotion.value = (x: targetX, vel: 0.0);
      return;
    }
    _spring = CriticallyDampedSpring(
      start: cur.x,
      target: targetX,
      initialVelocity: cur.vel,
      omega: kLiquidCapsuleNavSpringOmega,
    );
    _hasStartedElapsed = false;
    if (!_ticker.isActive) {
      _ticker.start();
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
    if (spring.isSettled(dtSec)) {
      _lensMotion.value = (x: spring.target, vel: 0.0);
      _spring = null;
      _ticker.stop();
      return;
    }
    _lensMotion.value = (
      x: spring.positionAt(dtSec),
      vel: spring.velocityAt(dtSec),
    );
  }

  @override
  void didUpdateWidget(LiquidCapsuleNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_initialized && _lastInnerWidth > 0) {
      if (oldWidget.selectedIndex != widget.selectedIndex ||
          oldWidget.items.length != widget.items.length) {
        _startSpringTo(_slotLeft(widget.selectedIndex, _lastInnerWidth));
      }
    }
  }

  void _syncInnerWidth(double innerWidth) {
    if (innerWidth <= 0) return;
    if (!_initialized) {
      _initialized = true;
      _lastInnerWidth = innerWidth;
      _lensMotion.value = (
        x: _slotLeft(widget.selectedIndex, innerWidth),
        vel: 0.0,
      );
      return;
    }
    if ((innerWidth - _lastInnerWidth).abs() > 0.5) {
      final oldW = _lastInnerWidth;
      _lastInnerWidth = innerWidth;
      final newTarget = _slotLeft(widget.selectedIndex, innerWidth);
      if (_spring == null) {
        _lensMotion.value = (x: newTarget, vel: 0.0);
      } else {
        final scaledX = oldW > 0 ? (_lensMotion.value.x / oldW) * innerWidth : newTarget;
        _lensMotion.value = (x: scaledX, vel: 0.0);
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
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final safeIndex = widget.selectedIndex.clamp(0, widget.items.length - 1);

    const outerRadius = BorderRadius.all(Radius.circular(kLiquidCapsuleNavHeight / 2));
    final capsuleBorderColor = isFlat
        ? t.hairline
        : (isDark
            ? Colors.white.withValues(alpha: 0.16)
            : t.hairline.withValues(alpha: 0.92));

    final shellBg = isFlat
        ? t.surface
        : t.glass.withValues(alpha: isDark ? 0.72 : 0.82);

    final shellTopSheen = Color.alphaBlend(
      (isDark ? Colors.white : t.surface).withValues(alpha: isDark ? 0.12 : 0.36),
      shellBg,
    );

    final lensBase = Color.lerp(
      t.surface,
      t.accent,
      isDark ? 0.22 : 0.13,
    )!
        .withValues(alpha: isDark ? 0.92 : 0.96);
    final lensPeak = Color.lerp(
      lensBase,
      Color.lerp(t.accent, Colors.white, isDark ? 0.34 : 0.45)!,
      isDark ? 0.30 : 0.24,
    )!
        .withValues(alpha: isDark ? 0.94 : 0.98);
    final lensBorder = isFlat
        ? t.accent
        : Color.lerp(
            t.accent,
            isDark ? Colors.white : t.surface,
            isDark ? 0.24 : 0.08,
          )!
            .withValues(alpha: isDark ? 0.62 : 0.48);

    final innerTrack = LayoutBuilder(
      builder: (context, constraints) {
        final innerWidth = constraints.maxWidth;
        final slotWidth = innerWidth / widget.items.length;
        _syncInnerWidth(innerWidth);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 1. 滑动液态透镜（临界阻尼弹簧 + 速度比例横向拉伸）
            ValueListenableBuilder<({double x, double vel})>(
              valueListenable: _lensMotion,
              builder: (context, motion, child) {
                final stretchX = disableAnimations
                    ? 1.0
                    : 1.0 + math.min(0.08, motion.vel.abs() / 3600.0);
                return Positioned(
                  left: motion.x,
                  top: 0,
                  bottom: 0,
                  width: slotWidth,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(stretchX, 1.0, 1.0),
                    child: child,
                  ),
                );
              },
              child: RepaintBoundary(
                child: _LiquidCapsuleLens(
                  key: const ValueKey<String>('liquid_capsule_nav_lens'),
                  flat: isFlat,
                  isDark: isDark,
                  flatFill: t.accentSoft,
                  lensPeak: lensPeak,
                  lensBase: lensBase,
                  lensBorder: lensBorder,
                  accent: t.accent,
                ),
              ),
            ),

            // 2. 5 大页签槽位（激活项 accent 高亮 + 1.04 轻微缩放）
            Row(
              children: List<Widget>.generate(widget.items.length, (i) {
                final item = widget.items[i];
                final selected = i == safeIndex;
                final fg = selected ? t.accent : t.text3;
                return Expanded(
                  child: Semantics(
                    button: true,
                    selected: selected,
                    label: item.label,
                    child: PressableScale(
                      pressedScale: 0.90,
                      onTap: () => widget.onSelect(i),
                      child: AnimatedScale(
                        scale: selected ? 1.04 : 1.0,
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(item.icon, size: 19, color: fg),
                            const SizedBox(height: 2),
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 10.5,
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                height: 1.05,
                              ),
                            ),
                          ],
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
    );

    final capsuleContent = Container(
      height: kLiquidCapsuleNavHeight,
      padding: const EdgeInsets.all(kLiquidCapsuleNavInnerPadding),
      decoration: BoxDecoration(
        borderRadius: outerRadius,
        color: isFlat ? shellBg : null,
        gradient: isFlat
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [shellTopSheen, shellBg],
                stops: const [0.0, 0.42],
              ),
        border: Border.all(color: capsuleBorderColor, width: 1.0),
      ),
      child: innerTrack,
    );

    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.08,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          kLiquidCapsuleNavHorizontalMargin,
          0,
          kLiquidCapsuleNavHorizontalMargin,
          safeBottom + kLiquidCapsuleNavBottomGap,
        ),
        child: Container(
          key: const ValueKey<String>('liquid_capsule_nav_bar'),
          decoration: BoxDecoration(
            borderRadius: outerRadius,
            boxShadow: isFlat
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.11),
                      blurRadius: isDark ? 28 : 22,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: t.accent.withValues(alpha: isDark ? 0.12 : 0.06),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: outerRadius,
            child: isFlat
                ? capsuleContent
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: capsuleContent,
                  ),
          ),
        ),
      ),
    );
  }
}

class _LiquidCapsuleLens extends StatelessWidget {
  const _LiquidCapsuleLens({
    super.key,
    required this.flat,
    required this.isDark,
    required this.flatFill,
    required this.lensPeak,
    required this.lensBase,
    required this.lensBorder,
    required this.accent,
  });

  final bool flat;
  final bool isDark;
  final Color flatFill;
  final Color lensPeak;
  final Color lensBase;
  final Color lensBorder;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(26));
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: flat ? flatFill : null,
        gradient: flat
            ? null
            : RadialGradient(
                center: const Alignment(-0.35, -0.65),
                radius: 1.35,
                colors: [lensPeak, lensBase],
              ),
        border: Border.all(
          color: lensBorder,
          width: flat ? 1.25 : 1.0,
        ),
        boxShadow: flat
            ? null
            : [
                BoxShadow(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: flat
          ? null
          : ClipRRect(
              borderRadius: radius,
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  height: 1.2,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        Colors.white.withValues(alpha: isDark ? 0.36 : 0.90),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
