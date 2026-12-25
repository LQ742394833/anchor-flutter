import 'package:anchor_mobile/domain/changelog.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 立体卡片令牌与更新日志的纯函数校验（v1.9.0）。
///
/// 覆盖：
/// - `AnchorCardTokens.resolve` 按 `surface / canvas` 派生渐变（不是硬编码海图色）、纯印退平面；
/// - 深浅两套投影分级正确（按压态比标准投影更轻）；
/// - `kChangelog` 版本倒序且首条与 `kAppVersion` 对齐。
void main() {
  group('AnchorCardTokens 立体卡片令牌', () {
    AnchorTokens light() => resolveAnchorTokens(skinId: 'nautical', brightness: Brightness.light);
    AnchorTokens dark() => resolveAnchorTokens(skinId: 'frost-night', brightness: Brightness.dark);

    test('浅色：三段渐变从 surface 派生，渐变色不写死固定色值', () {
      final tokens = light();
      final card = AnchorCardTokens.resolve(
        skinId: 'nautical',
        brightness: Brightness.light,
        tokens: tokens,
      );
      expect(card.flat, isFalse);
      expect(card.gradientMid, tokens.surface);
      // 顶部比 surface 更亮（向白色混 8%），底部更接近 canvas（向 canvas 混 10%）
      expect(card.gradientTop.r, greaterThanOrEqualTo(tokens.surface.r));
      expect(card.gradientBottom.b, lessThanOrEqualTo(tokens.surface.b + 0.001));
      expect(card.midStop, closeTo(0.62, 1e-9));
      expect(card.shadows.length, 3);
      expect(card.shadowsSmall.length, 2);
    });

    test('深色：中段停靠 0.54，底部向 #0b1016 压暗', () {
      final tokens = dark();
      final card = AnchorCardTokens.resolve(
        skinId: 'frost-night',
        brightness: Brightness.dark,
        tokens: tokens,
      );
      expect(card.flat, isFalse);
      expect(card.midStop, closeTo(0.54, 1e-9));
      expect(card.gradientBottom.b, lessThan(tokens.surface.b));
    });

    test('按压态投影比标准投影更轻（最深一层模糊半径更小）', () {
      final card = AnchorCardTokens.resolve(
        skinId: 'nautical',
        brightness: Brightness.light,
        tokens: light(),
      );
      double maxBlur(List<BoxShadow> s) =>
          s.map((e) => e.blurRadius).reduce((a, b) => a > b ? a : b);
      expect(maxBlur(card.shadowsPressed), lessThan(maxBlur(card.shadows)));
      expect(card.shadowsPressed.length, 3);
    });

    test('纯印皮肤退平面：无渐变、无投影、描边改用 --line', () {
      final tokens = resolveAnchorTokens(skinId: 'pure-print', brightness: Brightness.light);
      final card = AnchorCardTokens.resolve(
        skinId: 'pure-print',
        brightness: Brightness.light,
        tokens: tokens,
      );
      expect(card.flat, isTrue);
      expect(card.shadows, isEmpty);
      expect(card.shadowsPressed, isEmpty);
      expect(card.shadowsSmall, isEmpty);
      expect(card.borderColor, tokens.line);
      final deco = card.decoration(radius: 12);
      expect(deco.gradient, isNull);
      expect(deco.boxShadow, isEmpty);
    });

    test('纯印 + 深色极性冲突时回落非平面（resolveAnchorTokens 回落 nautical_dark）', () {
      final tokens = resolveAnchorTokens(skinId: 'pure-print', brightness: Brightness.dark);
      final card = AnchorCardTokens.resolve(
        skinId: 'pure-print',
        brightness: Brightness.dark,
        tokens: tokens,
      );
      expect(card.flat, isFalse);
      expect(card.shadows, isNotEmpty);
    });

    test('decoration: small 使用小投影，pressed 使用按压投影，标题边框可覆盖', () {
      final card = AnchorCardTokens.resolve(
        skinId: 'nautical',
        brightness: Brightness.light,
        tokens: light(),
      );
      final normal = card.decoration(radius: 12);
      final small = card.decoration(radius: 12, small: true);
      final pressed = card.decoration(radius: 12, pressed: true);
      expect(normal.gradient, isA<LinearGradient>());
      expect((normal.gradient as LinearGradient).stops, <double>[0, 0.62, 1]);
      expect(small.boxShadow!.length, 2);
      double maxBlur(List<BoxShadow> s) =>
          s.map((e) => e.blurRadius).reduce((a, b) => a > b ? a : b);
      expect(maxBlur(pressed.boxShadow!), lessThan(maxBlur(normal.boxShadow!)));

      const custom = Color(0xFF112233);
      expect(card.decoration(borderColor: custom).border!.top.color, custom);
    });
  });

  group('domain/changelog 移动端更新日志', () {
    test('版本按语义化倒序排列，首条为当前版本', () {
      expect(kChangelog, isNotEmpty);
      expect(kChangelog.first.version, kAppVersion);
      for (var i = 0; i < kChangelog.length; i++) {
        final e = kChangelog[i];
        expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(e.version), isTrue, reason: e.version);
        expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(e.date), isTrue, reason: e.date);
        expect(e.title, isNotEmpty);
        expect(e.items, isNotEmpty);
        for (final it in e.items) {
          expect(kChangelogTypeLabel.containsKey(it.type), isTrue, reason: it.type);
          expect(it.text.trim(), isNotEmpty);
        }
        if (i > 0) {
          expect(isNewerSemver(e.version, kChangelog[i - 1].version), isFalse,
              reason: '${e.version} 应早于 ${kChangelog[i - 1].version}');
        }
      }
    });

    test('getChangelogByVersion 忽略前导 v，getCurrentChangelog 未匹配时回退最新一条', () {
      final first = kChangelog.first;
      expect(getChangelogByVersion(first.version)?.version, first.version);
      expect(getChangelogByVersion('v${first.version}')?.version, first.version);
      expect(getChangelogByVersion('V${first.version}')?.version, first.version);
      expect(getChangelogByVersion('9.9.9'), isNull);
      expect(getCurrentChangelog('9.9.9')?.version, first.version);
    });
  });
}
