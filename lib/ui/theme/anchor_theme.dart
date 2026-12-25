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

const List<PoeticSkinMeta> kPoeticSkins = <PoeticSkinMeta>[
  PoeticSkinMeta(id: 'frost-night', zhName: '霜夜', enName: 'Frost Night', polarity: 'dark'),
  PoeticSkinMeta(id: 'nautical', zhName: '航海日志', enName: 'Nautical', polarity: 'both'),
  PoeticSkinMeta(id: 'lapis', zhName: '青金石', enName: 'Lapis', polarity: 'light'),
  PoeticSkinMeta(id: 'bamboo', zhName: '竹简', enName: 'Bamboo', polarity: 'light'),
  PoeticSkinMeta(id: 'briefing', zhName: '简报', enName: 'Briefing', polarity: 'light'),
  PoeticSkinMeta(id: 'column', zhName: '专栏', enName: 'Column', polarity: 'light'),
  PoeticSkinMeta(id: 'academic', zhName: '学术', enName: 'Academic', polarity: 'light'),
  PoeticSkinMeta(id: 'flexoki', zhName: '墨韵', enName: 'Flexoki', polarity: 'light'),
  PoeticSkinMeta(id: 'newsprint', zhName: '新闻纸', enName: 'Newsprint', polarity: 'light'),
  PoeticSkinMeta(id: 'xuan', zhName: '宣纸', enName: 'Xuan Paper', polarity: 'light'),
  PoeticSkinMeta(id: 'pure-print', zhName: '纯印', enName: 'Pure Print', polarity: 'light'),
];

const List<({String id, String zh, String en})> kAccentMetas = [
  (id: 'green', zh: '松绿', en: 'Green'),
  (id: 'brass', zh: '黄铜', en: 'Brass'),
  (id: 'blue', zh: '海蓝', en: 'Blue'),
  (id: 'chart', zh: '海图', en: 'Chart'),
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
