import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 模式 3 (`assistive`) 悬浮小白点 + 贴边圆柱 + 双环星轨五宫菜单尺寸与交互常量。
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
const double kAssistiveStageSize = 256.0;
const double kAssistivePanelSize = 244.0;
const double kAssistiveOuterRingRadius = 122.0;
const double kAssistiveInnerRingRadius = 40.0;
const double kAssistiveRadialRadius = 82.0;
const double kAssistiveRadialItemSize = 60.0;
const double kAssistiveCenterCloseSize = 52.0;
const Duration kAssistiveAutoTuckDelay = Duration(milliseconds: 1100);

enum _AssistiveTuckSide { none, left, right }

/// 模式 3 (`assistive`)：悬浮小白点 + 贴边竖向圆柱变形 + 「双环反向光弧 + 星轨螺旋旋出」圆形五宫菜单。
///
/// 交互与特效要点：
/// - 挂载在页面 `Stack` 顶层（`Positioned.fill`），空白区域完全穿透不拦截页面滚动/点击；
/// - 54×54 液态玻璃圆球可自由拖拽至安全区任意位置；松手距左右边 <=48dp 时吸附至 8dp，
///   静止 1.1s 后以 480ms `easeOutExpo` 丝滑形变为 11×58dp 贴边竖向圆柱（外层保留加宽透明热区）；
/// - 点击圆点或圆柱触发 560ms「双环反向光弧 + 星轨螺旋旋出」展开特效（零父级重建）：
///   外环（r=122）顺时针 +42° 双弧汇合，内环（r=40）逆时针 -78° 双弧呼应；
///   毛玻璃圆盘柔和浮现（scale 0.86->1.0）；5 个图标沿星轨带着 -54°->0° 旋角螺旋旋出至 82dp 五宫；
///   中央关闭键同步 scale(0.35->1.0) + -135°->0° 逆向旋出；收起 240ms 利落缩回。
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

  Timer? _tuckTimer;
  bool _positionInitialized = false;
  double _ballX = 0.0;
  double _ballY = 0.0;
  bool _dragging = false;
  _AssistiveTuckSide _tuckSide = _AssistiveTuckSide.none;
  bool _menuOpen = false;

  Size _viewport = Size.zero;
  EdgeInsets _safePadding = EdgeInsets.zero;

  Offset _panelTargetCenter = Offset.zero;
  Offset _panelFromDelta = Offset.zero;

  @override
  void initState() {
    super.initState();
    _menuController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
      reverseDuration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _tuckTimer?.cancel();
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
    const halfStage = kAssistiveStageSize / 2.0;
    final minCx = math.min(_viewport.width / 2.0, halfStage + 14.0);
    final maxCx = math.max(_viewport.width / 2.0, _viewport.width - halfStage - 14.0);
    final targetCx = (_viewport.width / 2.0).clamp(minCx, maxCx);

    final minCy = _safePadding.top + kToolbarHeight + halfStage + 12.0;
    final maxCy = _viewport.height - _safePadding.bottom - halfStage - 24.0;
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
        _menuController.forward(from: 0.0);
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
              // 1. 遮罩 + 双环反向光弧 + 星轨螺旋旋出圆形五宫菜单（零父级重建）
              AnimatedBuilder(
                animation: _menuController,
                builder: (context, _) {
                  if (_menuController.isDismissed && !_menuOpen) {
                    return const SizedBox.shrink();
                  }
                  final rawT = _menuController.value.clamp(0.0, 1.0);
                  final isClosing = !_menuOpen &&
                      _menuController.status == AnimationStatus.reverse;
                  final scrimAlpha = isClosing
                      ? Curves.easeInCubic.transform(rawT)
                      : Curves.easeOutCubic.transform(math.min(1.0, rawT * 1.8));
                  final blurSigma = isFlat ? 0.0 : 5.0 * scrimAlpha;

                  // 收起阶段：240ms 利落缩放淡出回悬浮球
                  final closeEase = Curves.easeInCubic.transform(rawT);
                  final stageOffset = isClosing
                      ? Offset(
                          _panelFromDelta.dx * (1.0 - closeEase),
                          _panelFromDelta.dy * (1.0 - closeEase),
                        )
                      : Offset.zero;
                  final stageScale = isClosing ? (0.45 + 0.55 * closeEase) : 1.0;
                  final stageOpacity = isClosing ? closeEase : 1.0;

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
                                opacity: scrimAlpha.clamp(0.0, 1.0),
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
                                            alpha: isDark ? 0.44 : 0.24,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                          ),

                          // 256×256 双环反向光弧 + 244×244 毛玻璃圆盘 + 5 项星轨螺旋旋出舞台
                          Positioned(
                            left: _panelTargetCenter.dx - kAssistiveStageSize / 2.0,
                            top: _panelTargetCenter.dy - kAssistiveStageSize / 2.0,
                            width: kAssistiveStageSize,
                            height: kAssistiveStageSize,
                            child: Transform.translate(
                              offset: stageOffset,
                              child: Transform.scale(
                                scale: stageScale,
                                child: Opacity(
                                  opacity: stageOpacity.clamp(0.0, 1.0),
                                  child: _AssistiveDualRingOrbitalStage(
                                    key: const ValueKey<String>('assistive_radial_panel'),
                                    items: widget.items,
                                    selectedIndex: safeIndex,
                                    progress: isClosing ? 1.0 : rawT,
                                    isClosing: isClosing,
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
                        : const Duration(milliseconds: 240),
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

/// 融合版舞台：外环顺转 + 内环逆转双光弧 + 毛玻璃圆盘浮现 + 5 项星轨螺旋旋出 + 中心键逆向旋出。
class _AssistiveDualRingOrbitalStage extends StatelessWidget {
  const _AssistiveDualRingOrbitalStage({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.progress,
    required this.isClosing,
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
  final double progress;
  final bool isClosing;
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
    const center = kAssistiveStageSize / 2.0; // 128.0
    const discInset = (kAssistiveStageSize - kAssistivePanelSize) / 2.0; // 6.0

    final animT = disableAnimations ? 1.0 : progress.clamp(0.0, 1.0);

    // 1. 毛玻璃圆盘在双环汇合中柔和浮现：scale(0.86 -> 1.0) + opacity
    final discRaw = ((animT - 0.10) / 0.72).clamp(0.0, 1.0);
    final discP = disableAnimations ? 1.0 : Curves.easeOutCubic.transform(discRaw);
    final discScale = 0.86 + 0.14 * discP;

    final panelFill = isFlat
        ? t.surface
        : t.glass.withValues(alpha: isDark ? 0.88 : 0.93);

    final discBody = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: panelFill,
        border: Border.all(
          color: isFlat ? t.hairline : orbBorder,
          width: isFlat ? 1.25 : 1.4,
        ),
      ),
    );

    // 2. 中央关闭键 (×)：scale(0.35 -> 1.0) + -135° -> 0° 逆向旋出（呼应内环逆转）
    final closeRaw = ((animT - 0.12) / 0.68).clamp(0.0, 1.0);
    final closeP = disableAnimations ? 1.0 : Curves.easeOutExpo.transform(closeRaw);
    final closeScale = 0.35 + 0.65 * closeP;
    final closeRotateRad = (-135.0 * (1.0 - closeP)) * math.pi / 180.0;
    final closeOpacity = (closeP * 1.4).clamp(0.0, 1.0);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Layer 0a：方案 C 柔和氛围外晕（低饱和径向背光，不抢内部图标焦点）
        if (!isFlat)
          Positioned(
            left: discInset - 32,
            top: discInset - 32,
            width: kAssistivePanelSize + 64,
            height: kAssistivePanelSize + 64,
            child: IgnorePointer(
              child: Transform.scale(
                scale: 0.90 + 0.10 * discP,
                child: Opacity(
                  opacity: discP.clamp(0.0, 1.0),
                  child: DecoratedBox(
                    key: const ValueKey<String>('assistive_disc_aura'),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        stops: const [0.48, 0.66, 0.86],
                        colors: [
                          t.accent.withValues(alpha: isDark ? 0.12 : 0.08),
                          t.accent.withValues(alpha: isDark ? 0.045 : 0.03),
                          t.accent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        // Layer 0b：方案 C 外圈逆转星轨虚线环 + 微光行星点（独立 RepaintBoundary + GPU RotationTransition）
        if (!isFlat)
          Positioned(
            left: -6,
            top: -6,
            width: kAssistiveStageSize + 12,
            height: kAssistiveStageSize + 12,
            child: IgnorePointer(
              child: Opacity(
                opacity: discP.clamp(0.0, 1.0),
                child: _SpinningOrbitRing(
                  key: const ValueKey<String>('assistive_orbit_ring'),
                  accent: t.accent,
                  clockwise: false,
                  period: const Duration(seconds: 24),
                  dashCount: 44,
                  dotRadius: 2.75,
                  ringAlpha: 0.25,
                  disableAnimations: disableAnimations,
                ),
              ),
            ),
          ),

        // Layer 1：244×244 毛玻璃圆盘（scale 0.86 -> 1.0）
        Positioned(
          left: discInset,
          top: discInset,
          width: kAssistivePanelSize,
          height: kAssistivePanelSize,
          child: Transform.scale(
            scale: discScale,
            child: Opacity(
              opacity: discP.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: isFlat
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.46 : 0.18),
                            blurRadius: isDark ? 48 : 36,
                            offset: const Offset(0, 18),
                          ),
                          BoxShadow(
                            color: t.accent.withValues(alpha: isDark ? 0.13 : 0.09),
                            blurRadius: 20,
                          ),
                        ],
                ),
                child: ClipOval(
                  child: isFlat
                      ? discBody
                      : BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: discBody,
                        ),
                ),
              ),
            ),
          ),
        ),

        // Layer 1b：内圈顺转星轨虚线环（直径 80dp，贴合 r=40 内环，与外圈反方向慢转）
        if (!isFlat)
          Positioned(
            left: center - 40,
            top: center - 40,
            width: 80,
            height: 80,
            child: IgnorePointer(
              child: Opacity(
                opacity: discP.clamp(0.0, 1.0),
                child: _SpinningOrbitRing(
                  key: const ValueKey<String>('assistive_orbit_ring_inner'),
                  accent: t.accent,
                  clockwise: true,
                  period: const Duration(seconds: 16),
                  dashCount: 24,
                  dotRadius: 2.25,
                  ringAlpha: 0.22,
                  disableAnimations: disableAnimations,
                ),
              ),
            ),
          ),

        // Layer 2：双环反向发光弧线 CustomPainter（外环 r=122 顺转 +42°，内环 r=40 逆转 -78°）
        if (!isClosing)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey<String>('assistive_dual_arcs'),
                  painter: _DualCounterArcsPainter(
                    progress: animT,
                    accent: t.accent,
                    flat: isFlat,
                    disableAnimations: disableAnimations,
                  ),
                ),
              ),
            ),
          ),

        // Layer 3：5 个菜单图标沿星轨带着 -54° -> 0° 旋角螺旋旋出到 82dp 五宫落位
        for (var i = 0; i < items.length; i++)
          _buildOrbitalItem(
            context: context,
            index: i,
            total: items.length,
            center: center,
            item: items[i],
            selected: i == selectedIndex,
            animT: animT,
          ),

        // Layer 4：中央 52×52 关闭键（scale 0.35->1.0，rotate -135°->0°）
        Positioned(
          left: center - kAssistiveCenterCloseSize / 2.0,
          top: center - kAssistiveCenterCloseSize / 2.0,
          width: kAssistiveCenterCloseSize,
          height: kAssistiveCenterCloseSize,
          child: Opacity(
            opacity: closeOpacity,
            child: Transform.rotate(
              angle: closeRotateRad,
              child: Transform.scale(
                scale: closeScale,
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
                          color: t.surface.withValues(alpha: isFlat ? 1.0 : 0.92),
                          border: Border.all(color: t.hairline, width: 1.0),
                        ),
                        alignment: Alignment.center,
                        child: Icon(LucideIcons.x, size: 19, color: t.text2),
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
  }

  Widget _buildOrbitalItem({
    required BuildContext context,
    required int index,
    required int total,
    required double center,
    required WaterRippleNavItem item,
    required bool selected,
    required double animT,
  }) {
    final t = context.tokens;

    final it = ((animT - 0.10 - index * 0.032) / 0.74).clamp(0.0, 1.0);
    final ip = disableAnimations ? 1.0 : Curves.easeOutExpo.transform(it);
    final targetDeg = -90.0 + index * (360.0 / total);
    final swirlOffsetDeg = -54.0 * (1.0 - ip);
    final ang = (targetDeg + swirlOffsetDeg) * math.pi / 180.0;
    final rad = kAssistiveRadialRadius * ip;

    final ix = center + rad * math.cos(ang);
    final iy = center + rad * math.sin(ang);
    final itemScale = 0.45 + 0.55 * ip;
    final itemOpacity = disableAnimations ? 1.0 : (it * 2.0).clamp(0.0, 1.0);
    final fg = selected ? t.accent : t.text2;

    return Positioned(
      left: ix - kAssistiveRadialItemSize / 2.0,
      top: iy - kAssistiveRadialItemSize / 2.0,
      width: kAssistiveRadialItemSize,
      height: kAssistiveRadialItemSize,
      child: Opacity(
        opacity: itemOpacity,
        child: Transform.scale(
          scale: itemScale,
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
                            color: t.accent.withValues(alpha: isDark ? 0.26 : 0.16),
                            blurRadius: 14,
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
    );
  }
}

/// 双环反向发光弧线绘制器：
/// - 外环（`r = 122`）：两条弧从 `-π/2` 和 `+π/2` 顺时针各绘 `π` 弧度并伴随 `+42°` 顺转汇合；
/// - 内环（`r = 40`）：两条更细腻弧从 `-π/2` 和 `+π/2` 逆时针反方向各绘 `π` 弧度并伴随 `-78°` 逆转呼应。
class _DualCounterArcsPainter extends CustomPainter {
  const _DualCounterArcsPainter({
    required this.progress,
    required this.accent,
    required this.flat,
    required this.disableAnimations,
  });

  final double progress;
  final Color accent;
  final bool flat;
  final bool disableAnimations;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2.0, size.height / 2.0);
    final t = disableAnimations ? 1.0 : progress.clamp(0.0, 1.0);

    // 外环（r=122）：顺时针双弧 +42° 顺转汇合
    final outerP = disableAnimations ? 1.0 : Curves.easeOutCubic.transform(t);
    final outerOpacity = t < 0.84
        ? 0.94
        : 0.94 - ((t - 0.84) / 0.16) * 0.42;
    final outerRotRad = (42.0 * outerP) * math.pi / 180.0;
    final outerSweep = math.pi * outerP;
    final outerRect = Rect.fromCircle(center: center, radius: kAssistiveOuterRingRadius);

    _drawDualArc(
      canvas: canvas,
      rect: outerRect,
      startA: -math.pi / 2.0 + outerRotRad,
      startB: math.pi / 2.0 + outerRotRad,
      sweep: outerSweep,
      strokeWidth: flat ? 1.5 : 2.0,
      opacity: flat ? (outerOpacity * 0.72) : outerOpacity,
      glowSigma: 3.0,
    );

    // 内环（r=40）：逆时针双弧 -78° 逆转呼应汇合
    final innerRaw = ((t - 0.04) / 0.92).clamp(0.0, 1.0);
    final innerP = disableAnimations ? 1.0 : Curves.easeOutCubic.transform(innerRaw);
    if (innerP > 1e-4) {
      final innerOpacity = t < 0.84
          ? 0.82
          : 0.82 - ((t - 0.84) / 0.16) * 0.46;
      final innerRotRad = (-78.0 * innerP) * math.pi / 180.0;
      final innerSweep = -math.pi * innerP; // 逆时针方向
      final innerRect = Rect.fromCircle(center: center, radius: kAssistiveInnerRingRadius);

      _drawDualArc(
        canvas: canvas,
        rect: innerRect,
        startA: -math.pi / 2.0 + innerRotRad,
        startB: math.pi / 2.0 + innerRotRad,
        sweep: innerSweep,
        strokeWidth: flat ? 1.2 : 1.6,
        opacity: flat ? (innerOpacity * 0.65) : innerOpacity,
        glowSigma: 2.4,
      );
    }
  }

  void _drawDualArc({
    required Canvas canvas,
    required Rect rect,
    required double startA,
    required double startB,
    required double sweep,
    required double strokeWidth,
    required double opacity,
    required double glowSigma,
  }) {
    if (sweep.abs() < 1e-4 || opacity <= 1e-4) return;
    final clampedOp = opacity.clamp(0.0, 1.0);

    if (!flat) {
      final glowPaint = Paint()
        ..color = accent.withValues(alpha: clampedOp * 0.44)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 2.4
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, glowSigma)
        ..isAntiAlias = true;
      canvas.drawArc(rect, startA, sweep, false, glowPaint);
      canvas.drawArc(rect, startB, sweep, false, glowPaint);
    }

    final corePaint = Paint()
      ..color = accent.withValues(alpha: clampedOp)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawArc(rect, startA, sweep, false, corePaint);
    canvas.drawArc(rect, startB, sweep, false, corePaint);
  }

  @override
  bool shouldRepaint(covariant _DualCounterArcsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accent != accent ||
      oldDelegate.flat != flat ||
      oldDelegate.disableAnimations != disableAnimations;
}

/// 独立 GPU 旋转星轨环：静态 CustomPaint 缓存进 RepaintBoundary，仅靠 RotationTransition 旋转，零每帧重绘。
class _SpinningOrbitRing extends StatefulWidget {
  const _SpinningOrbitRing({
    super.key,
    required this.accent,
    required this.clockwise,
    required this.period,
    required this.dashCount,
    required this.dotRadius,
    required this.ringAlpha,
    required this.disableAnimations,
  });

  final Color accent;
  final bool clockwise;
  final Duration period;
  final int dashCount;
  final double dotRadius;
  final double ringAlpha;
  final bool disableAnimations;

  @override
  State<_SpinningOrbitRing> createState() => _SpinningOrbitRingState();
}

class _SpinningOrbitRingState extends State<_SpinningOrbitRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _turns;

  bool get _shouldAnimate =>
      !widget.disableAnimations && WidgetsBinding.instance is WidgetsFlutterBinding;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.period);
    _turns = widget.clockwise
        ? _ctrl
        : Tween<double>(begin: 1.0, end: 0.0).animate(_ctrl);
    if (_shouldAnimate) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _SpinningOrbitRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!_shouldAnimate && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: RotationTransition(
        turns: _turns,
        child: CustomPaint(
          painter: _OrbitDashedHaloPainter(
            accent: widget.accent,
            dashCount: widget.dashCount,
            dotRadius: widget.dotRadius,
            ringAlpha: widget.ringAlpha,
          ),
        ),
      ),
    );
  }
}

/// 方案 C：极细星轨虚线环 + 顶部微光行星点（缓存于 RepaintBoundary，只绘制一次）。
class _OrbitDashedHaloPainter extends CustomPainter {
  const _OrbitDashedHaloPainter({
    required this.accent,
    required this.dashCount,
    required this.dotRadius,
    required this.ringAlpha,
  });

  final Color accent;
  final int dashCount;
  final double dotRadius;
  final double ringAlpha;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 1.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final dashPaint = Paint()
      ..color = accent.withValues(alpha: ringAlpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final step = (2 * math.pi) / dashCount;
    final dashSweep = step * 0.45;
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, -math.pi / 2 + i * step, dashSweep, false, dashPaint);
    }

    // 顶部微光行星点
    final dotCenter = Offset(center.dx, center.dy - radius);
    final glowPaint = Paint()
      ..color = accent.withValues(alpha: 0.48)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5)
      ..isAntiAlias = true;
    canvas.drawCircle(dotCenter, dotRadius + 1.25, glowPaint);

    final dotPaint = Paint()
      ..color = accent
      ..isAntiAlias = true;
    canvas.drawCircle(dotCenter, dotRadius, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _OrbitDashedHaloPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.dashCount != dashCount ||
      oldDelegate.dotRadius != dotRadius ||
      oldDelegate.ringAlpha != ringAlpha;
}
