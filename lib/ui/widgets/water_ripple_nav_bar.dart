import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 纯平海平线贴底 · 三圆弧水波凹湾悬浮球导航栏（方案 1）尺寸与物理常量。
const double kWaterRippleNavBarHeight = 62.0;
const double kWaterRippleNavOrbRadius = 26.0;
const double kWaterRippleNavCoveGap = 4.0;
const double kWaterRippleNavCoveRadius = kWaterRippleNavOrbRadius + kWaterRippleNavCoveGap; // 30.0
const double kWaterRippleNavDefaultShoulderRadius = 22.0;
const double kWaterRippleNavOrbCenterY = 15.0;
const double kWaterRippleNavOrbProtrusion = kWaterRippleNavOrbRadius - kWaterRippleNavOrbCenterY; // 11.0
const double kWaterRippleNavSpringOmega = 9.5;

/// 供 5 大页签 FAB 与全局 Toast 统一读取的底部安全留白偏移（需叠加 `MediaQuery.paddingOf(context).bottom`）。
///
/// 贴底栏主体高 62 + 圆球向上探出 11 = 73，留 17px 视觉呼吸间距 → 90；Toast 留 15px → 88。
/// 悬浮球模式（`assistive`）无底栏，仅保留 24dp 舒适底边距。
const double kWaterRippleNavFabBottomOffset = 90.0;
const double kWaterRippleNavToastBottomOffset = 88.0;
const double kAssistiveNavFabBottomOffset = 24.0;
const double kAssistiveNavToastBottomOffset = 24.0;

/// 按当前导航样式计算页签 FAB 距屏幕底部的安全偏移。
double navBarFabBottomOffset(BuildContext context, String navStyle) {
  final safeBottom = MediaQuery.paddingOf(context).bottom;
  return safeBottom +
      (navStyle == UiPrefs.navStyleAssistive
          ? kAssistiveNavFabBottomOffset
          : kWaterRippleNavFabBottomOffset);
}

/// 按当前导航样式计算全局 Toast 距屏幕底部的安全偏移。
double navBarToastBottomOffset(BuildContext context, String navStyle) {
  final safeBottom = MediaQuery.paddingOf(context).bottom;
  return safeBottom +
      (navStyle == UiPrefs.navStyleAssistive
          ? kAssistiveNavToastBottomOffset
          : kWaterRippleNavToastBottomOffset);
}

/// 计算水波底栏非激活页签的横向连续排斥偏移量（C1 连续曲线 + 边缘限幅）。
///
/// - 紧邻悬浮球的项（`d = 1`）达到峰值 `maxPush`（默认 `9.0px`）；
/// - 更远邻项按高斯衰减 `exp(-0.72 * (d - 1)^2)` 柔和波及；
/// - 最左（`index == 0`）与最右（`index == count - 1`）页签按 `edgeClamp = min(12, maxPush * 0.8)`
///   做柔和边缘限幅，防止被推挤贴出屏幕边框。
double computeTabRepulsionOffsetX({
  required double tabCenterX,
  required double orbX,
  required double tabStep,
  required int index,
  required int count,
  double maxPush = 9.0,
}) {
  if (tabStep <= 0 || maxPush <= 0 || count <= 0) return 0.0;
  final dist = tabCenterX - orbX;
  final d = dist.abs() / tabStep;
  final weight = d < 1.0
      ? math.sin(d * math.pi / 2.0)
      : math.exp(-0.72 * (d - 1.0) * (d - 1.0));
  var shiftX = (dist >= 0 ? 1.0 : -1.0) * maxPush * weight;
  final edgeClamp = math.min(12.0, maxPush * 0.8);
  if (index == 0 && shiftX < -edgeClamp) shiftX = -edgeClamp;
  if (index == count - 1 && shiftX > edgeClamp) shiftX = edgeClamp;
  return shiftX;
}

/// 导航项定义。
@immutable
class WaterRippleNavItem {
  const WaterRippleNavItem({
    required this.label,
    required this.icon,
  });

  final String label;
  final IconData icon;
}

/// 三圆弧 G1 相切水波凹湾的完整几何描述（坐标系原点在底栏海平线左上角，y 向下为正）。
@immutable
class BottomWaveGeometry {
  const BottomWaveGeometry({
    required this.width,
    required this.curX,
    required this.tab0X,
    required this.orbRadius,
    required this.coveGap,
    required this.r1,
    required this.r2,
    required this.orbCy,
    required this.dx,
    required this.leftShoulderStart,
    required this.leftShoulderCenter,
    required this.leftTangent,
    required this.coveCenter,
    required this.rightTangent,
    required this.rightShoulderCenter,
    required this.rightShoulderEnd,
    required this.leftShoulderStartAngle,
    required this.leftShoulderSweep,
    required this.coveStartAngle,
    required this.coveSweep,
    required this.rightShoulderStartAngle,
    required this.rightShoulderSweep,
  });

  final double width;
  final double curX;
  final double tab0X;
  final double orbRadius;
  final double coveGap;

  /// 中心抱岛圆弧半径（与悬浮球同心，`orbRadius + coveGap = 30.0`）。
  final double r1;

  /// 肩部倒角圆弧半径（默认 `22.0`，极窄屏下自动动态收窄以保证 5 页签零撞边）。
  final double r2;

  /// 悬浮球与中心弧共同圆心的 y 坐标（海平线下方 `15.0`）。
  final double orbCy;

  /// 凹湾中心到左右肩海平线切点的水平跨度。
  final double dx;

  final Offset leftShoulderStart;
  final Offset leftShoulderCenter;
  final Offset leftTangent;
  final Offset coveCenter;
  final Offset rightTangent;
  final Offset rightShoulderCenter;
  final Offset rightShoulderEnd;

  final double leftShoulderStartAngle;
  final double leftShoulderSweep;
  final double coveStartAngle;
  final double coveSweep;
  final double rightShoulderStartAngle;
  final double rightShoulderSweep;

  /// 仅包含顶部纯平海平线 + 三圆弧水波凹湾的开放路径（供顶部 1.25px 弧光描边绘制）。
  Path buildTopWavePath() {
    final path = Path()..moveTo(0, 0);
    if (width <= 0) return path;

    final leftStartX = leftShoulderStart.dx.clamp(0.0, width);
    final rightEndX = rightShoulderEnd.dx.clamp(0.0, width);
    path.lineTo(leftStartX, 0);

    if (r2 > 1e-4) {
      path.arcTo(
        Rect.fromCircle(center: leftShoulderCenter, radius: r2),
        leftShoulderStartAngle,
        leftShoulderSweep,
        false,
      );
    }

    path.arcTo(
      Rect.fromCircle(center: coveCenter, radius: r1),
      coveStartAngle,
      coveSweep,
      false,
    );

    if (r2 > 1e-4) {
      path.arcTo(
        Rect.fromCircle(center: rightShoulderCenter, radius: r2),
        rightShoulderStartAngle,
        rightShoulderSweep,
        false,
      );
    }

    path.lineTo(rightEndX, 0);
    path.lineTo(width, 0);
    return path;
  }

  /// 闭合底栏区域路径（顶部海平线水波凹湾 + 右/底/左贴边，供 `ClipPath` 毛玻璃裁剪）。
  Path buildFillPath(double height) {
    final path = buildTopWavePath();
    path
      ..lineTo(width, height)
      ..lineTo(0, height)
      ..close();
    return path;
  }
}

/// 纯 Dart 数学工具：计算底栏纯平海平线 + 三圆弧 G1 相切水波凹湾几何。
///
/// 几何不变量：
/// 1. 中心凹弧圆心与悬浮球圆心严格重合：`C1 = (curX, orbCy)`，半径 `r1 = orbRadius + coveGap`，
///    因此中心弧上任意一点到球缘的法向距离恒等于 `coveGap`（4.0px）。
/// 2. 左右肩部倒角弧圆心位于海平线下方 `r2` 处：`C2 = (curX ± dx, r2)`，与海平线 `y = 0` 相切，
///    且与中心弧外切，满足 `dx^2 + (r2 - orbCy)^2 = (r1 + r2)^2`（G1 切线完全连续）。
/// 3. 若在给定总宽下标准肩部半径导致 `dx >= tab0X - 1`，按闭式解自动收窄 `r2`，
///    确保 5 个页签（含最左与最右页签）水波零撞边且滑行中凹湾刚性一致。
BottomWaveGeometry computeBottomWaveGeometry({
  required double width,
  required double curX,
  int tabCount = 5,
  double orbRadius = kWaterRippleNavOrbRadius,
  double coveGap = kWaterRippleNavCoveGap,
  double preferredShoulderRadius = kWaterRippleNavDefaultShoulderRadius,
  double orbCy = kWaterRippleNavOrbCenterY,
}) {
  assert(tabCount > 0);
  final safeWidth = math.max(0.0, width);
  final r1 = orbRadius + coveGap;
  final tab0X = safeWidth / (tabCount * 2);

  double dxForShoulder(double shoulderR) {
    final sum = r1 + shoulderR;
    final diff = shoulderR - orbCy;
    return math.sqrt(math.max(0.0, sum * sum - diff * diff));
  }

  var r2 = math.max(0.0, preferredShoulderRadius);
  var dx = dxForShoulder(r2);

  // 窄屏零撞边保护：若 dx >= tab0X - 1，利用闭式解精确收窄 r2。
  // 由 (r1 + r2)^2 - (r2 - orbCy)^2 = dx^2 展开得：
  // r2 = (dx^2 - (r1^2 - orbCy^2)) / (2 * (r1 + orbCy))
  final maxAllowedDx = tab0X - 1.0;
  if (safeWidth > 0 && dx >= maxAllowedDx) {
    final minDxSq = math.max(0.0, r1 * r1 - orbCy * orbCy);
    final targetDx = math.max(0.0, maxAllowedDx);
    if (targetDx * targetDx <= minDxSq) {
      r2 = 0.0;
      dx = math.sqrt(minDxSq);
    } else {
      final denom = 2.0 * (r1 + orbCy);
      r2 = denom > 0
          ? ((targetDx * targetDx - minDxSq) / denom).clamp(0.0, preferredShoulderRadius)
          : 0.0;
      dx = dxForShoulder(r2);
    }
  }

  final clampedCurX = safeWidth > 0 ? curX.clamp(0.0, safeWidth) : 0.0;
  final coveCenter = Offset(clampedCurX, orbCy);
  final leftShoulderCenter = Offset(clampedCurX - dx, r2);
  final rightShoulderCenter = Offset(clampedCurX + dx, r2);
  final leftShoulderStart = Offset(clampedCurX - dx, 0.0);
  final rightShoulderEnd = Offset(clampedCurX + dx, 0.0);

  // 切点公式：位于 C1 与 C2 连线上，距 C1 为 r1、距 C2 为 r2
  final ratio = (r1 + r2) > 0 ? r1 / (r1 + r2) : 1.0;
  final tangentDx = ratio * dx;
  final tangentY = (r1 + r2) > 0 ? (r2 * (r1 + orbCy)) / (r1 + r2) : 0.0;
  final leftTangent = Offset(clampedCurX - tangentDx, tangentY);
  final rightTangent = Offset(clampedCurX + tangentDx, tangentY);

  // 角度定义（Canvas 坐标系 y 向下，0 朝右，+pi/2 朝下，-pi/2 朝上）
  // phi = atan2(r2 - orbCy, dx) ∈ (-pi/2, +pi/2)
  final phi = math.atan2(r2 - orbCy, dx);

  // 左肩弧：从正上方 (-pi/2) 顺时针扫到左切点 (-phi)
  const leftShoulderStartAngle = -math.pi / 2;
  final leftShoulderSweep = (math.pi / 2) - phi;

  // 中心凹弧：从左切点 (pi - phi) 逆时针经底部 (+pi/2) 扫到右切点 (phi)
  final coveStartAngle = math.pi - phi;
  final coveSweep = (2.0 * phi) - math.pi;

  // 右肩弧：从右切点 (pi + phi) 顺时针扫到正上方 (3*pi/2)
  final rightShoulderStartAngle = math.pi + phi;
  final rightShoulderSweep = (math.pi / 2) - phi;

  return BottomWaveGeometry(
    width: safeWidth,
    curX: clampedCurX,
    tab0X: tab0X,
    orbRadius: orbRadius,
    coveGap: coveGap,
    r1: r1,
    r2: r2,
    orbCy: orbCy,
    dx: dx,
    leftShoulderStart: leftShoulderStart,
    leftShoulderCenter: leftShoulderCenter,
    leftTangent: leftTangent,
    coveCenter: coveCenter,
    rightTangent: rightTangent,
    rightShoulderCenter: rightShoulderCenter,
    rightShoulderEnd: rightShoulderEnd,
    leftShoulderStartAngle: leftShoulderStartAngle,
    leftShoulderSweep: leftShoulderSweep,
    coveStartAngle: coveStartAngle,
    coveSweep: coveSweep,
    rightShoulderStartAngle: rightShoulderStartAngle,
    rightShoulderSweep: rightShoulderSweep,
  );
}

/// 解析式临界阻尼弹簧模型（严格零超调、单调丝滑收敛）。
///
/// 微分方程：`d'' + 2*w*d' + w^2*d = 0`，解析解：
/// `d(t) = (d0 + (v0 + w*d0) * t) * exp(-w * t)`
/// `v(t) = (v0 - w * (v0 + w*d0) * t) * exp(-w * t)`
@immutable
class CriticallyDampedSpring {
  CriticallyDampedSpring({
    required double start,
    required this.target,
    double initialVelocity = 0.0,
    this.omega = kWaterRippleNavSpringOmega,
  })  : d0 = start - target,
        v0 = clampVelocityNoOvershoot(start - target, initialVelocity, omega);

  final double target;
  final double d0;
  final double v0;
  final double omega;

  /// 将初速度钳位到无过零点区间，确保即便连续快速打断切页签也保持零超调。
  ///
  /// 数学条件：`d(t) = 0` 的根 `t* = -d0 / (v0 + w*d0)` 不落在 `(0, +∞)`，
  /// 等价于 `v0 + w*d0` 与 `d0` 同号（或为 0），且反向拖尾速度归零。
  static double clampVelocityNoOvershoot(
    double displacement,
    double velocity,
    double omega,
  ) {
    if (displacement == 0.0) return 0.0;
    // 若当前速度与朝向目标的方向相反（即 velocity * displacement > 0），立即归零避免先反冲
    if (velocity * displacement > 0) return 0.0;
    // 限制同向最大速度不超过 w * |d0|，保证 (v0 + w*d0) 与 d0 同号，严格无超调
    final maxSpeed = omega * displacement.abs();
    return velocity.clamp(-maxSpeed, maxSpeed);
  }

  double positionAt(double t) {
    if (t <= 0.0) return target + d0;
    final expTerm = math.exp(-omega * t);
    return target + (d0 + (v0 + omega * d0) * t) * expTerm;
  }

  double velocityAt(double t) {
    if (t <= 0.0) return v0;
    final expTerm = math.exp(-omega * t);
    return (v0 - omega * (v0 + omega * d0) * t) * expTerm;
  }

  bool isSettled(
    double t, {
    double positionEpsilon = 0.05,
    double velocityEpsilon = 0.5,
  }) {
    final posErr = (positionAt(t) - target).abs();
    final velErr = velocityAt(t).abs();
    return posErr <= positionEpsilon && velErr <= velocityEpsilon;
  }
}

/// 底部水波导航栏实时动态配色令牌（全部源自 [AnchorTokens]，严禁任何硬编码主题色）。
@immutable
class WaterRippleNavPalette {
  const WaterRippleNavPalette({
    required this.barFill,
    required this.barTopSheen,
    required this.wavePeakStroke,
    required this.waveMidStroke,
    required this.waveEdgeStroke,
    required this.orbBaseFill,
    required this.orbRadialHighlight,
    required this.orbRadialMid,
    required this.orbRadialEdge,
    required this.orbBorder,
    required this.orbGlow,
    required this.orbShadow,
    required this.orbForeground,
    required this.inactiveForeground,
    required this.flat,
  });

  final Color barFill;
  final Color barTopSheen;
  final Color wavePeakStroke;
  final Color waveMidStroke;
  final Color waveEdgeStroke;
  final Color orbBaseFill;
  final Color orbRadialHighlight;
  final Color orbRadialMid;
  final Color orbRadialEdge;
  final Color orbBorder;
  final Color orbGlow;
  final Color orbShadow;
  final Color orbForeground;
  final Color inactiveForeground;
  final bool flat;

  factory WaterRippleNavPalette.resolve(
    AnchorTokens tokens, {
    required Brightness brightness,
    required bool flat,
  }) {
    final isDark = brightness == Brightness.dark;
    if (flat) {
      // pure-print 墨水屏：无模糊、无发光、无径向炫光，仅保留克制清晰实线
      return WaterRippleNavPalette(
        barFill: tokens.surface,
        barTopSheen: Colors.transparent,
        wavePeakStroke: tokens.hairline,
        waveMidStroke: tokens.hairline,
        waveEdgeStroke: tokens.hairline,
        orbBaseFill: tokens.surface,
        orbRadialHighlight: Colors.transparent,
        orbRadialMid: Colors.transparent,
        orbRadialEdge: Colors.transparent,
        orbBorder: tokens.accent,
        orbGlow: Colors.transparent,
        orbShadow: Colors.transparent,
        orbForeground: tokens.accent,
        inactiveForeground: tokens.text3,
        flat: true,
      );
    }

    final accentPeak = Color.lerp(
      tokens.accent,
      Colors.white,
      isDark ? 0.16 : 0.06,
    )!;

    final barFill = tokens.glass.withValues(alpha: isDark ? 0.72 : 0.82);
    final barTopSheen = Color.alphaBlend(
      tokens.surface.withValues(alpha: isDark ? 0.14 : 0.28),
      barFill,
    );
    final orbBaseFill = Color.lerp(
      tokens.surface,
      tokens.accent,
      isDark ? 0.16 : 0.08,
    )!
        .withValues(alpha: isDark ? 0.94 : 0.96);
    final orbHighlightTint = Color.lerp(
      tokens.accent,
      Colors.white,
      isDark ? 0.34 : 0.42,
    )!;

    return WaterRippleNavPalette(
      barFill: barFill,
      barTopSheen: barTopSheen,
      wavePeakStroke: accentPeak.withValues(alpha: isDark ? 0.86 : 0.78),
      waveMidStroke: tokens.accent.withValues(alpha: isDark ? 0.26 : 0.20),
      waveEdgeStroke: tokens.hairline.withValues(alpha: isDark ? 0.75 : 0.90),
      orbBaseFill: orbBaseFill,
      orbRadialHighlight: Color.lerp(
        orbBaseFill,
        orbHighlightTint,
        isDark ? 0.34 : 0.24,
      )!
          .withValues(alpha: isDark ? 0.95 : 0.97),
      orbRadialMid: Color.lerp(
        tokens.surface,
        tokens.accent,
        isDark ? 0.18 : 0.10,
      )!
          .withValues(alpha: isDark ? 0.94 : 0.96),
      orbRadialEdge: Color.lerp(
        tokens.surface,
        tokens.accent,
        isDark ? 0.10 : 0.04,
      )!
          .withValues(alpha: isDark ? 0.94 : 0.96),
      orbBorder: Color.lerp(
        tokens.accent,
        isDark ? Colors.white : tokens.surface,
        isDark ? 0.22 : 0.10,
      )!
          .withValues(alpha: isDark ? 0.68 : 0.52),
      orbGlow: tokens.accent.withValues(alpha: isDark ? 0.38 : 0.24),
      orbShadow: Colors.black.withValues(alpha: isDark ? 0.38 : 0.10),
      orbForeground: tokens.accent,
      inactiveForeground: tokens.text3,
      flat: false,
    );
  }
}

/// 纯平海平线贴底 · 三圆弧水波凹湾悬浮球导航栏（方案 1）。
///
/// 性能与交互保障：
/// - 动画由内部 `Ticker` + `ValueNotifier<double>` 驱动，通过 `ValueListenableBuilder`
///   与 `RepaintBoundary` 仅重绘底栏波浪、描边与悬浮球，绝不触发父级壳层或页签重建；
/// - 首次挂载瞬时落位到 [selectedIndex]，不播放从左滑出的首帧位移；
/// - 所有强调色与材质实时响应 [AnchorTokens] 与 [AnchorCardTokens]（含 `pure-print` 墨水屏）。
class WaterRippleNavBar extends StatefulWidget {
  const WaterRippleNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.flatOverride,
  }) : assert(items.length > 0);

  final List<WaterRippleNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// 仅在需要显式覆盖皮肤平面模式（如单元测试）时传入；默认读取 `context.cardTokens.flat`。
  final bool? flatOverride;

  @override
  State<WaterRippleNavBar> createState() => _WaterRippleNavBarState();
}

class _WaterRippleNavBarState extends State<WaterRippleNavBar>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final ValueNotifier<double> _curXNotifier;

  CriticallyDampedSpring? _spring;
  Duration _springStartElapsed = Duration.zero;
  bool _hasStartedElapsed = false;
  double _lastVelocity = 0.0;
  double _lastWidth = 0.0;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _curXNotifier = ValueNotifier<double>(0.0);
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _curXNotifier.dispose();
    super.dispose();
  }

  double _tabCenterX(int index, double width) {
    final count = widget.items.length;
    if (count <= 0 || width <= 0) return 0.0;
    final clamped = index.clamp(0, count - 1);
    return (clamped + 0.5) * (width / count);
  }

  void _startSpringTo(double targetX) {
    final currentX = _curXNotifier.value;
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || (targetX - currentX).abs() < 0.01) {
      _ticker.stop();
      _spring = null;
      _lastVelocity = 0.0;
      _curXNotifier.value = targetX;
      return;
    }
    _spring = CriticallyDampedSpring(
      start: currentX,
      target: targetX,
      initialVelocity: _lastVelocity,
      omega: kWaterRippleNavSpringOmega,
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
      _curXNotifier.value = spring.target;
      _lastVelocity = 0.0;
      _spring = null;
      _ticker.stop();
      return;
    }
    _curXNotifier.value = spring.positionAt(dtSec);
    _lastVelocity = spring.velocityAt(dtSec);
  }

  @override
  void didUpdateWidget(WaterRippleNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_initialized && _lastWidth > 0) {
      if (oldWidget.selectedIndex != widget.selectedIndex ||
          oldWidget.items.length != widget.items.length) {
        _startSpringTo(_tabCenterX(widget.selectedIndex, _lastWidth));
      }
    }
  }

  void _syncWidth(double width) {
    if (width <= 0) return;
    if (!_initialized) {
      _initialized = true;
      _lastWidth = width;
      _curXNotifier.value = _tabCenterX(widget.selectedIndex, width);
      return;
    }
    if ((width - _lastWidth).abs() > 0.5) {
      final oldWidth = _lastWidth;
      _lastWidth = width;
      final newTarget = _tabCenterX(widget.selectedIndex, width);
      if (_spring == null) {
        _curXNotifier.value = newTarget;
      } else {
        // 屏幕旋转/宽度变化时按比例映射当前位置并平滑收敛到新目标
        final scaledX = oldWidth > 0 ? (_curXNotifier.value / oldWidth) * width : newTarget;
        _curXNotifier.value = scaledX;
        _lastVelocity = 0.0;
        _startSpringTo(newTarget);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final brightness = Theme.of(context).brightness;
    final isFlat = widget.flatOverride ?? context.cardTokens.flat;
    final palette = WaterRippleNavPalette.resolve(
      tokens,
      brightness: brightness,
      flat: isFlat,
    );
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final totalBarHeight = kWaterRippleNavBarHeight + safeBottom;
    final safeIndex = widget.selectedIndex.clamp(0, widget.items.length - 1);
    final activeItem = widget.items[safeIndex];

    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.08,
      child: SizedBox(
        height: totalBarHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            _syncWidth(width);

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 1. 纯平海平线 + 三圆弧水波凹湾毛玻璃本体 + 顶部 1.25px 弧光描边
                Positioned.fill(
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _curXNotifier,
                      builder: (context, curX, _) {
                        final geo = computeBottomWaveGeometry(
                          width: width,
                          curX: curX,
                          tabCount: widget.items.length,
                        );
                        return _BottomWaveBackdrop(
                          geometry: geo,
                          palette: palette,
                        );
                      },
                    ),
                  ),
                ),

                // 2. 5 大页签常规槽位（选中项平滑淡出；非激活项随水波做 9px 连续排斥微交互）
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: kWaterRippleNavBarHeight,
                  child: Row(
                    children: List<Widget>.generate(widget.items.length, (i) {
                      final item = widget.items[i];
                      final selected = i == safeIndex;
                      final tabStep = width / widget.items.length;
                      final tabCenter = _tabCenterX(i, width);
                      final disableAnimations = MediaQuery.disableAnimationsOf(context);

                      final slotContent = Semantics(
                        button: true,
                        selected: selected,
                        label: item.label,
                        child: PressableScale(
                          pressedScale: 0.90,
                          onTap: () => widget.onSelect(i),
                          child: AnimatedOpacity(
                            opacity: selected ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 19,
                                  color: palette.inactiveForeground,
                                ),
                                const SizedBox(height: 2.5),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.inactiveForeground,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );

                      return Expanded(
                        child: disableAnimations
                            ? slotContent
                            : ValueListenableBuilder<double>(
                                valueListenable: _curXNotifier,
                                builder: (context, curX, child) {
                                  final shiftX = selected
                                      ? 0.0
                                      : computeTabRepulsionOffsetX(
                                          tabCenterX: tabCenter,
                                          orbX: curX,
                                          tabStep: tabStep,
                                          index: i,
                                          count: widget.items.length,
                                        );
                                  return Transform.translate(
                                    offset: Offset(shiftX, 0),
                                    child: child,
                                  );
                                },
                                child: slotContent,
                              ),
                      );
                    }),
                  ),
                ),

                // 3. 同心悬浮正圆岛（直径 52px，圆心 y = 15px，顶部柔和探出海平线 11px）
                ValueListenableBuilder<double>(
                  valueListenable: _curXNotifier,
                  builder: (context, curX, child) {
                    return Positioned(
                      left: curX - kWaterRippleNavOrbRadius,
                      top: kWaterRippleNavOrbCenterY - kWaterRippleNavOrbRadius,
                      width: kWaterRippleNavOrbRadius * 2,
                      height: kWaterRippleNavOrbRadius * 2,
                      child: child!,
                    );
                  },
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: _FloatingNavOrb(
                        key: const ValueKey<String>('water_ripple_nav_orb'),
                        item: activeItem,
                        palette: palette,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BottomWaveBackdrop extends StatelessWidget {
  const _BottomWaveBackdrop({
    required this.geometry,
    required this.palette,
  });

  final BottomWaveGeometry geometry;
  final WaterRippleNavPalette palette;

  @override
  Widget build(BuildContext context) {
    final fillContent = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.flat ? palette.barFill : null,
        gradient: palette.flat
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.barTopSheen,
                  palette.barFill,
                ],
                stops: const [0.0, 0.45],
              ),
      ),
      child: const SizedBox.expand(),
    );

    final clippedBody = ClipPath(
      clipper: _BottomWaveClipper(geometry: geometry),
      child: palette.flat
          ? fillContent
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: fillContent,
            ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        clippedBody,
        CustomPaint(
          key: const ValueKey<String>('water_ripple_nav_border'),
          painter: _BottomWaveBorderPainter(
            geometry: geometry,
            palette: palette,
          ),
        ),
      ],
    );
  }
}

class _BottomWaveClipper extends CustomClipper<Path> {
  const _BottomWaveClipper({required this.geometry});

  final BottomWaveGeometry geometry;

  @override
  Path getClip(Size size) => geometry.buildFillPath(size.height);

  @override
  bool shouldReclip(covariant _BottomWaveClipper oldClipper) {
    return oldClipper.geometry.curX != geometry.curX ||
        oldClipper.geometry.width != geometry.width ||
        oldClipper.geometry.r2 != geometry.r2;
  }
}

class _BottomWaveBorderPainter extends CustomPainter {
  const _BottomWaveBorderPainter({
    required this.geometry,
    required this.palette,
  });

  final BottomWaveGeometry geometry;
  final WaterRippleNavPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final path = geometry.buildTopWavePath();
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;

    if (palette.flat) {
      paint.color = palette.waveEdgeStroke;
    } else {
      final cxNorm = (geometry.curX / size.width).clamp(0.0, 1.0);
      final span = ((geometry.dx * 1.55) / size.width).clamp(0.12, 0.36);
      final leftStop = (cxNorm - span).clamp(0.0, cxNorm);
      final rightStop = (cxNorm + span).clamp(cxNorm, 1.0);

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
        stops: [0.0, leftStop, cxNorm, rightStop, 1.0],
      ).createShader(Offset.zero & size);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _BottomWaveBorderPainter oldDelegate) {
    return oldDelegate.geometry.curX != geometry.curX ||
        oldDelegate.geometry.width != geometry.width ||
        oldDelegate.geometry.r2 != geometry.r2 ||
        oldDelegate.palette.wavePeakStroke != palette.wavePeakStroke ||
        oldDelegate.palette.waveEdgeStroke != palette.waveEdgeStroke ||
        oldDelegate.palette.flat != palette.flat;
  }
}

class _FloatingNavOrb extends StatelessWidget {
  const _FloatingNavOrb({
    super.key,
    required this.item,
    required this.palette,
  });

  final WaterRippleNavItem item;
  final WaterRippleNavPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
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
          width: palette.flat ? 1.35 : 1.2,
        ),
        boxShadow: palette.flat
            ? null
            : [
                BoxShadow(
                  color: palette.orbGlow,
                  blurRadius: 14,
                  spreadRadius: 0.5,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: palette.orbShadow,
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            item.icon,
            size: 19,
            color: palette.orbForeground,
          ),
          const SizedBox(height: 1.5),
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.orbForeground,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}
