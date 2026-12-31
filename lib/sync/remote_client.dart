import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/sync/repo_path.dart';

class RemoteTreeEntry {
  const RemoteTreeEntry({
    required this.path,
    required this.sha,
    required this.size,
    required this.type, // 'blob' | 'tree'
  });

  final String path;
  final String sha;
  final int size;
  final String type;
}

class RemoteWriteOptions {
  const RemoteWriteOptions({
    required this.branch,
    required this.message,
    this.sha,
  });

  final String branch;
  final String message;
  final String? sha;
}

/// 单个提交的信息（用于还原文档最后真实修改时间，对齐 PC 本地文件 mtime）。
class RemoteCommitInfo {
  const RemoteCommitInfo({
    required this.sha,
    required this.timestamp,
    required this.files,
  });

  final String sha;
  /// 提交时间（Unix 毫秒，解析失败为 0）
  final int timestamp;
  /// 该提交变更的文件路径（仓库相对路径，如 docs/工作/日报.md）
  final List<String> files;
}

/// 单次同步最多回溯的提交详情数（控制增量拉取的请求量）
const int kMaxCommitDetails = 100;

/// 解析 ISO-8601 提交时间为毫秒时间戳，非法值返回 0
int parseCommitTimestamp(dynamic raw) {
  if (raw is! String || raw.trim().isEmpty) return 0;
  return DateTime.tryParse(raw.trim())?.millisecondsSinceEpoch ?? 0;
}

/// 从各家 commit 对象（Gitee / GitHub）中取作者或提交者的时间字符串
String? commitDateString(dynamic commit) {
  if (commit is! Map) return null;
  final author = commit['author'];
  if (author is Map && author['date'] is String) return author['date'] as String;
  final committer = commit['committer'];
  if (committer is Map && committer['date'] is String) return committer['date'] as String;
  return null;
}

/// 把按时间倒序的提交列表裁成「最近 kMaxCommitDetails 个、时间升序」，
/// 遇到 fromSha 立即停止（只取 (fromSha, toSha] 区间内的提交）。
List<({String sha, int timestamp})> selectCommitWindow(
  List<({String sha, int timestamp})> list,
  String? fromSha,
) {
  final window = <({String sha, int timestamp})>[];
  for (final item in list) {
    if (fromSha != null && item.sha == fromSha) break;
    window.add(item);
    if (window.length >= kMaxCommitDetails) break;
  }
  return window.reversed.toList();
}

abstract class RemoteClient {
  Future<({String name, String sha})> getBranch(String branch);
  Future<List<RemoteTreeEntry>> getTree(String sha);
  Future<String> getBlobText(String sha);
  Future<Uint8List> getBlobBytes(String sha);
  Future<({String text, String? sha})> getFileContent(String path, String branch);
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts);
  Future<({String? sha})> putFile(String path, String contentText, RemoteWriteOptions opts);
  Future<void> deleteFile(
    String path, {
    required String branch,
    required String message,
    required String sha,
  });
  /// 增量拉取 (fromSha, toSha] 区间的提交及变更文件，按提交时间升序返回
  Future<List<RemoteCommitInfo>> getCommits(String? fromSha, String toSha);

  /// 1 次 HTTP 请求下载指定分支/引用的完整仓库 ZIP 归档字节（跟随重定向），
  /// 供知识星球批量建图，避免逐篇拉取触发远端接口限流。
  Future<Uint8List> downloadArchiveZip(String ref);
}

/// Encodes each path segment individually while keeping `/` separators (Gitee / GitHub).
String encodeRepoFilePath(String path) {
  return path.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');
}

/// Strips whitespace/newlines before Base64 decoding (required across Gitee/GitHub/GitLab).
Uint8List decodeBase64Bytes(String rawBase64) {
  final cleaned = rawBase64.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) return Uint8List(0);
  return base64Decode(cleaned);
}

String decodeBase64Utf8(String rawBase64) => utf8.decode(decodeBase64Bytes(rawBase64));

String encodeUtf8Base64(String text) => base64Encode(utf8.encode(text));

String redactTokenInUrl(String url) {
  return url.replaceAllMapped(
    RegExp(r'([?&]access_token=)[^&]+', caseSensitive: false),
    (m) => '${m.group(1)}***',
  );
}

String _extractMessage(dynamic data, String fallback) {
  if (data is Map) {
    final msg = data['message'] ?? data['error'];
    if (msg is String && msg.trim().isNotEmpty) return msg.trim();
    // Gitee 校验类错误返回 `{"messages":["content is empty"]}`，取首条非空说明
    final list = data['messages'];
    if (list is List) {
      for (final item in list) {
        if (item is String && item.trim().isNotEmpty) return item.trim();
      }
    }
  }
  if (data is String && data.trim().isNotEmpty) {
    return data.trim().length > 200 ? data.trim().substring(0, 200) : data.trim();
  }
  return fallback;
}

SyncError mapRemoteHttpError(
  SyncProvider provider,
  int status,
  dynamic data,
  String fallback, {
  Map<String, String> headers = const <String, String>{},
}) {
  final label = syncProviderLabel(provider);
  final msg = _extractMessage(data, fallback);
  final s = AppLang.strings;

  final remaining = headers['x-ratelimit-remaining'];
  if (status == 403 && remaining == '0') {
    final reset = headers['x-ratelimit-reset'] ?? '';
    return SyncError(
      code: 'server',
      status: status,
      message: s.t(
        '$label 接口限流：配额已用尽，请稍后重试${reset.isNotEmpty ? '（重置 $reset）' : ''}',
        '$label rate limit: quota exhausted, try again later${reset.isNotEmpty ? ' (reset $reset)' : ''}',
      ),
    );
  }
  if (status == 429) {
    return SyncError(
      code: 'server',
      status: status,
      message: s.t('$label 接口限流：$msg', '$label rate limited: $msg'),
    );
  }
  if (status == 401 || status == 403) {
    return SyncError(
      code: 'auth',
      status: status,
      message: s.t('认证失败：$msg', 'Authentication failed: $msg'),
    );
  }
  if (status == 404) {
    return SyncError(
      code: 'not_found',
      status: status,
      message: s.t('资源不存在：$msg', 'Resource not found: $msg'),
    );
  }
  if (status == 409 || status == 422) {
    return SyncError(
      code: 'conflict',
      status: status,
      message: s.t('远端内容已变化：$msg', 'Remote content changed: $msg'),
    );
  }
  if (provider == SyncProvider.gitlab && status == 400) {
    final lower = msg.toLowerCase();
    if (lower.contains('already exists') ||
        lower.contains('changed') ||
        lower.contains('outdated') ||
        lower.contains('last_commit_id') ||
        lower.contains('has been modified') ||
        lower.contains('does not match')) {
      return SyncError(
        code: 'conflict',
        status: status,
        message: s.t('远端内容已变化：$msg', 'Remote content changed: $msg'),
      );
    }
  }
  if (status >= 500) {
    return SyncError(
      code: 'server',
      status: status,
      message: s.t('$label 服务异常：$msg', '$label server error: $msg'),
    );
  }
  return SyncError(
    code: 'unknown',
    status: status,
    message: s.t('$label 请求失败：$msg', '$label request failed: $msg'),
  );
}
