import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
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

/// Shared frosted glass segmented control matching PWA `.ap-lg-field` + `.ap-lg-lens`.
class LiquidSegmentedBar<T> extends StatelessWidget {
  const LiquidSegmentedBar({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<({T key, String label})> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(13),
      blur: 14,
      showShadow: false,
      tint: t.bgCard.withValues(alpha: isDark ? 0.52 : 0.65),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: options.map((opt) {
          final sel = opt.key == value;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(opt.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: sel
                    ? BoxDecoration(
                        color: t.lens.withValues(alpha: isDark ? 0.88 : 0.96),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.18)
                              : t.hairline,
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      )
                    : null,
                alignment: Alignment.center,
                child: Text(
                  opt.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: sel ? t.text1 : t.text3,
                    fontSize: 13,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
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
