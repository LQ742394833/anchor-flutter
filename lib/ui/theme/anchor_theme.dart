import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:material_ui/material_ui.dart';

class PoeticSkinMeta {
  const PoeticSkinMeta({
    required this.id,
    required this.zhName,
    required this.enName,
    required this.polarity, // 'both' | 'dark' | 'light'
  });

  final String id;
  final String zhName;
  final String enName;
  final String polarity;
}

/// 11 套诗境皮肤元数据（名称与 PWA `domain/poeticThemes.ts` 的 `nameZh / nameEn` 逐字对齐）。
///
/// 顺序也对齐 PWA `POETIC_THEMES`（海月潮生打头、满船星河次之、淡墨留白收尾），
/// 避免同一套皮肤在两端设置页出现在不同位置。
const List<PoeticSkinMeta> kPoeticSkins = <PoeticSkinMeta>[
  PoeticSkinMeta(id: 'nautical', zhName: '海月潮生', enName: 'Tidal Moon', polarity: 'both'),
  PoeticSkinMeta(id: 'lapis', zhName: '雨过天青', enName: 'Celadon Sky', polarity: 'light'),
  PoeticSkinMeta(id: 'bamboo', zhName: '茂林修竹', enName: 'Bamboo Grove', polarity: 'light'),
  PoeticSkinMeta(id: 'briefing', zhName: '云帆沧海', enName: 'Ocean Sail', polarity: 'light'),
  PoeticSkinMeta(id: 'column', zhName: '红炉点雪', enName: 'Crimson Snow', polarity: 'light'),
  PoeticSkinMeta(id: 'academic', zhName: '方塘一鉴', enName: 'Mirror Pond', polarity: 'light'),
  PoeticSkinMeta(id: 'flexoki', zhName: '晴窗日暖', enName: 'Sunny Window', polarity: 'light'),
  PoeticSkinMeta(id: 'newsprint', zhName: '秋水文章', enName: 'Autumn Prose', polarity: 'light'),
  PoeticSkinMeta(id: 'xuan', zhName: '松烟点绛', enName: 'Pine Cinnabar', polarity: 'light'),
  PoeticSkinMeta(id: 'frost-night', zhName: '满船星河', enName: 'Starlit Boat', polarity: 'dark'),
  PoeticSkinMeta(id: 'pure-print', zhName: '淡墨留白', enName: 'Pale Ink', polarity: 'light'),
];

/// 5 个强调色预设（中文名对齐 PWA `SettingsSheet.ACCENTS`：黄铜 / 系统蓝 / 海图蓝 / 航标绿 / 石墨）。
/// 顺序也与 PWA 一致；`zh/en` 仅用于 Tooltip 与无障碍标签，PWA 侧是纯色圆点无文字。
const List<({String id, String zh, String en})> kAccentMetas = [
  (id: 'brass', zh: '黄铜', en: 'Brass'),
  (id: 'blue', zh: '系统蓝', en: 'System Blue'),
  (id: 'chart', zh: '海图蓝', en: 'Chart Blue'),
  (id: 'green', zh: '航标绿', en: 'Beacon Green'),
  (id: 'graphite', zh: '石墨', en: 'Graphite'),
];

ThemeMode resolveThemeMode(String mode) => switch (mode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

ThemeData buildAnchorThemeData({
  required UiPrefs prefs,
  required Brightness brightness,
}) {
  final tokens = resolveAnchorTokens(
    skinId: prefs.skinId,
    brightness: brightness,
    accentId: prefs.accentId,
  );
  // 立体卡片令牌：渐变与投影不是颜色，无法由 gen_tokens 生成，这里按同一套 surface/canvas 派生
  final cardTokens = AnchorCardTokens.resolve(
    skinId: prefs.skinId,
    brightness: brightness,
    tokens: tokens,
  );
  final isDark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: tokens.accent,
    onPrimary: tokens.accentInk,
    secondary: tokens.accent,
    onSecondary: tokens.accentInk,
    error: tokens.statusRed,
    onError: Colors.white,
    surface: tokens.surface,
    onSurface: tokens.text1,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.canvas,
    canvasColor: tokens.canvas,
    cardColor: tokens.bgCardSolid,
    dividerColor: tokens.hairline,
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.canvas,
      foregroundColor: tokens.text1,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: tokens.accent,
      foregroundColor: tokens.accentInk,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.bgSubtle,
      hintStyle: TextStyle(color: tokens.text4, fontSize: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.accent, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    textTheme: (isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme)
        .apply(bodyColor: tokens.text1, displayColor: tokens.text1),
    extensions: <ThemeExtension<dynamic>>[tokens, cardTokens],
  );
}

extension AnchorThemeContext on BuildContext {
  AnchorTokens get tokens =>
      Theme.of(this).extension<AnchorTokens>() ??
      resolveAnchorTokens(brightness: Theme.of(this).brightness);
}
