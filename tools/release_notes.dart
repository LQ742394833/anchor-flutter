/// 从内置 [kChangelog] 生成指定版本的 Release 正文（纯文本变更列表）。
///
/// 背景：Release 正文会被 Android 端「检测到新版本」的更新卡 / 启动升级弹框直接展示。
/// v1.9.5 之前 CI 往正文里写的是 APK 下载链接与 SHA-256，用户看到的是下载地址而不是
/// 版本变更内容；v1.9.3 / v1.9.4 客户端没有过滤逻辑，因此必须从服务端正文根治：
/// 正文 = 本版本逐条变更（`- 【修复】…` / `- 【新增】…` / `- 【优化】…`），
/// APK 由 Release 附件承载。
///
/// 用法：
///   dart run tools/release_notes.dart 1.9.5   # 也接受 v1.9.5
///
/// 输出：stdout 为纯文本正文，长度不超过 [kMaxReleaseNotesChars]。
/// 上限取 380 的原因：v1.9.4 更新卡按 400 字截断、v1.9.3 升级弹框按 500 字截断，
/// 留余量避免正文被客户端截出「…」半句。
/// 找不到该版本时输出空串并以退出码 1 结束，调用方可回退到兜底文案。
library;

import 'dart:io';

import 'package:anchor_mobile/domain/changelog.dart';

/// Release 正文字符上限（低于 v1.9.4 更新卡 400 字、v1.9.3 弹框 500 字的截断点）。
const int kMaxReleaseNotesChars = 380;

/// 超出上限时追加的收尾条目（不带类别前缀，避免被当成某一类的具体改动）。
const String kTruncatedTail = '- 以及其余若干问题修复与体验优化';

/// 发版正文中省略的「凑数」条目：与 PWA / Flutter / PC 版本号统一这类信息
/// 对用户没有增量价值，却会占掉正文长度名额（挤掉真正有内容的变更）。
final RegExp _versionUnifyNoise = RegExp(r'^与\s*(PWA|Flutter|PC|安卓|iOS)\b.*版本号统一为');

/// 把 [entry] 渲染为 Release 正文纯文本；超过 [maxChars] 时按整条裁剪。
String renderReleaseNotes(ChangelogEntry entry, {int maxChars = kMaxReleaseNotesChars}) {
  final lines = <String>[];
  for (final it in entry.items) {
    if (_versionUnifyNoise.hasMatch(it.text)) continue;
    final label = kChangelogTypeLabel[it.type];
    lines.add(label == null ? '- ${it.text}' : '- 【$label】${it.text}');
  }
  if (lines.isEmpty) return '';
  final full = lines.join('\n');
  if (full.length <= maxChars) return full;

  final kept = <String>[];
  for (final line in lines) {
    final next = [...kept, line, kTruncatedTail].join('\n');
    if (next.length > maxChars) break;
    kept.add(line);
  }
  if (kept.isEmpty) {
    // 单条就超过上限：按字符硬截断并保留收尾提示，保证不返回超长正文
    if (full.length <= maxChars) return full;
    final tail = '\n$kTruncatedTail';
    final room = maxChars - tail.length;
    if (room <= 0) return full.substring(0, maxChars);
    return '${full.substring(0, room)}$tail';
  }
  return [...kept, kTruncatedTail].join('\n');
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('用法：dart run tools/release_notes.dart <版本号，如 1.9.5 或 v1.9.5>');
    exit(64);
  }
  final entry = getChangelogByVersion(args.first);
  if (entry == null || entry.items.isEmpty) {
    stderr.writeln('kChangelog 中没有 ${args.first} 的条目');
    exit(1);
  }
  final body = renderReleaseNotes(entry);
  if (body.isEmpty) {
    stderr.writeln('${args.first} 的条目全部被过滤，无可用正文');
    exit(1);
  }
  stdout.writeln(body);
}
