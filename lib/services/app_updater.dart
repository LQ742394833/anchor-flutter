import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const String kAppVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: '1.1.0');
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

/// Builds an ordered list of APK download URLs.
/// For `github.com` release URLs, tries fast China accelerator mirrors first
/// before falling back to direct GitHub.
List<String> buildApkDownloadCandidates(String url) {
  final clean = url.trim();
  if (clean.isEmpty) return const <String>[];
  if (clean.startsWith('https://github.com/')) {
    return <String>[
      'https://ghfast.top/$clean',
      'https://gh-proxy.com/$clean',
      clean,
    ];
  }
  return <String>[clean];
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
    throw Exception('无法解析发版清单响应');
  }

  /// Downloads APK into `cache/updates/` and triggers Android native installer.
  Future<void> downloadAndInstallApk(
    String downloadUrl, {
    void Function(double progress)? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('仅 Android 支持应用内自动安装 APK');
    }
    if (downloadUrl.trim().isEmpty) {
      throw ArgumentError('该版本未包含可下载的 APK 资产');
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

    for (final candidate in candidates) {
      if (await apkFile.exists()) {
        await apkFile.delete();
      }
      try {
        await _dio.download(
          candidate,
          apkFile.path,
          options: Options(
            receiveTimeout: const Duration(minutes: 3),
            followRedirects: true,
          ),
          onReceiveProgress: (received, total) {
            if (total > 0 && onProgress != null) {
              onProgress((received / total).clamp(0.0, 1.0));
            }
          },
        );
        // Guard against mirror returning a tiny HTML error page instead of an APK (>1 MiB).
        if (await apkFile.exists() && await apkFile.length() > 1024 * 1024) {
          lastError = null;
          break;
        }
        lastError = Exception('下载文件异常（体积过小）');
      } catch (e) {
        lastError = e;
      }
    }

    if (lastError != null) {
      if (await apkFile.exists()) await apkFile.delete();
      throw lastError;
    }

    await _channel.invokeMethod<bool>('installApk', <String, dynamic>{
      'path': apkFile.path,
    });
  }
}
