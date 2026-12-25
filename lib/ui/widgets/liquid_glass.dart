import 'dart:math' as math;
import 'dart:ui';

import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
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

/// Implements Anchor PWA's `.ap-lg` Liquid Glass 3-part recipe:
/// 1. Real `BackdropFilter` frosted blur
/// 2. Top-left radial specular sheen
/// 3. Subtle refractive rim highlight border + elevation shadow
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
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final Color? tint;
  final EdgeInsetsGeometry? padding;
  final bool showShadow;
  final bool isLens;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
    );
  }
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

/// Standard translucent Anchor card (`.ap-card`) allowing the nautical contour
/// background to breathe softly underneath while keeping 60fps list performance.
BoxDecoration anchorCardDecoration(
  BuildContext context, {
  double radius = 15,
  Color? borderColor,
}) {
  final t = context.tokens;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: t.bgCard.withValues(alpha: isDark ? 0.72 : 0.86),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: borderColor ?? (isDark ? Colors.white.withValues(alpha: 0.09) : t.hairline),
      width: 0.8,
    ),
  );
}
