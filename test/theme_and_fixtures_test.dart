import 'dart:convert';
import 'dart:io';

import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnchorTokens generated presets', () {
    test('contains all 11 poetic skins (12 presets) and 5 accents x 2 themes', () {
      expect(kAnchorSkinPresets.length, 12);
      expect(kAnchorAccentPresets.length, 10);

      for (final skin in const [
        'nautical',
        'lapis',
        'bamboo',
        'briefing',
        'column',
        'academic',
        'flexoki',
        'newsprint',
        'xuan',
        'frost-night',
        'pure-print',
      ]) {
        final lightTokens = resolveAnchorTokens(
          skinId: skin,
          brightness: Brightness.light,
        );
        final darkTokens = resolveAnchorTokens(
          skinId: skin,
          brightness: Brightness.dark,
        );
        expect(lightTokens.canvas, isA<Color>());
        expect(darkTokens.canvas, isA<Color>());
      }
    });

    test('fixed-polarity skins fall back to nautical when explicit brightness conflicts', () {
      final frostLight = resolveAnchorTokens(
        skinId: 'frost-night',
        brightness: Brightness.light,
      );
      expect(frostLight.canvas, kAnchorSkinPresets['nautical_light']!.canvas);

      final lapisDark = resolveAnchorTokens(
        skinId: 'lapis',
        brightness: Brightness.dark,
      );
      expect(lapisDark.canvas, kAnchorSkinPresets['nautical_dark']!.canvas);
    });

    test('accent override replaces accent/accentInk/accentSoft', () {
      final base = resolveAnchorTokens(
        skinId: 'frost-night',
        brightness: Brightness.dark,
      );
      final withGreen = resolveAnchorTokens(
        skinId: 'frost-night',
        brightness: Brightness.dark,
        accentId: 'green',
      );
      expect(withGreen.accent, kAnchorAccentPresets['green_dark']!.accent);
      expect(withGreen.canvas, base.canvas);
    });
  });

  group('Golden fixtures presence & JSON validity', () {
    const fixtureFiles = [
      'merge.golden.json',
      'repo_path.golden.json',
      'lunar.golden.json',
      'doc_drag.golden.json',
      'doc_sync.golden.json',
      'review.golden.json',
    ];

    for (final name in fixtureFiles) {
      test('loads $name cleanly', () {
        final file = File('test/fixtures/$name');
        expect(file.existsSync(), isTrue, reason: 'Missing fixture: $name');
        final decoded = jsonDecode(file.readAsStringSync());
        expect(decoded, isA<Map<String, dynamic>>());
      });
    }
  });
}
