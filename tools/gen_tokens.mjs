#!/usr/bin/env node
/**
 * Reads `../anchor-pwa/src/styles/tokens.css` and generates:
 *   1. `lib/theme/anchor_tokens.json` (structured resolved color map)
 *   2. `lib/theme/anchor_tokens.g.dart` (Flutter ThemeExtension<AnchorTokens>)
 *
 * Zero external dependencies — runs directly with Node.js 20+.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FLUTTER_ROOT = path.resolve(__dirname, '..');
const TOKENS_CSS_PATH = path.resolve(FLUTTER_ROOT, '../anchor-pwa/src/styles/tokens.css');
const OUT_JSON_PATH = path.join(FLUTTER_ROOT, 'lib/theme/anchor_tokens.json');
const OUT_DART_PATH = path.join(FLUTTER_ROOT, 'lib/theme/anchor_tokens.g.dart');

const SKINS = [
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
];

const SKIN_DEFAULT_POLARITY = {
  nautical: 'dynamic',
  lapis: 'light',
  bamboo: 'light',
  briefing: 'light',
  column: 'light',
  academic: 'light',
  flexoki: 'light',
  newsprint: 'light',
  xuan: 'light',
  'frost-night': 'dark',
  'pure-print': 'light',
};

const ACCENTS = ['brass', 'blue', 'chart', 'green', 'graphite'];

// Core semantic color tokens mapped to Dart fields on AnchorTokens
const COLOR_TOKEN_FIELDS = [
  ['canvas', '--canvas'],
  ['surface', '--surface'],
  ['paper', '--paper'],
  ['line', '--line'],
  ['hover', '--hover'],
  ['sel', '--sel'],
  ['glass', '--glass'],
  ['lens', '--lens'],
  ['thick', '--thick'],
  ['bgCard', '--bg-card'],
  ['bgCardSolid', '--bg-card-solid'],
  ['bgCardHover', '--bg-card-hover'],
  ['bgSubtle', '--bg-subtle'],
  ['bgMuted', '--bg-muted'],
  ['hairline', '--hairline'],
  ['hairlineSoft', '--hairline-soft'],
  ['text1', '--text-1'],
  ['text2', '--text-2'],
  ['text3', '--text-3'],
  ['text4', '--text-4'],
  ['toastBg', '--toast-bg'],
  ['toastFg', '--toast-fg'],
  ['accent', '--accent'],
  ['accentInk', '--accent-ink'],
  ['accentSoft', '--accent-soft'],
  ['statusRed', '--status-red'],
  ['statusRedSoft', '--status-red-soft'],
  ['statusOrange', '--status-orange'],
  ['statusOrangeSoft', '--status-orange-soft'],
  ['statusGreen', '--status-green'],
  ['statusGreenSoft', '--status-green-soft'],
  ['statusGreenInk', '--status-green-ink'],
  ['statusSky', '--status-sky'],
  ['statusSkySoft', '--status-sky-soft'],
  ['statusGray', '--status-gray'],
  ['backdropMask', '--backdrop-mask'],
  ['codeCardBg', '--code-card-bg'],
  ['codeCardHeader', '--code-card-header'],
  ['codeCardBorder', '--code-card-border'],
  ['codeFg', '--code-fg'],
  ['codeComment', '--code-comment'],
  ['codeKeyword', '--code-keyword'],
  ['codeString', '--code-string'],
  // Markdown 语义令牌（源自 PC v1.8.2，各诗境独立覆写：高亮底、五色提示块、加粗墨色）
  ['mdMarkBg', '--md-mark-bg'],
  ['mdCalloutNote', '--md-callout-note'],
  ['mdCalloutTip', '--md-callout-tip'],
  ['mdCalloutImportant', '--md-callout-important'],
  ['mdCalloutWarning', '--md-callout-warning'],
  ['mdCalloutCaution', '--md-callout-caution'],
  ['mdStrong', '--md-strong'],
];

function stripCommentsAndAtRules(css) {
  let out = css.replace(/\/\*[\s\S]*?\*\//g, '');
  // Strip @media { ... } blocks cleanly by brace counting
  let result = '';
  let i = 0;
  while (i < out.length) {
    if (out.startsWith('@media', i)) {
      const braceStart = out.indexOf('{', i);
      if (braceStart === -1) break;
      let depth = 1;
      let j = braceStart + 1;
      while (j < out.length && depth > 0) {
        if (out[j] === '{') depth++;
        else if (out[j] === '}') depth--;
        j++;
      }
      i = j;
      continue;
    }
    result += out[i++];
  }
  return result;
}

function parseRuleBlocks(css) {
  const cleaned = stripCommentsAndAtRules(css);
  const blocks = [];
  const re = /([^{}]+)\{([^{}]+)\}/g;
  let m;
  while ((m = re.exec(cleaned)) !== null) {
    const selectors = m[1]
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean);
    const vars = {};
    const declRe = /(--[a-zA-Z0-9_-]+)\s*:\s*([^;]+);/g;
    let d;
    while ((d = declRe.exec(m[2])) !== null) {
      vars[d[1].trim()] = d[2].trim().replace(/\s+/g, ' ');
    }
    if (Object.keys(vars).length > 0) {
      blocks.push({ selectors, vars });
    }
  }
  return blocks;
}

function resolveVar(name, map, depth = 0) {
  if (depth > 8) return undefined;
  let val = map[name];
  if (!val) return undefined;
  const varRe = /var\((--[a-zA-Z0-9_-]+)(?:,\s*([^)]+))?\)/g;
  val = val.replace(varRe, (_, ref, fallback) => {
    const resolved = resolveVar(ref, map, depth + 1);
    return resolved !== undefined ? resolved : (fallback ?? '').trim();
  });
  return val.trim();
}

function parseCssColorToArgbInt(raw) {
  if (!raw) return null;
  const s = raw.trim();
  if (s.toLowerCase() === 'transparent') return 0x00000000;
  if (s.startsWith('#')) {
    const hex = s.slice(1);
    if (hex.length === 3) {
      const r = parseInt(hex[0] + hex[0], 16);
      const g = parseInt(hex[1] + hex[1], 16);
      const b = parseInt(hex[2] + hex[2], 16);
      return ((0xff << 24) | (r << 16) | (g << 8) | b) >>> 0;
    }
    if (hex.length === 6) {
      return ((0xff << 24) | parseInt(hex, 16)) >>> 0;
    }
    if (hex.length === 8) {
      const r = parseInt(hex.slice(0, 2), 16);
      const g = parseInt(hex.slice(2, 4), 16);
      const b = parseInt(hex.slice(4, 6), 16);
      const a = parseInt(hex.slice(6, 8), 16);
      return ((a << 24) | (r << 16) | (g << 8) | b) >>> 0;
    }
  }
  const rgba = s.match(
    /^rgba?\(\s*(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?)(?:\s*,\s*(\d+(?:\.\d+)?))?\s*\)$/i,
  );
  if (rgba) {
    const r = Math.min(255, Math.max(0, Math.round(Number(rgba[1]))));
    const g = Math.min(255, Math.max(0, Math.round(Number(rgba[2]))));
    const b = Math.min(255, Math.max(0, Math.round(Number(rgba[3]))));
    const a = rgba[4] !== undefined ? Math.min(255, Math.max(0, Math.round(Number(rgba[4]) * 255))) : 255;
    return ((a << 24) | (r << 16) | (g << 8) | b) >>> 0;
  }
  return null;
}

function toDartColorHex(argb) {
  return '0x' + argb.toString(16).toUpperCase().padStart(8, '0');
}

function buildResolvedMap(blocks, { theme, accent, skin }) {
  const merged = {};
  for (const b of blocks) {
    const matched = b.selectors.some((sel) => {
      if (sel.includes('data-vibrancy')) return false;
      if (sel === ':root') return true;
      if (sel === `:root[data-theme="${theme}"]`) return true;
      if (sel === `:root[data-theme="${theme}"][data-accent="${accent}"]`) return true;
      if (skin !== 'nautical' && sel === `:root[data-skin="${skin}"]`) return true;
      return false;
    });
    if (matched) Object.assign(merged, b.vars);
  }
  // Ensure explicit accent wins over skin default only for nautical, or when user picked an accent
  // Align with anchor-pwa tokens.css: skin block overrides base theme, accent block applies accent vars
  const out = {};
  for (const [field, cssVar] of COLOR_TOKEN_FIELDS) {
    const resolved = resolveVar(cssVar, merged);
    let argb = parseCssColorToArgbInt(resolved);
    // `--md-strong: currentColor` 表示沿用正文墨色（CSS 关键字无法转 ARGB），回落同一诗境的 --text-1
    if (argb === null && resolved && resolved.trim().toLowerCase() === 'currentcolor') {
      argb = parseCssColorToArgbInt(resolveVar('--text-1', merged));
    }
    if (argb === null) {
      throw new Error(`Unable to parse color for ${cssVar} (resolved="${resolved}") in ${skin}/${theme}/${accent}`);
    }
    out[field] = toDartColorHex(argb);
  }
  return out;
}

function main() {
  if (!fs.existsSync(TOKENS_CSS_PATH)) {
    throw new Error(`Source tokens.css not found at: ${TOKENS_CSS_PATH}`);
  }
  const css = fs.readFileSync(TOKENS_CSS_PATH, 'utf8');
  const blocks = parseRuleBlocks(css);

  // Build base presets:
  // - nautical: light & dark
  // - 10 poetic skins: their native polarity (and fallback light/dark)
  // - 5 accents × (light, dark)
  const skinPresets = {};
  for (const skin of SKINS) {
    const pol = SKIN_DEFAULT_POLARITY[skin];
    if (pol === 'dynamic') {
      skinPresets[`${skin}_light`] = buildResolvedMap(blocks, { theme: 'light', accent: 'brass', skin });
      skinPresets[`${skin}_dark`] = buildResolvedMap(blocks, { theme: 'dark', accent: 'brass', skin });
    } else {
      skinPresets[`${skin}_${pol}`] = buildResolvedMap(blocks, { theme: pol, accent: 'brass', skin });
    }
  }

  const accentOverrides = {};
  for (const accent of ACCENTS) {
    for (const theme of ['light', 'dark']) {
      const m = buildResolvedMap(blocks, { theme, accent, skin: 'nautical' });
      accentOverrides[`${accent}_${theme}`] = {
        accent: m.accent,
        accentInk: m.accentInk,
        accentSoft: m.accentSoft,
      };
    }
  }

  fs.mkdirSync(path.dirname(OUT_JSON_PATH), { recursive: true });
  fs.writeFileSync(
    OUT_JSON_PATH,
    JSON.stringify({ generatedFrom: 'anchor-pwa/src/styles/tokens.css', skins: skinPresets, accents: accentOverrides }, null, 2) + '\n',
    'utf8',
  );

  // Emit Dart ThemeExtension<AnchorTokens>
  const fieldsDecl = COLOR_TOKEN_FIELDS.map(([f]) => `  final Color ${f};`).join('\n');
  const ctorParams = COLOR_TOKEN_FIELDS.map(([f]) => `    required this.${f},`).join('\n');
  const copyWithParams = COLOR_TOKEN_FIELDS.map(([f]) => `    Color? ${f},`).join('\n');
  const copyWithBody = COLOR_TOKEN_FIELDS.map(([f]) => `      ${f}: ${f} ?? this.${f},`).join('\n');
  const lerpBody = COLOR_TOKEN_FIELDS.map(([f]) => `      ${f}: Color.lerp(${f}, other.${f}, t) ?? ${f},`).join('\n');

  const emitPreset = (key, map) => {
    const entries = COLOR_TOKEN_FIELDS.map(([f]) => `    ${f}: Color(${map[f]}),`).join('\n');
    return `  '${key}': AnchorTokens(\n${entries}\n  ),`;
  };

  const emitAccent = (key, map) =>
    `  '${key}': (accent: Color(${map.accent}), accentInk: Color(${map.accentInk}), accentSoft: Color(${map.accentSoft})),`;

  const dart = `// GENERATED CODE — DO NOT MODIFY BY HAND.
// Source: anchor-pwa/src/styles/tokens.css
// Generator: node tools/gen_tokens.mjs

import 'package:material_ui/material_ui.dart';

@immutable
class AnchorTokens extends ThemeExtension<AnchorTokens> {
  const AnchorTokens({
${ctorParams}
  });

${fieldsDecl}

  @override
  AnchorTokens copyWith({
${copyWithParams}
  }) {
    return AnchorTokens(
${copyWithBody}
    );
  }

  @override
  AnchorTokens lerp(covariant ThemeExtension<AnchorTokens>? other, double t) {
    if (other is! AnchorTokens) return this;
    return AnchorTokens(
${lerpBody}
    );
  }
}

const Map<String, AnchorTokens> kAnchorSkinPresets = <String, AnchorTokens>{
${Object.entries(skinPresets).map(([k, v]) => emitPreset(k, v)).join('\n')}
};

const Map<String, ({Color accent, Color accentInk, Color accentSoft})> kAnchorAccentPresets = {
${Object.entries(accentOverrides).map(([k, v]) => emitAccent(k, v)).join('\n')}
};

/// Resolves [AnchorTokens] for a given poetic skin, brightness, and optional accent override.
/// Aligns with anchor-pwa fixed-polarity fallback: when explicit [brightness] conflicts
/// with a fixed-polarity skin (e.g. light mode on frost-night or dark mode on lapis),
/// falls back to nautical_light / nautical_dark so canvas, surface, and text switch cleanly.
AnchorTokens resolveAnchorTokens({
  String skinId = 'frost-night',
  Brightness brightness = Brightness.dark,
  String? accentId,
}) {
  final isDark = brightness == Brightness.dark;
  final suffix = isDark ? 'dark' : 'light';
  final base =
      kAnchorSkinPresets['\${skinId}_\$suffix'] ??
      kAnchorSkinPresets['nautical_\$suffix']!;

  if (accentId != null) {
    final ov = kAnchorAccentPresets['\${accentId}_\$suffix'];
    if (ov != null) {
      return base.copyWith(
        accent: ov.accent,
        accentInk: ov.accentInk,
        accentSoft: ov.accentSoft,
      );
    }
  }
  return base;
}
`;

  fs.writeFileSync(OUT_DART_PATH, dart, 'utf8');
  console.log(
    `Generated ${Object.keys(skinPresets).length} skin presets & ${Object.keys(accentOverrides).length} accent overrides (${COLOR_TOKEN_FIELDS.length} color tokens each).`,
  );
}

main();
