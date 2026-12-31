import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.9.8 回归：空目录需向远端写 `.keep` 占位（内容非空），清空正文推送改写为换行。
class _FakePrefs extends PrefsStore {
  UiPrefs ui = const UiPrefs();
  SyncConfig sync = const SyncConfig(
    provider: SyncProvider.gitee,
    repo: 'tester/anchor-data',
    branch: 'main',
    token: 'fake-token',
    autoPull: false,
    autoPush: false,
  );

  @override
  Future<UiPrefs> loadUiPrefs() async => ui;

  @override
  Future<void> saveUiPrefs(UiPrefs next) async => ui = next;

  @override
  Future<SyncConfig> loadSyncConfig() async => sync;

  @override
  Future<void> saveSyncConfig(SyncConfig config) async => sync = config;
}

class _MemoryStorage extends LocalFileStorageAdapter {
  WorkspaceData _ws = WorkspaceData(
    meta: const Meta(lastOpenDate: '2026-12-28'),
    tasks: const <Task>[],
    projects: const <Project>[],
    notes: const <Note>[],
  );
  SyncState _sync = const SyncState();
  List<DocEntry> _docs = const <DocEntry>[];
  List<String> _pinned = const <String>[];

  @override
  Future<WorkspaceData> loadWorkspace() async => _ws;

  @override
  Future<void> saveWorkspace(WorkspaceData data) async => _ws = data;

  @override
  Future<SyncState> loadSyncState() async => _sync;

  @override
  Future<void> saveSyncState(SyncState state) async => _sync = state;

  @override
  Future<List<DocEntry>> loadDocsTree() async => _docs;

  @override
  Future<void> saveDocsTree(List<DocEntry> entries) async => _docs = entries;

  @override
  Future<List<String>> loadPinnedDocs() async => _pinned;

  @override
  Future<void> savePinnedDocs(List<String> paths) async => _pinned = paths;

  @override
  Future<CachedDoc?> loadCachedDoc(String relPath) async => null;

  @override
  Future<void> saveCachedDoc(CachedDoc doc) async {}

}

/// 只记录远端写入的假客户端
class _FakeRemoteClient implements RemoteClient {
  final Map<String, String> written = <String, String>{};

  @override
  Future<({String name, String sha})> getBranch(String branch) async =>
      (name: branch, sha: 'head');

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async =>
      const <RemoteTreeEntry>[];

  @override
  Future<String> getBlobText(String sha) async => '';

  @override
  Future<Uint8List> getBlobBytes(String sha) async => Uint8List(0);

  @override
  Future<({String text, String? sha})> getFileContent(String path, String branch) async =>
      (text: '', sha: null);

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) async {
    written[path] = utf8.decode(bytes);
    return (sha: 'sha');
  }

  @override
  Future<({String? sha})> putFile(String path, String contentText, RemoteWriteOptions opts) async {
    written[path] = contentText;
    return (sha: 'sha');
  }

  @override
  Future<void> deleteFile(
    String path, {
    required String branch,
    required String message,
    required String sha,
  }) async {}

  @override
  Future<List<RemoteCommitInfo>> getCommits(String? fromSha, String toSha) async =>
      const <RemoteCommitInfo>[];

  @override
  Future<Uint8List> downloadArchiveZip(String ref) async => Uint8List(0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('v1.9.8 空内容占位', () {
    test('占位常量与 remoteDocContent', () {
      expect(kDocDirPlaceholderName, '.keep');
      expect(kDocDirPlaceholderContent, '\n');
      expect(remoteDocContent(''), '\n');
      expect(remoteDocContent('# 标题\n'), '# 标题\n');
    });

    test('buildFolderPlaceholderPaths 按层级由外到内排序', () {
      expect(
        buildFolderPlaceholderPaths(<String>['工作/项目A/子目录', '工作', '工作/项目A']),
        <String>[
          'docs/工作/.keep',
          'docs/工作/项目A/.keep',
          'docs/工作/项目A/子目录/.keep',
        ],
      );
    });

    test('createFolder 向远端写入非空 .keep 占位，目录进入本地索引', () async {
      final fakePrefs = _FakePrefs();
      final storage = _MemoryStorage();
      final client = _FakeRemoteClient();
      final container = ProviderContainer(overrides: [
        localStorageProvider.overrideWithValue(storage),
        prefsStoreProvider.overrideWithValue(fakePrefs),
        remoteClientProvider.overrideWithValue((_) => client),
      ]);
      addTearDown(container.dispose);
      await container.read(workbenchProvider.notifier).init();

      await container.read(workbenchProvider.notifier).createFolder('工作/项目A');

      // 两级目录都写占位文件，内容为换行而非空串（Gitee 拒绝空 content）
      expect(client.written['docs/工作/.keep'], '\n');
      expect(client.written['docs/工作/项目A/.keep'], '\n');
      final tree = container.read(workbenchProvider).docsTree;
      expect(tree.any((e) => e.isDir && e.relPath == '工作'), isTrue);
      expect(tree.any((e) => e.isDir && e.relPath == '工作/项目A'), isTrue);
    });

    test('mapRemoteHttpError 解析 Gitee messages 数组原因', () {
      final err = mapRemoteHttpError(
        SyncProvider.gitee,
        400,
        <String, dynamic>{
          'messages': <String>['content is empty'],
        },
        'HTTP 400',
      );
      expect(err.code, 'unknown');
      expect(err.message, contains('content is empty'));
    });
  });
}
