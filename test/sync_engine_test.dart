import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRemoteClient implements RemoteClient {
  final Map<String, ({String content, String sha})> files = {};
  final List<String> writtenPaths = [];
  final List<String> deletedPaths = [];
  int failPutWith409Times = 0;
  int _seq = 1;
  /// 按时间升序的提交历史，用于验证 docUpdatedAt 还原
  final List<RemoteCommitInfo> commits = <RemoteCommitInfo>[];

  String _nextSha() => 'sha_${_seq++}';

  void seed(String path, String content, {String? sha}) {
    files[path] = (content: content, sha: sha ?? _nextSha());
  }

  @override
  Future<({String name, String sha})> getBranch(String branch) async =>
      (name: branch, sha: commits.isNotEmpty ? commits.last.sha : 'head_$_seq');

  @override
  Future<List<RemoteCommitInfo>> getCommits(String? fromSha, String toSha) async {
    if (fromSha == null || fromSha == toSha) return const <RemoteCommitInfo>[];
    final idx = commits.indexWhere((c) => c.sha == fromSha);
    return commits.skip(idx < 0 ? 0 : idx + 1).toList();
  }

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async {
    return files.entries
        .map((e) => RemoteTreeEntry(path: e.key, sha: e.value.sha, size: e.value.content.length, type: 'blob'))
        .toList();
  }

  @override
  Future<Uint8List> getBlobBytes(String sha) async {
    final hit = files.values.firstWhere((v) => v.sha == sha);
    return Uint8List.fromList(utf8.encode(hit.content));
  }

  @override
  Future<String> getBlobText(String sha) async => utf8.decode(await getBlobBytes(sha));

  @override
  Future<({String text, String? sha})> getFileContent(String path, String branch) async {
    final hit = files[path];
    if (hit == null) throw const SyncError(code: 'not_found', status: 404, message: 'not found');
    return (text: hit.content, sha: hit.sha);
  }

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) {
    return putFile(path, utf8.decode(bytes), opts);
  }

  @override
  Future<({String? sha})> putFile(String path, String contentText, RemoteWriteOptions opts) async {
    if (failPutWith409Times > 0) {
      failPutWith409Times--;
      throw const SyncError(code: 'conflict', status: 409, message: 'sha mismatch');
    }
    final newSha = _nextSha();
    files[path] = (content: contentText, sha: newSha);
    writtenPaths.add(path);
    return (sha: newSha);
  }

  @override
  Future<void> deleteFile(
    String path, {
    required String branch,
    required String message,
    required String sha,
  }) async {
    files.remove(path);
    deletedPaths.add(path);
  }

  @override
  Future<Uint8List> downloadArchiveZip(String ref) async => Uint8List(0);
}

class _MemoryStorage implements SyncStorageAdapter {
  WorkspaceData workspace = createEmptyWorkspace('2026-12-25');
  SyncState state = const SyncState();
  List<DocEntry> docsTree = const [];
  final Map<String, CachedDoc> docs = {};

  @override
  Future<WorkspaceData> loadWorkspace() async => workspace;

  @override
  Future<void> saveWorkspace(WorkspaceData data) async => workspace = data;

  @override
  Future<SyncState> loadSyncState() async => state;

  @override
  Future<void> saveSyncState(SyncState next) async => state = next;

  @override
  Future<void> saveDocsTree(List<DocEntry> entries) async => docsTree = entries;

  @override
  Future<CachedDoc?> loadCachedDoc(String relPath) async => docs[relPath];

  @override
  Future<void> saveCachedDoc(CachedDoc doc) async => docs[doc.relPath] = doc;
}

void main() {
  const cfg = SyncConfig(provider: SyncProvider.gitee, repo: 'u/anchor-data', branch: 'main', token: 'tok');

  test('Pull -> Merge -> Push syncs tasks and NEVER touches stickies.json', () async {
    final remote = _FakeRemoteClient();
    remote.seed(
      'tasks.json',
      serializeShard([
        Task(id: 't-pc', title: 'From PC', createdAt: 100, updatedAt: 500).toJson(),
      ]),
    );
    remote.seed('stickies.json', '[{"id":"s1","title":"PC Sticky"}]\n');

    final storage = _MemoryStorage();
    storage.workspace = WorkspaceData(
      meta: const Meta(lastOpenDate: '2026-12-25'),
      tasks: [Task(id: 't-mob', title: 'From Mobile', createdAt: 200, updatedAt: 600)],
      projects: const [],
      notes: const [],
    );

    final res = await runSync(config: cfg, storage: storage, client: remote, now: DateTime(2026, 12, 25, 10, 0));
    expect(res.pulled, contains('tasks.json'));
    expect(res.pushed, contains('tasks.json'));
    expect(res.workspace.tasks.map((t) => t.id).toSet(), {'t-pc', 't-mob'});
    // stickies.json must NEVER be written or touched
    expect(remote.writtenPaths, isNot(contains('stickies.json')));
    expect(remote.files['stickies.json']!.content, '[{"id":"s1","title":"PC Sticky"}]\n');
  });

  test('Retries cleanly on 409 conflict up to kMaxPushAttempts', () async {
    final remote = _FakeRemoteClient()..failPutWith409Times = 1;
    final storage = _MemoryStorage();
    storage.workspace = WorkspaceData(
      meta: const Meta(lastOpenDate: '2026-12-25'),
      tasks: [Task(id: 't1', title: 'Retry Task', createdAt: 100, updatedAt: 200)],
      projects: const [],
      notes: const [],
    );

    final res = await runSync(config: cfg, storage: storage, client: remote, now: DateTime(2026, 12, 25, 10, 0));
    expect(res.pushed, contains('tasks.json'));
    expect(remote.failPutWith409Times, 0);
  });

  test('Creates conflict copy when dirty Markdown doc diverged on remote and scopes pendingDeletes to docs/', () async {
    final remote = _FakeRemoteClient();
    remote.seed('docs/plan.md', '# Remote v2\n', sha: 'sha_remote_v2');
    remote.seed('docs/old.md', 'to delete', sha: 'sha_old');
    remote.seed('docs/meta.json', '{}', sha: 'sha_docs_meta');
    remote.seed('stickies.json', '[]', sha: 'sha_stickies');

    final storage = _MemoryStorage();
    storage.docs['plan.md'] = const CachedDoc(
      relPath: 'plan.md',
      content: '# Local v2\n',
      updatedAt: 1000,
      sha: 'sha_v1',
      baseSha: 'sha_v1',
      dirty: true,
    );
    storage.state = const SyncState(
      dirty: true,
      dirtyDocs: ['plan.md'],
      pendingDeletes: ['docs/old.md', 'docs/meta.json', 'stickies.json'],
    );

    final res = await runSync(
      config: cfg,
      storage: storage,
      client: remote,
      now: DateTime(2026, 12, 25, 9, 30, 5),
    );

    expect(res.conflicts, ['plan.conflict-20261225-093005.md']);
    expect(remote.files['docs/plan.conflict-20261225-093005.md']?.content, '# Local v2\n');
    expect(storage.docs['plan.md']?.content, '# Remote v2\n');
    expect(storage.docs['plan.md']?.dirty, isFalse);

    // Only docs/old.md deleted; docs/meta.json and stickies.json are strictly protected
    expect(remote.deletedPaths, ['docs/old.md']);
    expect(remote.files.containsKey('docs/meta.json'), isTrue);
    expect(remote.files.containsKey('stickies.json'), isTrue);
  });

  test('docUpdatedAt 从提交历史还原每篇文档的真实修改时间（对齐 PC mtime）', () async {
    final remote = _FakeRemoteClient();
    remote.seed('docs/a.md', '# A\n');
    remote.seed('docs/b.md', '# B\n');
    final tsA = DateTime(2026, 12, 25, 8, 15).millisecondsSinceEpoch;
    final tsB = DateTime(2026, 12, 25, 9, 5).millisecondsSinceEpoch;
    final tsC = DateTime(2026, 12, 25, 9, 20).millisecondsSinceEpoch;
    remote.commits.add(RemoteCommitInfo(sha: 'c1', timestamp: tsA, files: const <String>['docs/a.md']));

    final storage = _MemoryStorage();
    final first = await runSync(config: cfg, storage: storage, client: remote, now: DateTime(2026, 12, 25, 10, 0));
    expect(first.syncState.lastHeadSha, 'c1');
    // 首次同步无历史基线，不把全库文档都算作「更新」
    expect(first.syncState.docUpdatedAt, isEmpty);

    remote.seed('docs/b.md', '# B v2\n');
    remote.commits.add(RemoteCommitInfo(sha: 'c2', timestamp: tsB, files: const <String>['docs/b.md']));
    final second = await runSync(config: cfg, storage: storage, client: remote, now: DateTime(2026, 12, 25, 10, 5));
    expect(second.syncState.docUpdatedAt['a.md'], isNull);
    expect(second.syncState.docUpdatedAt['b.md'], tsB);

    remote.seed('docs/a.md', '# A v2\n');
    remote.commits.add(RemoteCommitInfo(sha: 'c3', timestamp: tsC, files: const <String>['docs/a.md']));
    final third = await runSync(config: cfg, storage: storage, client: remote, now: DateTime(2026, 12, 25, 10, 10));
    expect(third.syncState.docUpdatedAt['a.md'], tsC);
    expect(third.syncState.docUpdatedAt['b.md'], tsB);
  });
}
