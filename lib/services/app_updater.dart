import 'dart:async';
import 'dart:io';

import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const String kAppVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: '1.12.3');
const String kUpdateGitHubRepo = String.fromEnvironment(
  'UPDATE_GITHUB_REPO',
  defaultValue: 'LQ742394833/anchor-flutter',
);
const String kUpdateGiteeRepo = String.fromEnvironment(
  'UPDATE_GITEE_REPO',
  defaultValue: 'xiaoaijun/anchor-flutter',
);

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.available,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.htmlUrl,
    required this.source,
  });

  final bool available;
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String htmlUrl;
  final String source; // 'gitee' | 'github'
}

/// Compares dotted SemVer strings (e.g. `1.2.0` vs `1.1.9`).
bool isNewerSemver(String remote, String current) {
  List<int> parse(String s) {
    final clean = s.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    final core = clean.split('-').first.split('+').first;
    final parts = core.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }

  final r = parse(remote);
  final c = parse(current);
  for (var i = 0; i < 3; i++) {
    if (r[i] != c[i]) return r[i] > c[i];
  }
  return false;
}

/// Parses GitHub or Gitee latest-release JSON payload into [UpdateCheckResult].
UpdateCheckResult parseReleasePayload(
  Map<String, dynamic> payload, {
  required String currentVersion,
  required String source,
  required String fallbackHtmlUrl,
}) {
  final rawTag = payload['tag_name']?.toString() ?? '';
  final latest = rawTag.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
  final notes = payload['body']?.toString() ?? '';
  final htmlUrl = (payload['html_url']?.toString().isNotEmpty ?? false)
      ? payload['html_url'].toString()
      : fallbackHtmlUrl;

  var downloadUrl = '';
  final assets = payload['assets'];
  if (assets is List) {
    final apks = assets.whereType<Map>().where((a) {
      final name = a['name']?.toString().toLowerCase() ?? '';
      return name.endsWith('.apk');
    }).toList();
    if (apks.isNotEmpty) {
      final preferred = apks.firstWhere(
        (a) => (a['name']?.toString().toLowerCase() ?? '').contains('arm64'),
        orElse: () => apks.first,
      );
      downloadUrl = preferred['browser_download_url']?.toString() ?? '';
    }
  }

  return UpdateCheckResult(
    available: latest.isNotEmpty && isNewerSemver(latest, currentVersion),
    currentVersion: currentVersion,
    latestVersion: latest.isEmpty ? currentVersion : latest,
    releaseNotes: notes,
    downloadUrl: downloadUrl,
    htmlUrl: htmlUrl,
    source: source,
  );
}

/// 构造 APK 下载候选地址列表（按经验优先级排序）。
///
/// 对 `github.com` 的 Release 资产地址，先尝试国内加速镜像，最后回退到 GitHub 直连；
/// 非 GitHub 地址（例如 Gitee Release 附件）直接使用原地址。
///
/// 注意：`ghfast.top` 已于 2026-12 实测失效（TCP 建连即失败），因此不再列入候选，
/// 否则下载会一直卡到接收超时（用户看到的「3 分钟 receive timeout / 11%」）。
List<String> buildApkDownloadCandidates(String url) {
  final clean = url.trim();
  if (clean.isEmpty) return const <String>[];
  if (clean.startsWith('https://github.com/')) {
    return <String>[
      'https://gh-proxy.com/$clean',
      'https://ghproxy.icu/$clean',
      'https://ghproxy.net/$clean',
      clean,
    ];
  }
  return <String>[clean];
}

/// 判断下载结果是否为合法 APK（ZIP 魔数 `PK\\x03\\x04` 且体积大于 1 MiB）。
///
/// 镜像站故障时经常返回 HTTP 200 的 HTML 错误页（几百字节到几 KB），
/// 只校验体积不足以识别，必须同时校验 ZIP 魔数。
Future<bool> isValidApkFile(File file) async {
  if (!await file.exists()) return false;
  final length = await file.length();
  if (length <= 1024 * 1024) return false;
  final raf = await file.open();
  try {
    final head = await raf.read(4);
    return head.length == 4 &&
        head[0] == 0x50 && // P
        head[1] == 0x4B && // K
        head[2] == 0x03 &&
        head[3] == 0x04;
  } finally {
    await raf.close();
  }
}

/// 并发探测各候选地址，返回「可用候选」列表（可用者按入参顺序保留）。
///
/// 每个候选发一个 `Range: bytes=0-1023` 的小请求：只有返回 2xx/206 且响应体以
/// `PK\x03\x04` 开头（说明镜像真的转发到了 APK 本体）才算可用。
/// 这样可以在几秒内淘汰失效镜像，而不是把完整下载拖到接收超时。
///
/// 注意：这里不用 `Future.timeout`——被测 Future 的运行时类型可能是 `Future<Never>`
///（`probe` 直接抛错时），会让 `onTimeout` 的 `() => false` 在运行时触发类型错误，
/// 导致整批探测一起失败。改用 Completer + Timer 显式接管结果与超时。
Future<List<String>> probeApkCandidates(
  List<String> candidates,
  Future<bool> Function(String url) probe, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final usable = <String>[];

  Future<bool> probeWithTimeout(String url) {
    final completer = Completer<bool>();
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(false);
    });
    probe(url).then(
      (ok) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete(ok);
      },
      onError: (Object _) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    return completer.future;
  }

  // 并发探测：任一候选挂起都不会阻塞其它候选的可用性判断
  final results = await Future.wait(
    candidates.map((c) => probeWithTimeout(c)),
  );
  for (var i = 0; i < candidates.length; i++) {
    if (results[i]) usable.add(candidates[i]);
  }
  return usable;
}

class AppUpdater {
  AppUpdater({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ));

  final Dio _dio;
  static const MethodChannel _channel =
      MethodChannel('cn.anchor.anchor_mobile/updater');

  /// Checks Gitee Releases first (if configured for China direct access),
  /// then falls back to GitHub Releases.
  Future<UpdateCheckResult> checkForUpdate({
    String currentVersion = kAppVersion,
    String giteeRepo = kUpdateGiteeRepo,
    String githubRepo = kUpdateGitHubRepo,
  }) async {
    UpdateCheckResult? giteeResult;
    if (giteeRepo.trim().isNotEmpty) {
      try {
        final slug = giteeRepo.trim();
        final resp = await _dio.get<dynamic>(
          'https://gitee.com/api/v5/repos/$slug/releases/latest',
        );
        if (resp.data is Map<String, dynamic>) {
          final parsed = parseReleasePayload(
            resp.data as Map<String, dynamic>,
            currentVersion: currentVersion,
            source: 'gitee',
            fallbackHtmlUrl: 'https://gitee.com/$slug/releases',
          );
          giteeResult = parsed;
          if (!parsed.available || parsed.downloadUrl.isNotEmpty) {
            return parsed;
          }
        }
      } catch (_) {
        // Fall through to GitHub
      }
    }

    final slug = githubRepo.trim();
    try {
      final resp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$slug/releases/latest',
        options: Options(headers: const {'Accept': 'application/vnd.github+json'}),
      );
      if (resp.data is Map<String, dynamic>) {
        return parseReleasePayload(
          resp.data as Map<String, dynamic>,
          currentVersion: currentVersion,
          source: 'github',
          fallbackHtmlUrl: 'https://github.com/$slug/releases/latest',
        );
      }
    } catch (_) {
      // If GitHub API is rate-limited/blocked but Gitee already told us the latest tag,
      // fall back to the canonical GitHub release asset URL for that tag.
      if (giteeResult != null && giteeResult.available) {
        final ver = giteeResult.latestVersion;
        return UpdateCheckResult(
          available: true,
          currentVersion: currentVersion,
          latestVersion: ver,
          releaseNotes: giteeResult.releaseNotes,
          downloadUrl:
              'https://github.com/$slug/releases/download/v$ver/anchor-flutter-v$ver-arm64-v8a.apk',
          htmlUrl: 'https://github.com/$slug/releases/tag/v$ver',
          source: 'github-fallback',
        );
      }
      rethrow;
    }
    throw Exception(AppLang.strings.t('无法解析发版清单响应', 'Unable to parse release manifest response'));
  }

  /// 探测单个候选地址是否真的能取到 APK 本体。
  ///
  /// 只请求前 1 KiB 并校验 ZIP 魔数 `PK\x03\x04`：镜像返回 HTML 错误页时字节头是 `<`，
  /// 直接判定为不可用，不进入完整下载阶段。
  Future<bool> _probeCandidate(String url) async {
    final resp = await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: const {'Range': 'bytes=0-1023'},
        followRedirects: true,
        validateStatus: (code) => code != null && code >= 200 && code < 400,
        receiveTimeout: const Duration(seconds: 6),
        sendTimeout: const Duration(seconds: 6),
      ),
    );
    final data = resp.data;
    if (data == null || data.length < 4) return false;
    return data[0] == 0x50 && data[1] == 0x4B && data[2] == 0x03 && data[3] == 0x04;
  }

  /// Downloads APK into `cache/updates/` and triggers Android native installer.
  Future<void> downloadAndInstallApk(
    String downloadUrl, {
    void Function(double progress)? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(AppLang.strings.t(
        '仅 Android 支持应用内自动安装 APK',
        'In-app APK install is only supported on Android',
      ));
    }
    if (downloadUrl.trim().isEmpty) {
      throw ArgumentError(AppLang.strings.t(
        '该版本未包含可下载的 APK 资产',
        'This release has no downloadable APK asset',
      ));
    }

    final cacheDir = await getTemporaryDirectory();
    final updatesDir =
        Directory('${cacheDir.path}${Platform.pathSeparator}updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final apkFile =
        File('${updatesDir.path}${Platform.pathSeparator}anchor-update.apk');
    final candidates = buildApkDownloadCandidates(downloadUrl);
    Object? lastError;
    final errors = <String>[];

    // 先并发探测各候选：可用的排前面，失效镜像直接跳过，避免把完整下载拖到超时
    final probed = await probeApkCandidates(candidates, _probeCandidate);
    final ordered = <String>[
      ...probed,
      ...candidates.where((c) => !probed.contains(c)),
    ];

    for (final candidate in ordered) {
      if (await apkFile.exists()) {
        await apkFile.delete();
      }
      try {
        await _dio.download(
          candidate,
          apkFile.path,
          options: Options(
            // 单候选接收超时降到 45s：镜像挂起时尽快切换下一个，不把用户卡在 11%
            receiveTimeout: const Duration(seconds: 45),
            sendTimeout: const Duration(seconds: 15),
            followRedirects: true,
          ),
          onReceiveProgress: (received, total) {
            if (total > 0 && onProgress != null) {
              onProgress((received / total).clamp(0.0, 1.0));
            }
          },
        );
        // 双重校验：镜像故障时会返回 HTTP 200 的 HTML 错误页，仅校验体积不足以识别
        if (await isValidApkFile(apkFile)) {
          lastError = null;
          break;
        }
        lastError = Exception(AppLang.strings.t(
          '下载文件不是有效 APK（可能命中镜像错误页）',
          'Downloaded file is not a valid APK (likely a mirror error page)',
        ));
      } catch (e) {
        lastError = e;
      }
      errors.add('$candidate => $lastError');
    }

    if (lastError != null) {
      if (await apkFile.exists()) await apkFile.delete();
      throw Exception(AppLang.strings.t(
        '全部下载候选均失败：\n${errors.join('\n')}',
        'All download candidates failed://n${errors.join('\n')}',
      ));
    }

    await _channel.invokeMethod<bool>('installApk', <String, dynamic>{
      'path': apkFile.path,
    });
  }
}
