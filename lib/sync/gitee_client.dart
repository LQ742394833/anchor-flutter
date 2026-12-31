import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:dio/dio.dart';

class GiteeClient implements RemoteClient {
  GiteeClient({
    required this.owner,
    required this.repo,
    required this.token,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://gitee.com/api/v5/',
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                headers: const {'Accept': 'application/json'},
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
        queryParameters: <String, dynamic>{
          ...?query,
          'access_token': token,
        },
        options: Options(method: method),
      );
      return resp.data;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        throw mapRemoteHttpError(SyncProvider.gitee, status, e.response?.data, e.message ?? 'HTTP $status');
      }
      throw SyncError(
        code: 'network',
        message: AppLang.strings.t(
          '网络请求失败：${e.message ?? e.type.name} [${redactTokenInUrl(e.requestOptions.uri.toString())}]',
          'Network request failed: ${e.message ?? e.type.name} [${redactTokenInUrl(e.requestOptions.uri.toString())}]',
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
        message: AppLang.strings.t('Gitee 返回分支格式异常', 'Unexpected Gitee branch response'),
      );
    }
    final sha = (data['commit'] is Map ? data['commit']['sha'] : null)?.toString() ?? '';
    return (name: data['name']?.toString() ?? branch, sha: sha);
  }

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async {
    final data = await _req('GET', 'repos/$owner/$repo/git/trees/$sha', query: {'recursive': 1});
    if (data is! Map || data['tree'] is! List) return const <RemoteTreeEntry>[];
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
    final content = data['content'] is String ? decodeBase64Utf8(data['content'] as String) : '';
    return (text: content, sha: data['sha']?.toString());
  }

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) async {
    final enc = encodeRepoFilePath(path);
    final isUpdate = opts.sha != null && opts.sha!.isNotEmpty;
    final body = <String, dynamic>{
      'content': base64Encode(bytes),
      'message': opts.message,
      'branch': opts.branch,
      if (isUpdate) 'sha': opts.sha,
    };
    final data = await _req(isUpdate ? 'PUT' : 'POST', 'repos/$owner/$repo/contents/$enc', data: body);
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
      query: {'branch': branch, 'message': message, 'sha': sha},
    );
  }

  /// 增量拉取提交及变更文件：Gitee 列表接口不含 files，需逐个提交查详情。
  /// 遇到 fromSha 即停，最多回溯 kMaxCommitDetails 个提交，结果按时间升序排列。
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
        'repos/$owner/$repo/zipball',
        queryParameters: <String, dynamic>{
          'ref': ref,
          'access_token': token,
        },
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          receiveTimeout: const Duration(seconds: 60),
          headers: const {'Accept': 'application/zip, */*'},
        ),
      );
      final raw = resp.data;
      if (raw == null || raw.isEmpty) return Uint8List(0);
      return raw is Uint8List ? raw : Uint8List.fromList(raw);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        throw mapRemoteHttpError(
          SyncProvider.gitee,
          status,
          e.response?.data,
          e.message ?? 'HTTP $status',
        );
      }
      throw SyncError(
        code: 'network',
        message: AppLang.strings.t(
          '归档下载失败：${e.message ?? e.type.name} [${redactTokenInUrl(e.requestOptions.uri.toString())}]',
          'Archive download failed: ${e.message ?? e.type.name} [${redactTokenInUrl(e.requestOptions.uri.toString())}]',
        ),
      );
    }
  }
}
