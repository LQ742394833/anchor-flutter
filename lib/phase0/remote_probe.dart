import 'dart:convert';
import 'package:dio/dio.dart';

enum RemoteProviderKind { gitee, github, gitlab }

/// Strips all whitespace/newlines before Base64 decoding (required for Gitee/GitHub/GitLab blobs).
String decodeRemoteBase64ToUtf8(String rawBase64) {
  final cleaned = rawBase64.replaceAll(RegExp(r'\s+'), '');
  return utf8.decode(base64Decode(cleaned));
}

/// Redacts `access_token` query parameters from URLs before logging.
String redactSensitiveUrl(String url) {
  return url.replaceAllMapped(
    RegExp(r'([?&]access_token=)[^&]+', caseSensitive: false),
    (m) => '${m.group(1)}***',
  );
}

class RemoteProbeResult {
  const RemoteProbeResult({
    required this.ok,
    required this.summary,
    this.headSha,
    this.fileCount,
  });

  final bool ok;
  final String summary;
  final String? headSha;
  final int? fileCount;
}

class Phase0RemoteProbe {
  Phase0RemoteProbe({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              headers: const {'Accept': 'application/json'},
            ),
          );

  final Dio _dio;

  Future<RemoteProbeResult> probe({
    required RemoteProviderKind provider,
    required String repoPath,
    required String branch,
    required String token,
  }) async {
    final cleanRepo = repoPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final cleanBranch = branch.trim().isEmpty ? 'main' : branch.trim();
    final cleanToken = token.trim();

    if (cleanRepo.isEmpty || cleanToken.isEmpty) {
      return const RemoteProbeResult(ok: false, summary: '请填写仓库路径与令牌');
    }

    try {
      final sw = Stopwatch()..start();
      String headSha;
      int treeCount;

      switch (provider) {
        case RemoteProviderKind.gitee:
          final branchResp = await _dio.get<Map<String, dynamic>>(
            'https://gitee.com/api/v5/repos/$cleanRepo/branches/${Uri.encodeComponent(cleanBranch)}',
            queryParameters: {'access_token': cleanToken},
          );
          headSha = (branchResp.data?['commit']?['sha'] ?? '').toString();
          final treeResp = await _dio.get<Map<String, dynamic>>(
            'https://gitee.com/api/v5/repos/$cleanRepo/git/trees/$headSha',
            queryParameters: {'recursive': 1, 'access_token': cleanToken},
          );
          treeCount = (treeResp.data?['tree'] as List?)?.length ?? 0;

        case RemoteProviderKind.github:
          final headers = {
            'Authorization': 'Bearer $cleanToken',
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          };
          final branchResp = await _dio.get<Map<String, dynamic>>(
            'https://api.github.com/repos/$cleanRepo/branches/${Uri.encodeComponent(cleanBranch)}',
            options: Options(headers: headers),
          );
          headSha = (branchResp.data?['commit']?['sha'] ?? '').toString();
          final treeResp = await _dio.get<Map<String, dynamic>>(
            'https://api.github.com/repos/$cleanRepo/git/trees/$headSha?recursive=1',
            options: Options(headers: headers),
          );
          treeCount = (treeResp.data?['tree'] as List?)?.length ?? 0;

        case RemoteProviderKind.gitlab:
          final encodedProject = Uri.encodeComponent(cleanRepo);
          final headers = {'Authorization': 'Bearer $cleanToken'};
          final branchResp = await _dio.get<Map<String, dynamic>>(
            'https://gitlab.com/api/v4/projects/$encodedProject/repository/branches/${Uri.encodeComponent(cleanBranch)}',
            options: Options(headers: headers),
          );
          headSha = (branchResp.data?['commit']?['id'] ?? '').toString();
          final treeResp = await _dio.get<List<dynamic>>(
            'https://gitlab.com/api/v4/projects/$encodedProject/repository/tree',
            queryParameters: {'ref': headSha, 'recursive': true, 'per_page': 100},
            options: Options(headers: headers),
          );
          treeCount = treeResp.data?.length ?? 0;
      }

      sw.stop();
      final shortSha = headSha.length > 8 ? headSha.substring(0, 8) : headSha;
      return RemoteProbeResult(
        ok: true,
        headSha: headSha,
        fileCount: treeCount,
        summary: '直连成功 (${sw.elapsedMilliseconds}ms) · HEAD $shortSha · 树条目 $treeCount',
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final safeUrl = redactSensitiveUrl(e.requestOptions.uri.toString());
      return RemoteProbeResult(
        ok: false,
        summary: '请求失败 (HTTP ${status ?? 'ERR'}): ${e.message ?? e.type.name} [$safeUrl]',
      );
    } catch (e) {
      return RemoteProbeResult(ok: false, summary: '异常: $e');
    }
  }
}
