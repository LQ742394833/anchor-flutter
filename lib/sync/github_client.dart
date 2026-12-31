import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:dio/dio.dart';

const int kGitHubMaxContentsBytes = 1024 * 1024; // 1 MiB
const int kGitHubMaxRefAttempts = 3;

class GitHubClient implements RemoteClient {
  GitHubClient({
    required this.owner,
    required this.repo,
    required this.token,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.github.com/',
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                headers: const {
                  'Accept': 'application/vnd.github+json',
                  'X-GitHub-Api-Version': '2022-11-28',
                },
              ),
            );

  final String owner;
  final String repo;
  final String token;
  final Dio _dio;

  Future<dynamic> _req(
    String method,
    String path, {
    Map<String, dynamic>? query,
    dynamic data,
  }) async {
    try {
      final resp = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {'Authorization': 'Bearer $token'},
        ),
      );
      return resp.data;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        final hdrs = <String, String>{};
        e.response?.headers.forEach((k, v) {
          if (v.isNotEmpty) hdrs[k.toLowerCase()] = v.first;
        });
        throw mapRemoteHttpError(
          SyncProvider.github,
          status,
          e.response?.data,
          e.message ?? 'HTTP $status',
          headers: hdrs,
        );
      }
      throw SyncError(
        code: 'network',
        message: AppLang.strings.t(
          '网络请求失败：${e.message ?? e.type.name}',
          'Network request failed: ${e.message ?? e.type.name}',
        ),
      );
    }
  }

  @override
  Future<({String name, String sha})> getBranch(String branch) async {
    final data = await _req('GET', 'repos/$owner/$repo/branches/${Uri.encodeComponent(branch)}');
    if (data is! Map) {
      throw SyncError(
        code: 'unknown',
        message: AppLang.strings.t('GitHub 返回分支格式异常', 'Unexpected GitHub branch response'),
      );
    }
    final sha = (data['commit'] is Map ? data['commit']['sha'] : null)?.toString() ?? '';
    return (name: data['name']?.toString() ?? branch, sha: sha);
  }

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async {
    final data = await _req('GET', 'repos/$owner/$repo/git/trees/$sha', query: {'recursive': 1});
    if (data is! Map) return const <RemoteTreeEntry>[];
    if (data['truncated'] == true) {
      throw SyncError(
        code: 'server',
        message: AppLang.strings.t(
          '仓库文件过多（tree truncated），请精简仓库后再试',
          'Too many files in repo (tree truncated); slim down the repo and retry',
        ),
      );
    }
    if (data['tree'] is! List) return const <RemoteTreeEntry>[];
    return (data['tree'] as List)
        .whereType<Map>()
        .map(
          (e) => RemoteTreeEntry(
            path: e['path']?.toString() ?? '',
            sha: e['sha']?.toString() ?? '',
            size: e['size'] is num ? (e['size'] as num).toInt() : 0,
            type: e['type']?.toString() ?? 'blob',
          ),
        )
        .where((e) => e.path.isNotEmpty)
        .toList();
  }

  @override
  Future<Uint8List> getBlobBytes(String sha) async {
    final data = await _req('GET', 'repos/$owner/$repo/git/blobs/$sha');
    if (data is! Map || data['content'] is! String) return Uint8List(0);
    return decodeBase64Bytes(data['content'] as String);
  }

  @override
  Future<String> getBlobText(String sha) async => utf8.decode(await getBlobBytes(sha));

  @override
  Future<({String text, String? sha})> getFileContent(String path, String branch) async {
    final enc = encodeRepoFilePath(path);
    final data = await _req('GET', 'repos/$owner/$repo/contents/$enc', query: {'ref': branch});
    if (data is! Map) {
      throw SyncError(
        code: 'not_found',
        message: AppLang.strings.t('文件不存在', 'File not found'),
      );
    }
    final sha = data['sha']?.toString();
    final rawContent = data['content'];
    if (rawContent is String && rawContent.trim().isNotEmpty) {
      return (text: decodeBase64Utf8(rawContent), sha: sha);
    }
    if (sha != null && sha.isNotEmpty) {
      return (text: await getBlobText(sha), sha: sha);
    }
    return (text: '', sha: sha);
  }

  Future<({String? sha})> _writeViaGitData(String path, Uint8List bytes, RemoteWriteOptions opts) async {
    final encBranch = Uri.encodeComponent(opts.branch);
    for (var attempt = 1; attempt <= kGitHubMaxRefAttempts; attempt++) {
      final refData = await _req('GET', 'repos/$owner/$repo/git/ref/heads/$encBranch');
      final parentSha = (refData is Map && refData['object'] is Map) ? refData['object']['sha']?.toString() ?? '' : '';
      if (parentSha.isEmpty) {
        throw SyncError(
          code: 'not_found',
          message: AppLang.strings.t('目标分支不存在', 'Target branch not found'),
        );
      }
      final commitData = await _req('GET', 'repos/$owner/$repo/git/commits/$parentSha');
      final baseTreeSha = (commitData is Map && commitData['tree'] is Map) ? commitData['tree']['sha']?.toString() ?? '' : '';

      final blobData = await _req(
        'POST',
        'repos/$owner/$repo/git/blobs',
        data: {'content': base64Encode(bytes), 'encoding': 'base64'},
      );
      final blobSha = (blobData is Map) ? blobData['sha']?.toString() ?? '' : '';

      final treeData = await _req(
        'POST',
        'repos/$owner/$repo/git/trees',
        data: {
          'base_tree': baseTreeSha,
          'tree': [
            {'path': path, 'mode': '100644', 'type': 'blob', 'sha': blobSha},
          ],
        },
      );
      final newTreeSha = (treeData is Map) ? treeData['sha']?.toString() ?? '' : '';

      final newCommit = await _req(
        'POST',
        'repos/$owner/$repo/git/commits',
        data: {
          'message': opts.message,
          'tree': newTreeSha,
          'parents': [parentSha],
        },
      );
      final commitSha = (newCommit is Map) ? newCommit['sha']?.toString() ?? '' : '';

      try {
        await _req(
          'PATCH',
          'repos/$owner/$repo/git/refs/heads/$encBranch',
          data: {'sha': commitSha, 'force': false},
        );
        return (sha: blobSha);
      } on SyncError catch (e) {
        if ((e.code == 'conflict' || e.status == 409 || e.status == 422) && attempt < kGitHubMaxRefAttempts) {
          continue;
        }
        rethrow;
      }
    }
    throw SyncError(
      code: 'conflict',
      status: 409,
      message: AppLang.strings.t('GitHub 大文件引用更新冲突', 'GitHub large-file reference update conflict'),
    );
  }

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) async {
    if (bytes.lengthInBytes > kGitHubMaxContentsBytes) {
      return _writeViaGitData(path, bytes, opts);
    }
    final enc = encodeRepoFilePath(path);
    final body = <String, dynamic>{
      'message': opts.message,
      'content': base64Encode(bytes),
      'branch': opts.branch,
      if (opts.sha != null && opts.sha!.isNotEmpty) 'sha': opts.sha,
    };
    final data = await _req('PUT', 'repos/$owner/$repo/contents/$enc', data: body);
    final newSha = (data is Map && data['content'] is Map) ? data['content']['sha']?.toString() : null;
    return (sha: newSha);
  }

  @override
  Future<({String? sha})> putFile(String path, String contentText, RemoteWriteOptions opts) {
    return putBytes(path, Uint8List.fromList(utf8.encode(contentText)), opts);
  }

  @override
  Future<void> deleteFile(
    String path, {
    required String branch,
    required String message,
    required String sha,
  }) async {
    final enc = encodeRepoFilePath(path);
    await _req(
      'DELETE',
      'repos/$owner/$repo/contents/$enc',
      data: {'message': message, 'sha': sha, 'branch': branch},
    );
  }

  /// 增量拉取提交及变更文件：列表接口不含 files，逐个提交查详情，按时间升序返回
  @override
  Future<List<RemoteCommitInfo>> getCommits(String? fromSha, String toSha) async {
    if (toSha.isEmpty || fromSha == toSha) return const <RemoteCommitInfo>[];
    final base = 'repos/$owner/$repo';
    final list = await _req(
      'GET',
      '$base/commits',
      query: {'sha': toSha, 'per_page': kMaxCommitDetails},
    );
    final raw = list is List ? list : const <dynamic>[];
    final window = selectCommitWindow(
      raw
          .whereType<Map>()
          .map((c) => (
                sha: c['sha']?.toString() ?? '',
                timestamp: parseCommitTimestamp(commitDateString(c['commit'])),
              ))
          .where((c) => c.sha.isNotEmpty)
          .toList(),
      fromSha,
    );
    final out = <RemoteCommitInfo>[];
    for (final c in window) {
      final detail = await _req('GET', '$base/commits/${c.sha}');
      final ts = parseCommitTimestamp(
        detail is Map ? commitDateString(detail['commit']) : null,
      );
      final files = detail is Map && detail['files'] is List
          ? (detail['files'] as List)
              .whereType<Map>()
              .map((f) => f['filename']?.toString() ?? '')
              .where((p) => p.isNotEmpty)
              .toList()
          : <String>[];
      out.add(RemoteCommitInfo(sha: c.sha, timestamp: ts > 0 ? ts : c.timestamp, files: files));
    }
    return out;
  }

  @override
  Future<Uint8List> downloadArchiveZip(String ref) async {
    try {
      final resp = await _dio.get<List<int>>(
        'repos/$owner/$repo/zipball/${Uri.encodeComponent(ref)}',
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          receiveTimeout: const Duration(seconds: 60),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/vnd.github+json, application/zip, */*',
          },
        ),
      );
      final raw = resp.data;
      if (raw == null || raw.isEmpty) return Uint8List(0);
      return raw is Uint8List ? raw : Uint8List.fromList(raw);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        final hdrs = <String, String>{};
        e.response?.headers.forEach((k, v) {
          if (v.isNotEmpty) hdrs[k.toLowerCase()] = v.first;
        });
        throw mapRemoteHttpError(
          SyncProvider.github,
          status,
          e.response?.data,
          e.message ?? 'HTTP $status',
          headers: hdrs,
        );
      }
      throw SyncError(
        code: 'network',
        message: AppLang.strings.t(
          '归档下载失败：${e.message ?? e.type.name}',
          'Archive download failed: ${e.message ?? e.type.name}',
        ),
      );
    }
  }
}
