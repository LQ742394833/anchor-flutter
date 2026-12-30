import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 模式 3 (`assistive`) 悬浮小白点 + 贴边圆柱 + 圆形五宫菜单尺寸与交互常量。
const double kAssistiveBallSize = 54.0;
const double kAssistiveInnerRingSize = 36.0;
const double kAssistivePillWidth = 11.0;
const double kAssistivePillHeight = 58.0;
const double kAssistivePillInset = 3.0;
const double kAssistivePillBarWidth = 3.5;
const double kAssistivePillBarHeight = 26.0;
const double kAssistiveEdgeSnapZone = 48.0;
const double kAssistiveSnapMargin = 8.0;
const double kAssistiveDefaultRightMargin = 14.0;
const double kAssistiveDefaultBottomOffset = 150.0;
const double kAssistiveHitWidth = 64.0;
const double kAssistiveHitHeight = 78.0;
const double kAssistivePanelSize = 244.0;
const double kAssistiveRadialRadius = 80.0;
const double kAssistiveRadialItemSize = 60.0;
const double kAssistiveCenterCloseSize = 52.0;
const Duration kAssistiveAutoTuckDelay = Duration(milliseconds: 1100);

enum _AssistiveTuckSide { none, left, right }

/// 模式 3 (`assistive`)：悬浮小白点 + 贴边竖向圆柱变形 + 同源滑飞绽放圆形五宫菜单。
///
/// 交互要点：
/// - 挂载在页面 `Stack` 顶层（`Positioned.fill`），空白区域完全穿透不拦截页面滚动/点击；
/// - 54×54 液态玻璃圆球可自由拖拽至安全区任意位置；松手距左右边 <=48dp 时吸附至 8dp，
///   静止 1.1s 后以 480ms `easeOutExpo` 丝滑形变为 11×58dp 贴边竖向圆柱（外层保留加宽透明热区）；
/// - 点击圆点或圆柱，244×244 圆形五宫菜单从圆点/圆柱精确视觉中心滑飞绽放，5 项错峰径向舒展。
class AssistiveTouchNav extends StatefulWidget {
  const AssistiveTouchNav({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.closeTooltip = '关闭',
    this.flatOverride,
  }) : assert(items.length > 0);

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final String closeTooltip;
  final bool? flatOverride;

  @override
  State<AssistiveTouchNav> createState() => _AssistiveTouchNavState();
}

class _AssistiveTouchNavState extends State<AssistiveTouchNav>
    with SingleTickerProviderStateMixin {
  late final AnimationController _menuController;
  late final CurvedAnimation _menuCurve;

  Timer? _tuckTimer;
  bool _positionInitialized = false;
  double _ballX = 0.0;
  double _ballY = 0.0;
  bool _dragging = false;
  _AssistiveTuckSide _tuckSide = _AssistiveTuckSide.none;
  bool _menuOpen = false;

  // 当前布局尺寸缓存，用于拖拽边界、吸附与菜单同源飞出向量计算
  Size _viewport = Size.zero;
  EdgeInsets _safePadding = EdgeInsets.zero;

  // 圆形五宫菜单展开时锁定的目标中心与飞行起点偏移
  Offset _panelTargetCenter = Offset.zero;
  Offset _panelFromDelta = Offset.zero;

  @override
  void initState() {
    super.initState();
    _menuController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
      reverseDuration: const Duration(milliseconds: 340),
    );
    _menuCurve = CurvedAnimation(
      parent: _menuController,
      curve: Curves.easeOutExpo,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _tuckTimer?.cancel();
    _menuCurve.dispose();
    _menuController.dispose();
    super.dispose();
  }

  double _minBallX() => 4.0;
  double _maxBallX(double width) => math.max(4.0, width - kAssistiveBallSize - 4.0);
  double _minBallY(EdgeInsets pad) => pad.top + kToolbarHeight + 8.0;
  double _maxBallY(double height, EdgeInsets pad) =>
      math.max(_minBallY(pad), height - pad.bottom - kAssistiveBallSize - 16.0);

  void _syncViewport(Size size, EdgeInsets pad) {
    _viewport = size;
    _safePadding = pad;
    if (size.width <= 0 || size.height <= 0) return;

    if (!_positionInitialized) {
      _positionInitialized = true;
      _ballX = (size.width - kAssistiveBallSize - kAssistiveDefaultRightMargin)
          .clamp(_minBallX(), _maxBallX(size.width));
      _ballY = (size.height - kAssistiveBallSize - pad.bottom - kAssistiveDefaultBottomOffset)
          .clamp(_minBallY(pad), _maxBallY(size.height, pad));
      return;
    }

    _ballX = _ballX.clamp(_minBallX(), _maxBallX(size.width));
    _ballY = _ballY.clamp(_minBallY(pad), _maxBallY(size.height, pad));
  }

  Offset _currentVisualCenter() {
    final cy = _ballY + kAssistiveBallSize / 2.0;
    return switch (_tuckSide) {
      _AssistiveTuckSide.left => Offset(kAssistivePillInset + kAssistivePillWidth / 2.0, cy),
      _AssistiveTuckSide.right => Offset(
          _viewport.width - kAssistivePillInset - kAssistivePillWidth / 2.0,
          cy,
        ),
      _AssistiveTuckSide.none => Offset(_ballX + kAssistiveBallSize / 2.0, cy),
    };
  }

  void _cancelTuckTimer() {
    _tuckTimer?.cancel();
    _tuckTimer = null;
  }

  void _scheduleAutoTuck({Duration delay = kAssistiveAutoTuckDelay}) {
    _cancelTuckTimer();
    if (_menuOpen || _dragging || _viewport.width <= 0) return;

    final nearLeft = _ballX <= kAssistiveEdgeSnapZone;
    final nearRight = (_viewport.width - (_ballX + kAssistiveBallSize)) <= kAssistiveEdgeSnapZone;
    if (!nearLeft && !nearRight) {
      if (_tuckSide != _AssistiveTuckSide.none) {
        setState(() => _tuckSide = _AssistiveTuckSide.none);
      }
      return;
    }

    final snappedX = nearLeft
        ? kAssistiveSnapMargin
        : math.max(kAssistiveSnapMargin, _viewport.width - kAssistiveBallSize - kAssistiveSnapMargin);
    setState(() {
      _ballX = snappedX;
      _tuckSide = _AssistiveTuckSide.none;
    });

    _tuckTimer = Timer(delay, () {
      if (!mounted || _menuOpen || _dragging) return;
      setState(() {
        _tuckSide = nearLeft ? _AssistiveTuckSide.left : _AssistiveTuckSide.right;
      });
    });
  }

  void _handlePanStart(DragStartDetails details) {
    if (_menuOpen) return;
    _cancelTuckTimer();
    setState(() {
      if (_tuckSide == _AssistiveTuckSide.left) {
        _ballX = kAssistiveSnapMargin;
      } else if (_tuckSide == _AssistiveTuckSide.right) {
        _ballX = math.max(
          kAssistiveSnapMargin,
          _viewport.width - kAssistiveBallSize - kAssistiveSnapMargin,
        );
      }
      _tuckSide = _AssistiveTuckSide.none;
      _dragging = true;
    });
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!_dragging || _menuOpen) return;
    setState(() {
      _ballX = (_ballX + details.delta.dx).clamp(_minBallX(), _maxBallX(_viewport.width));
      _ballY = (_ballY + details.delta.dy).clamp(
        _minBallY(_safePadding),
        _maxBallY(_viewport.height, _safePadding),
      );
    });
  }

  void _handlePanEnd() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _scheduleAutoTuck();
  }

  void _toggleMenu(bool open) {
    if (_menuOpen == open) return;
    _cancelTuckTimer();

    final origin = _currentVisualCenter();
    const halfPanel = kAssistivePanelSize / 2.0;
    final minCx = math.min(_viewport.width / 2.0, halfPanel + 20.0);
    final maxCx = math.max(_viewport.width / 2.0, _viewport.width - halfPanel - 20.0);
    final targetCx = (_viewport.width / 2.0).clamp(minCx, maxCx);

    final minCy = _safePadding.top + kToolbarHeight + halfPanel + 16.0;
    final maxCy = _viewport.height - _safePadding.bottom - halfPanel - 28.0;
    final targetCy = minCy <= maxCy
        ? origin.dy.clamp(minCy, maxCy)
        : (_viewport.height / 2.0);

    final targetCenter = Offset(targetCx, targetCy);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    setState(() {
      _menuOpen = open;
      _panelTargetCenter = targetCenter;
      _panelFromDelta = origin - targetCenter;
    });

    if (open) {
      HapticTap.tap();
      if (disableAnimations) {
        _menuController.value = 1.0;
      } else {
        _menuController.forward();
      }
    } else {
      if (disableAnimations) {
        _menuController.value = 0.0;
      } else {
        _menuController.reverse();
      }
      _scheduleAutoTuck();
    }
  }

  void _selectRadialTab(int index) {
    HapticTap.tap();
    widget.onSelect(index);
    _toggleMenu(false);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFlat = widget.flatOverride ?? context.cardTokens.flat;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeIndex = widget.selectedIndex.clamp(0, widget.items.length - 1);
    final activeItem = widget.items[safeIndex];

    final orbBase = Color.lerp(
      t.surface,
      t.accent,
      isDark ? 0.18 : 0.09,
    )!
        .withValues(alpha: isDark ? 0.94 : 0.96);
    final orbPeak = Color.lerp(
      orbBase,
      Color.lerp(t.accent, Colors.white, isDark ? 0.34 : 0.42)!,
      isDark ? 0.34 : 0.24,
    )!
        .withValues(alpha: isDark ? 0.96 : 0.98);
    final orbBorder = isFlat
        ? t.accent
        : Color.lerp(
            t.accent,
            isDark ? Colors.white : t.surface,
            isDark ? 0.24 : 0.10,
          )!
            .withValues(alpha: isDark ? 0.65 : 0.50);

    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.08,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          _syncViewport(size, safePadding);

          final isTucked = _tuckSide != _AssistiveTuckSide.none;
          final visualW = isTucked ? kAssistivePillWidth : kAssistiveBallSize;
          final visualH = isTucked ? kAssistivePillHeight : kAssistiveBallSize;
          final visualCenter = _currentVisualCenter();
          final morphDuration = (_dragging || disableAnimations)
              ? Duration.zero
              : const Duration(milliseconds: 480);

          final shellFill = isFlat
              ? t.surface
              : t.glass.withValues(alpha: isTucked ? (isDark ? 0.86 : 0.92) : (isDark ? 0.76 : 0.86));

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. 遮罩 + 同源滑飞绽放圆形五宫菜单（仅在展开/收起动画中渲染，零空转开销）
              AnimatedBuilder(
                animation: _menuController,
                builder: (context, _) {
                  if (_menuController.isDismissed && !_menuOpen) {
                    return const SizedBox.shrink();
                  }
                  final progress = _menuCurve.value.clamp(0.0, 1.0);
                  final panelOpacity = (progress * 1.35).clamp(0.0, 1.0);
                  final panelScale = 0.22 + 0.78 * progress;
                  final offset = Offset(
                    _panelFromDelta.dx * (1.0 - progress),
                    _panelFromDelta.dy * (1.0 - progress),
                  );
                  final blurSigma = isFlat ? 0.0 : 5.0 * progress;

                  return Positioned.fill(
                    child: IgnorePointer(
                      ignoring: !_menuOpen,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // 半透明磨砂遮罩：点击空白收起
                          Positioned.fill(
                            child: GestureDetector(
                              key: const ValueKey<String>('assistive_nav_scrim'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _toggleMenu(false),
                              child: Opacity(
                                opacity: progress,
                                child: isFlat
                                    ? ColoredBox(
                                        color: Colors.black.withValues(alpha: 0.24),
                                      )
                                    : BackdropFilter(
                                        filter: ImageFilter.blur(
                                          sigmaX: blurSigma,
                                          sigmaY: blurSigma,
                                        ),
                                        child: ColoredBox(
                                          color: Colors.black.withValues(
                                            alpha: isDark ? 0.42 : 0.24,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                          ),

                          // 244×244 圆形液态玻璃五宫圆盘
                          Positioned(
                            left: _panelTargetCenter.dx - kAssistivePanelSize / 2.0,
                            top: _panelTargetCenter.dy - kAssistivePanelSize / 2.0,
                            width: kAssistivePanelSize,
                            height: kAssistivePanelSize,
                            child: Transform.translate(
                              offset: offset,
                              child: Transform.scale(
                                scale: panelScale,
                                child: Opacity(
                                  opacity: panelOpacity,
                                  child: _AssistiveRadialMenuPanel(
                                    key: const ValueKey<String>('assistive_radial_panel'),
                                    items: widget.items,
                                    selectedIndex: safeIndex,
                                    controllerValue: _menuController.value,
                                    disableAnimations: disableAnimations,
                                    isDark: isDark,
                                    isFlat: isFlat,
                                    orbPeak: orbPeak,
                                    orbBase: orbBase,
                                    orbBorder: orbBorder,
                                    closeTooltip: widget.closeTooltip,
                                    onSelect: _selectRadialTab,
                                    onClose: () => _toggleMenu(false),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

              // 2. 悬浮小白点 / 贴边竖向圆柱（带加宽透明点击热区 + 丝滑形变）
              AnimatedPositioned(
                key: const ValueKey<String>('assistive_ball_positioned'),
                left: visualCenter.dx - kAssistiveHitWidth / 2.0,
                top: visualCenter.dy - kAssistiveHitHeight / 2.0,
                width: kAssistiveHitWidth,
                height: kAssistiveHitHeight,
                duration: morphDuration,
                curve: Curves.easeOutExpo,
                child: IgnorePointer(
                  ignoring: _menuOpen,
                  child: AnimatedOpacity(
                    opacity: _menuOpen ? 0.0 : (isTucked ? 0.84 : 1.0),
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: Semantics(
                      button: true,
                      label: activeItem.label,
                      child: GestureDetector(
                        key: const ValueKey<String>('assistive_ball_hit_target'),
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _toggleMenu(!_menuOpen),
                        onPanStart: _handlePanStart,
                        onPanUpdate: _handlePanUpdate,
                        onPanEnd: (_) => _handlePanEnd(),
                        onPanCancel: _handlePanEnd,
                        child: Center(
                          child: AnimatedScale(
                            scale: _dragging ? 1.07 : 1.0,
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: AnimatedContainer(
                              key: const ValueKey<String>('assistive_ball_body'),
                              width: visualW,
                              height: visualH,
                              duration: morphDuration,
                              curve: Curves.easeOutExpo,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                color: shellFill,
                                border: Border.all(
                                  color: isTucked
                                      ? t.accent.withValues(alpha: isFlat ? 0.9 : 0.56)
                                      : orbBorder,
                                  width: isFlat ? 1.35 : 1.4,
                                ),
                                boxShadow: isFlat
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: _dragging
                                                ? (isDark ? 0.44 : 0.18)
                                                : (isTucked
                                                    ? (isDark ? 0.28 : 0.10)
                                                    : (isDark ? 0.36 : 0.14)),
                                          ),
                                          blurRadius: _dragging ? 26 : (isTucked ? 12 : 20),
                                          offset: Offset(0, isTucked ? 4 : 8),
                                        ),
                                        BoxShadow(
                                          color: t.accent.withValues(
                                            alpha: _dragging
                                                ? (isDark ? 0.40 : 0.24)
                                                : (isDark ? 0.28 : 0.18),
                                          ),
                                          blurRadius: _dragging ? 20 : 14,
                                        ),
                                      ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: isFlat
                                    ? _AssistiveBallInner(
                                        isTucked: isTucked,
                                        disableAnimations: disableAnimations,
                                        isFlat: true,
                                        icon: activeItem.icon,
                                        accent: t.accent,
                                        surface: t.surface,
                                        orbPeak: orbPeak,
                                        orbBase: orbBase,
                                      )
                                    : BackdropFilter(
                                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                                        child: _AssistiveBallInner(
                                          isTucked: isTucked,
                                          disableAnimations: disableAnimations,
                                          isFlat: false,
                                          icon: activeItem.icon,
                                          accent: t.accent,
                                          surface: t.surface,
                                          orbPeak: orbPeak,
                                          orbBase: orbBase,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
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

class _AssistiveBallInner extends StatelessWidget {
  const _AssistiveBallInner({
    required this.isTucked,
    required this.disableAnimations,
    required this.isFlat,
    required this.icon,
    required this.accent,
    required this.surface,
    required this.orbPeak,
    required this.orbBase,
  });

  final bool isTucked;
  final bool disableAnimations;
  final bool isFlat;
  final IconData icon;
  final Color accent;
  final Color surface;
  final Color orbPeak;
  final Color orbBase;

  @override
  Widget build(BuildContext context) {
    final ringDur = disableAnimations
        ? Duration.zero
        : Duration(milliseconds: isTucked ? 240 : 400);
    final barDur = disableAnimations
        ? Duration.zero
        : Duration(milliseconds: isTucked ? 380 : 220);

    return Stack(
      alignment: Alignment.center,
      children: [
        // 36×36 强调色内环 + 当前 Tab 图标（贴边时收缩淡出）
        AnimatedOpacity(
          opacity: isTucked ? 0.0 : 1.0,
          duration: ringDur,
          curve: Curves.easeOutExpo,
          child: AnimatedScale(
            scale: isTucked ? 0.28 : 1.0,
            duration: ringDur,
            curve: Curves.easeOutExpo,
            child: OverflowBox(
              maxWidth: kAssistiveInnerRingSize,
              maxHeight: kAssistiveInnerRingSize,
              child: Container(
                width: kAssistiveInnerRingSize,
                height: kAssistiveInnerRingSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isFlat ? surface : null,
                  gradient: isFlat
                      ? null
                      : RadialGradient(
                          center: const Alignment(-0.3, -0.4),
                          radius: 1.05,
                          colors: [orbPeak, orbBase],
                        ),
                  border: Border.all(
                    color: accent.withValues(alpha: isFlat ? 0.85 : 0.45),
                    width: 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: accent),
              ),
            ),
          ),
        ),

        // 3.5×26 强调色柔光竖线（贴边圆柱态舒展亮起）
        AnimatedOpacity(
          opacity: isTucked ? 0.94 : 0.0,
          duration: barDur,
          curve: Curves.easeOutExpo,
          child: AnimatedScale(
            scale: isTucked ? 1.0 : 0.22,
            duration: barDur,
            curve: Curves.easeOutExpo,
            child: Container(
              key: const ValueKey<String>('assistive_pill_bar'),
              width: kAssistivePillBarWidth,
              height: kAssistivePillBarHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: accent,
                boxShadow: isFlat
                    ? null
                    : [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.70),
                          blurRadius: 8,
                        ),
                      ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AssistiveRadialMenuPanel extends StatelessWidget {
  const _AssistiveRadialMenuPanel({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.controllerValue,
    required this.disableAnimations,
    required this.isDark,
    required this.isFlat,
    required this.orbPeak,
    required this.orbBase,
    required this.orbBorder,
    required this.closeTooltip,
    required this.onSelect,
    required this.onClose,
  });

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final double controllerValue;
  final bool disableAnimations;
  final bool isDark;
  final bool isFlat;
  final Color orbPeak;
  final Color orbBase;
  final Color orbBorder;
  final String closeTooltip;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    const center = kAssistivePanelSize / 2.0;

    final panelFill = isFlat
        ? t.surface
        : t.glass.withValues(alpha: isDark ? 0.86 : 0.92);

    final innerStack = Stack(
      clipBehavior: Clip.none,
      children: [
        // 5 个五边形辐射 Tab 项（半径 80dp，-90° 起，带错峰 Interval 径向舒展）
        for (var i = 0; i < items.length; i++)
          _buildRadialItem(
            context: context,
            index: i,
            total: items.length,
            center: center,
            item: items[i],
            selected: i == selectedIndex,
          ),

        // 中心 52×52 关闭按钮
        Positioned(
          left: center - kAssistiveCenterCloseSize / 2.0,
          top: center - kAssistiveCenterCloseSize / 2.0,
          width: kAssistiveCenterCloseSize,
          height: kAssistiveCenterCloseSize,
          child: Tooltip(
            message: closeTooltip,
            child: Semantics(
              button: true,
              label: closeTooltip,
              child: PressableScale(
                pressedScale: 0.90,
                onTap: onClose,
                child: Container(
                  key: const ValueKey<String>('assistive_radial_close'),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.surface.withValues(alpha: isFlat ? 1.0 : 0.90),
                    border: Border.all(color: t.hairline, width: 1.0),
                  ),
                  alignment: Alignment.center,
                  child: Icon(LucideIcons.x, size: 19, color: t.text2),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final decoratedCircle = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: panelFill,
        border: Border.all(
          color: isFlat ? t.hairline : orbBorder,
          width: isFlat ? 1.25 : 1.4,
        ),
      ),
      child: innerStack,
    );

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: isFlat
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.18),
                  blurRadius: isDark ? 48 : 36,
                  offset: const Offset(0, 18),
                ),
                BoxShadow(
                  color: t.accent.withValues(alpha: isDark ? 0.22 : 0.14),
                  blurRadius: 26,
                ),
              ],
      ),
      child: ClipOval(
        child: isFlat
            ? decoratedCircle
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: decoratedCircle,
              ),
      ),
    );
  }

  Widget _buildRadialItem({
    required BuildContext context,
    required int index,
    required int total,
    required double center,
    required WaterRippleNavItem item,
    required bool selected,
  }) {
    final t = context.tokens;
    final angleDeg = -90.0 + index * (360.0 / total);
    final angle = angleDeg * math.pi / 180.0;
    final ix = center + kAssistiveRadialRadius * math.cos(angle);
    final iy = center + kAssistiveRadialRadius * math.sin(angle);

    // 错峰 Interval 径向舒展
    final start = (0.08 + index * 0.06).clamp(0.0, 0.5);
    final end = (0.64 + index * 0.08).clamp(start + 0.2, 1.0);
    final itemT = disableAnimations
        ? controllerValue
        : Interval(start, end, curve: Curves.easeOutExpo).transform(controllerValue);

    final radialInOffset = Offset(
      -20.0 * math.cos(angle) * (1.0 - itemT),
      -20.0 * math.sin(angle) * (1.0 - itemT),
    );
    final itemScale = 0.68 + 0.32 * itemT;
    final fg = selected ? t.accent : t.text2;

    return Positioned(
      left: ix - kAssistiveRadialItemSize / 2.0,
      top: iy - kAssistiveRadialItemSize / 2.0,
      width: kAssistiveRadialItemSize,
      height: kAssistiveRadialItemSize,
      child: Transform.translate(
        offset: radialInOffset,
        child: Transform.scale(
          scale: itemScale,
          child: Opacity(
            opacity: itemT.clamp(0.0, 1.0),
            child: Semantics(
              button: true,
              selected: selected,
              label: item.label,
              child: PressableScale(
                pressedScale: 0.90,
                onTap: () => onSelect(index),
                child: Container(
                  key: ValueKey<String>('assistive_radial_item_$index'),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? (isFlat ? t.accentSoft : null)
                        : Colors.transparent,
                    gradient: selected && !isFlat
                        ? RadialGradient(
                            center: const Alignment(-0.3, -0.4),
                            radius: 1.05,
                            colors: [orbPeak, orbBase],
                          )
                        : null,
                    border: Border.all(
                      color: selected ? orbBorder : Colors.transparent,
                      width: 1.0,
                    ),
                    boxShadow: selected && !isFlat
                        ? [
                            BoxShadow(
                              color: t.accent.withValues(alpha: isDark ? 0.24 : 0.16),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.icon, size: 19, color: fg),
                      const SizedBox(height: 2),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontSize: 10.0,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                          height: 1.05,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
