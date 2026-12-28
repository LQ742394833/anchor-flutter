import 'package:anchor_mobile/l10n/app_lang.dart';

enum SyncProvider { gitee, github, gitlab }

SyncProvider normalizeProvider(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'github' => SyncProvider.github,
    'gitlab' => SyncProvider.gitlab,
    _ => SyncProvider.gitee,
  };
}

String syncProviderLabel(SyncProvider provider) {
  return switch (provider) {
    SyncProvider.gitee => 'Gitee',
    SyncProvider.github => 'GitHub',
    SyncProvider.gitlab => 'GitLab',
  };
}

class SyncError implements Exception {
  const SyncError({
    required this.code,
    required this.message,
    this.status = 0,
  });

  /// 'config' | 'auth' | 'not_found' | 'conflict' | 'network' | 'server' | 'unknown'
  final String code;
  final String message;
  final int status;

  @override
  String toString() => 'SyncError($code, HTTP $status): $message';
}

const Map<SyncProvider, String> _kProviderHost = <SyncProvider, String>{
  SyncProvider.gitee: 'gitee.com',
  SyncProvider.github: 'github.com',
  SyncProvider.gitlab: 'gitlab.com',
};

final RegExp _segRe = RegExp(r'^[A-Za-z0-9._-]+$');

/// Normalizes a repo path by stripping only the matching provider's host prefix and `.git` suffix.
String normalizeRepoPath(String input, {SyncProvider provider = SyncProvider.gitee}) {
  var s = input.trim();
  final qIdx = s.indexOf('?');
  if (qIdx >= 0) s = s.substring(0, qIdx);
  final hIdx = s.indexOf('#');
  if (hIdx >= 0) s = s.substring(0, hIdx);

  final host = _kProviderHost[provider]!;
  final escapedHost = RegExp.escape(host);
  s = s.replaceFirst(RegExp('^https?://(?:www\\.)?$escapedHost/', caseSensitive: false), '');
  s = s.replaceFirst(RegExp('^git@$escapedHost:', caseSensitive: false), '');
  s = s.replaceFirst(RegExp(r'\.git$', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'^/+|/+$'), '');
  return s;
}

({String owner, String repo}) parseRepoPath(String repo, {SyncProvider provider = SyncProvider.gitee}) {
  final norm = normalizeRepoPath(repo, provider: provider);
  final label = syncProviderLabel(provider);
  if (norm.isEmpty || RegExp(r'\s').hasMatch(norm)) {
    throw SyncError(
      code: 'config',
      message: AppLang.strings.t('请先填写 $label 仓库路径', 'Enter the $label repository path first'),
    );
  }
  final parts = norm.split('/').where((p) => p.isNotEmpty).toList();
  final validCount = provider == SyncProvider.gitlab ? parts.length >= 2 : parts.length == 2;
  if (!validCount || parts.any((p) => !_segRe.hasMatch(p))) {
    final example = provider == SyncProvider.gitlab ? 'group/sub/repo' : 'owner/repo';
    throw SyncError(
      code: 'config',
      message: AppLang.strings.t(
        '仓库路径格式应为 $example（可直接粘贴 $label 仓库地址，不要填源码仓库）',
        'Repository path should look like $example (paste the $label data repo URL, not the source repo)',
      ),
    );
  }
  final repoName = parts.last;
  final owner = parts.sublist(0, parts.length - 1).join('/');
  return (owner: owner, repo: repoName);
}
