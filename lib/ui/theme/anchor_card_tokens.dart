import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 立体卡片视觉令牌（对齐 PWA `tokens.css` 的 `--card-grad / --card-hi / --card-sh /
/// `--card-sh-press / --card-sh-sm / --card-bd`）。
///
/// 职责：
/// - `AnchorTokens` 只承载颜色（由 `tools/gen_tokens.mjs` 从 tokens.css 生成），渐变与阴影不是颜色，
///   无法进入生成链；这里用 Dart 侧 ThemeExtension 表达，不修改生成器；
/// - 渐变由 `--surface / --canvas` 用 [Color.lerp] 派生（等价于 CSS `color-mix`），
///   11 套诗境自动适配纸面底色，不写死海图色；
/// - 纯印皮肤（`pure-print`）退化为平面线框：无渐变、无投影、边框改用 `--line`。
///
/// 协作对象：`anchor_theme.dart`（构建主题时注入）、`liquid_glass.dart`
/// （`anchorCardDecoration` 读取本令牌）、`settings_sheet.dart` / `knowledge_tab.dart`（卡片与行）。
@immutable
class AnchorCardTokens extends ThemeExtension<AnchorCardTokens> {
  const AnchorCardTokens({
    required this.gradientTop,
    required this.gradientMid,
    required this.gradientBottom,
    required this.midStop,
    required this.shadows,
    required this.shadowsPressed,
    required this.shadowsSmall,
    required this.borderColor,
    required this.flat,
  });

  /// 卡片渐变顶部色（`color-mix(surface 92%, #ffffff)` / 深色 88%）
  final Color gradientTop;

  /// 卡片渐变中段色（即 `--surface` 本身）
  final Color gradientMid;

  /// 卡片渐变底部色（浅色混 `--canvas` 10%，深色混 `#0b1016` 14%）
  final Color gradientBottom;

  /// 渐变中段停靠点（浅色 0.62 / 深色 0.54）
  final double midStop;

  /// 标准外投影（`--card-sh`）
  final List<BoxShadow> shadows;

  /// 按压态外投影（`--card-sh-press`，比标准更紧更浅）
  final List<BoxShadow> shadowsPressed;

  /// 小卡片外投影（`--card-sh-sm`，用于知识库列表行等密集行卡片）
  final List<BoxShadow> shadowsSmall;

  /// 卡片描边色（`--card-bd`）
  final Color borderColor;

  /// 是否退平面（纯印皮肤为 true：无渐变、无投影）
  final bool flat;

  /// 按当前偏好解析立体卡片令牌。
  ///
  /// [skinId] 用于判定纯印（`pure-print` 只存在于浅色极性的固定皮肤）；
  /// 其余情况一律以 [tokens] 的 `surface / canvas` 派生渐变，与 `resolveAnchorTokens` 的回落规则保持一致。
  factory AnchorCardTokens.resolve({
    required String skinId,
    required Brightness brightness,
    required AnchorTokens tokens,
  }) {
    final isDark = brightness == Brightness.dark;
    // 纯印只有浅色预设；强行切深色时 `resolveAnchorTokens` 会回落 nautical_dark，此处同样不启平面模式
    final flat = skinId == 'pure-print' && !isDark;

    final top = Color.lerp(tokens.surface, Colors.white, isDark ? 0.12 : 0.08)!;
    final bottom = isDark
        ? Color.lerp(tokens.surface, const Color(0xFF0B1016), 0.14)!
        : Color.lerp(tokens.surface, tokens.canvas, 0.10)!;

    if (flat) {
      return AnchorCardTokens(
        gradientTop: tokens.surface,
        gradientMid: tokens.surface,
        gradientBottom: tokens.surface,
        midStop: 0.5,
        shadows: const <BoxShadow>[],
        shadowsPressed: const <BoxShadow>[],
        shadowsSmall: const <BoxShadow>[],
        borderColor: tokens.line,
        flat: true,
      );
    }

    if (isDark) {
      const ink = Color(0xFF000000);
      return AnchorCardTokens(
        gradientTop: top,
        gradientMid: tokens.surface,
        gradientBottom: bottom,
        midStop: 0.54,
        shadows: <BoxShadow>[
          _shadow(ink, 0.26, 1, 1),
          _shadow(ink, 0.30, 4, 10),
          _shadow(ink, 0.42, 12, 22),
        ],
        shadowsPressed: <BoxShadow>[
          _shadow(ink, 0.24, 1, 2),
          _shadow(ink, 0.24, 2, 6),
          _shadow(ink, 0.30, 6, 12),
        ],
        shadowsSmall: <BoxShadow>[
          _shadow(ink, 0.22, 1, 1),
          _shadow(ink, 0.26, 3, 8),
        ],
        borderColor: const Color(0x24B0D4EB),
        flat: false,
      );
    }

    const ink = Color(0xFF0F232B);
    return AnchorCardTokens(
      gradientTop: top,
      gradientMid: tokens.surface,
      gradientBottom: bottom,
      midStop: 0.62,
      shadows: <BoxShadow>[
        _shadow(ink, 0.05, 1, 1),
        _shadow(ink, 0.09, 4, 10),
        _shadow(ink, 0.16, 12, 22),
      ],
      shadowsPressed: <BoxShadow>[
        _shadow(ink, 0.06, 1, 2),
        _shadow(ink, 0.08, 2, 6),
        _shadow(ink, 0.12, 6, 12),
      ],
      shadowsSmall: <BoxShadow>[
        _shadow(ink, 0.05, 1, 1),
        _shadow(ink, 0.10, 3, 8),
      ],
      borderColor: const Color(0x1A0F232B),
      flat: false,
    );
  }

  static BoxShadow _shadow(Color color, double alpha, double dy, double blur) {
    return BoxShadow(
      color: color.withValues(alpha: alpha),
      offset: Offset(0, dy),
      blurRadius: blur,
    );
  }

  /// 生成卡片装饰：渐变纸面 + `--card-bd` 描边 + 分级投影（纯印皮肤为平面实色 + 线框）。
  ///
  /// [pressed] 切换为按压态投影；[small] 使用 `--card-sh-sm`（密集列表行）。
  BoxDecoration decoration({
    double radius = 15,
    bool pressed = false,
    bool small = false,
    Color? borderColor,
  }) {
    final shadowList = flat
        ? const <BoxShadow>[]
        : (pressed ? shadowsPressed : (small ? shadowsSmall : shadows));
    return BoxDecoration(
      gradient: flat
          ? null
          : LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[gradientTop, gradientMid, gradientBottom],
              stops: <double>[0, midStop, 1],
            ),
      color: flat ? gradientMid : null,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? this.borderColor, width: 1.0),
      boxShadow: shadowList,
    );
  }

  @override
  AnchorCardTokens copyWith({
    Color? gradientTop,
    Color? gradientMid,
    Color? gradientBottom,
    double? midStop,
    List<BoxShadow>? shadows,
    List<BoxShadow>? shadowsPressed,
    List<BoxShadow>? shadowsSmall,
    Color? borderColor,
    bool? flat,
  }) {
    return AnchorCardTokens(
      gradientTop: gradientTop ?? this.gradientTop,
      gradientMid: gradientMid ?? this.gradientMid,
      gradientBottom: gradientBottom ?? this.gradientBottom,
      midStop: midStop ?? this.midStop,
      shadows: shadows ?? this.shadows,
      shadowsPressed: shadowsPressed ?? this.shadowsPressed,
      shadowsSmall: shadowsSmall ?? this.shadowsSmall,
      borderColor: borderColor ?? this.borderColor,
      flat: flat ?? this.flat,
    );
  }

  @override
  AnchorCardTokens lerp(covariant ThemeExtension<AnchorCardTokens>? other, double t) {
    if (other is! AnchorCardTokens) return this;
    return AnchorCardTokens(
      gradientTop: Color.lerp(gradientTop, other.gradientTop, t) ?? gradientTop,
      gradientMid: Color.lerp(gradientMid, other.gradientMid, t) ?? gradientMid,
      gradientBottom: Color.lerp(gradientBottom, other.gradientBottom, t) ?? gradientBottom,
      midStop: midStop + (other.midStop - midStop) * t,
      shadows: t < 0.5 ? shadows : other.shadows,
      shadowsPressed: t < 0.5 ? shadowsPressed : other.shadowsPressed,
      shadowsSmall: t < 0.5 ? shadowsSmall : other.shadowsSmall,
      borderColor: Color.lerp(borderColor, other.borderColor, t) ?? borderColor,
      flat: t < 0.5 ? flat : other.flat,
    );
  }
}

extension AnchorCardContext on BuildContext {
  /// 读取当前主题的立体卡片令牌；未注入时按明暗极性即时计算兜底。
  AnchorCardTokens get cardTokens {
    final theme = Theme.of(this);
    final existing = theme.extension<AnchorCardTokens>();
    if (existing != null) return existing;
    return AnchorCardTokens.resolve(
      skinId: 'nautical',
      brightness: theme.brightness,
      tokens: theme.extension<AnchorTokens>() ?? resolveAnchorTokens(brightness: theme.brightness),
    );
  }
}
