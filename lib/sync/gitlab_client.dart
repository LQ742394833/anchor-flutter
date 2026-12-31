import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:dio/dio.dart';

const int kGitLabTreePageSize = 100;
const int kGitLabMaxTreePages = 1000;

class GitLabClient implements RemoteClient {
  GitLabClient({
    required this.owner,
    required this.repo,
    required this.token,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://gitlab.com/api/v4/',
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                headers: const {'Accept': 'application/json'},
              ),
            );

  final String owner;
  final String repo;
  final String token;
  final Dio _dio;

  String get _projectId => Uri.encodeComponent('$owner/$repo');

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
        throw mapRemoteHttpError(SyncProvider.gitlab, status, e.response?.data, e.message ?? 'HTTP $status');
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

  Future<({String? blobId, String? lastCommitId})> _getFileMeta(String path, String branch) async {
    final enc = Uri.encodeComponent(path);
    final data = await _req('GET', 'projects/$_projectId/repository/files/$enc', query: {'ref': branch});
    if (data is! Map) return (blobId: null, lastCommitId: null);
    return (
      blobId: data['blob_id']?.toString(),
      lastCommitId: data['last_commit_id']?.toString(),
    );
  }

  @override
  Future<({String name, String sha})> getBranch(String branch) async {
    final data = await _req(
      'GET',
      'projects/$_projectId/repository/branches/${Uri.encodeComponent(branch)}',
    );
    if (data is! Map) {
      throw SyncError(
        code: 'unknown',
        message: AppLang.strings.t('GitLab 返回分支格式异常', 'Unexpected GitLab branch response'),
      );
    }
    final sha = (data['commit'] is Map ? data['commit']['id'] : null)?.toString() ?? '';
    return (name: data['name']?.toString() ?? branch, sha: sha);
  }

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async {
    final out = <RemoteTreeEntry>[];
    for (var page = 1; page <= kGitLabMaxTreePages; page++) {
      final data = await _req(
        'GET',
        'projects/$_projectId/repository/tree',
        query: {
          'ref': sha,
          'recursive': true,
          'per_page': kGitLabTreePageSize,
          'page': page,
        },
      );
      if (data is! List) break;
      for (final item in data.whereType<Map>()) {
        final p = item['path']?.toString() ?? '';
        if (p.isEmpty) continue;
        out.add(
          RemoteTreeEntry(
            path: p,
            sha: item['id']?.toString() ?? '',
            size: item['size'] is num ? (item['size'] as num).toInt() : 0,
            type: item['type']?.toString() ?? 'blob',
          ),
        );
      }
      if (data.length < kGitLabTreePageSize) {
        return out;
      }
    }
    throw SyncError(
      code: 'server',
      message: AppLang.strings.t(
        'GitLab 仓库文件过多（超过分页上限）',
        'Too many files in GitLab repo (pagination limit exceeded)',
      ),
    );
  }

  @override
  Future<Uint8List> getBlobBytes(String sha) async {
    final data = await _req('GET', 'projects/$_projectId/repository/blobs/$sha');
    if (data is! Map || data['content'] is! String) return Uint8List(0);
    return decodeBase64Bytes(data['content'] as String);
  }

  @override
  Future<String> getBlobText(String sha) async => utf8.decode(await getBlobBytes(sha));

  @override
  Future<({String text, String? sha})> getFileContent(String path, String branch) async {
    final enc = Uri.encodeComponent(path);
    final data = await _req('GET', 'projects/$_projectId/repository/files/$enc', query: {'ref': branch});
    if (data is! Map) {
      throw SyncError(
        code: 'not_found',
        message: AppLang.strings.t('文件不存在', 'File not found'),
      );
    }
    final blobId = data['blob_id']?.toString();
    final content = data['content'];
    if (content is String && content.trim().isNotEmpty) {
      return (text: decodeBase64Utf8(content), sha: blobId);
    }
    if (blobId != null && blobId.isNotEmpty) {
      return (text: await getBlobText(blobId), sha: blobId);
    }
    return (text: '', sha: blobId);
  }

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) async {
    final enc = Uri.encodeComponent(path);
    final isUpdate = opts.sha != null && opts.sha!.isNotEmpty;
    String? lastCommitId;
    if (isUpdate) {
      final meta = await _getFileMeta(path, opts.branch);
      if (meta.blobId != null && meta.blobId != opts.sha) {
        throw SyncError(
          code: 'conflict',
          status: 409,
          message: AppLang.strings.t(
            '远端内容已变化（blob_id 不匹配）',
            'Remote content changed (blob_id mismatch)',
          ),
        );
      }
      lastCommitId = meta.lastCommitId;
    }

    await _req(
      isUpdate ? 'PUT' : 'POST',
      'projects/$_projectId/repository/files/$enc',
      data: <String, dynamic>{
        'branch': opts.branch,
        'content': base64Encode(bytes),
        'encoding': 'base64',
        'commit_message': opts.message,
        if (lastCommitId != null && lastCommitId.isNotEmpty) 'last_commit_id': lastCommitId,
      },
    );

    final after = await _getFileMeta(path, opts.branch);
    return (sha: after.blobId);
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
    final meta = await _getFileMeta(path, branch);
    if (meta.blobId != null && meta.blobId != sha) {
      throw SyncError(
          code: 'conflict',
          status: 409,
          message: AppLang.strings.t(
            '远端内容已变化（blob_id 不匹配）',
            'Remote content changed (blob_id mismatch)',
          ),
        );
    }
    final enc = Uri.encodeComponent(path);
    await _req(
      'DELETE',
      'projects/$_projectId/repository/files/$enc',
      data: <String, dynamic>{
        'branch': branch,
        'commit_message': message,
        if (meta.lastCommitId != null && meta.lastCommitId!.isNotEmpty) 'last_commit_id': meta.lastCommitId,
      },
    );
  }

  /// 增量拉取提交及变更文件：列表接口不含 diffs，逐个提交查 /diff（分页）。
  /// 删除的文件取 old_path，其余取 new_path，结果按时间升序返回。
  @override
  Future<List<RemoteCommitInfo>> getCommits(String? fromSha, String toSha) async {
    if (toSha.isEmpty || fromSha == toSha) return const <RemoteCommitInfo>[];
    final list = await _req(
      'GET',
      'projects/$_projectId/repository/commits',
      query: {'ref_name': toSha, 'per_page': kMaxCommitDetails},
    );
    final raw = list is List ? list : const <dynamic>[];
    final window = selectCommitWindow(
      raw
          .whereType<Map>()
          .map((c) => (
                sha: c['id']?.toString() ?? '',
                timestamp: parseCommitTimestamp(c['created_at'] ?? c['committed_at']),
              ))
          .where((c) => c.sha.isNotEmpty)
          .toList(),
      fromSha,
    );
    final out = <RemoteCommitInfo>[];
    for (final c in window) {
      final files = <String>[];
      for (var page = 1; page <= 10; page++) {
        final diffs = await _req(
          'GET',
          'projects/$_projectId/repository/commits/${c.sha}/diff',
          query: {'per_page': kGitLabTreePageSize, 'page': page},
        );
        final batch = diffs is List ? diffs.whereType<Map>().toList() : <Map>[];
        for (final d in batch) {
          final p = d['new_path']?.toString() ?? d['old_path']?.toString() ?? '';
          if (p.isNotEmpty) files.add(p);
        }
        if (batch.length < kGitLabTreePageSize) break;
      }
      out.add(RemoteCommitInfo(sha: c.sha, timestamp: c.timestamp, files: files));
    }
    return out;
  }

  @override
  Future<Uint8List> downloadArchiveZip(String ref) async {
    try {
      final resp = await _dio.get<List<int>>(
        'projects/$_projectId/repository/archive.zip',
        queryParameters: <String, dynamic>{'sha': ref},
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          receiveTimeout: const Duration(seconds: 60),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/zip, */*',
          },
        ),
      );
      final raw = resp.data;
      if (raw == null || raw.isEmpty) return Uint8List(0);
      return raw is Uint8List ? raw : Uint8List.fromList(raw);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        throw mapRemoteHttpError(
          SyncProvider.gitlab,
          status,
          e.response?.data,
          e.message ?? 'HTTP $status',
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
