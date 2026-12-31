import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/zip_extract.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/gitee_client.dart';
import 'package:anchor_mobile/sync/github_client.dart';
import 'package:anchor_mobile/sync/gitlab_client.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 构造真实标准 ZIP 字节（支持 STORE=0、DEFLATE=8、UTF-8 文件名与流式 Data Descriptor）。
Uint8List _buildTestZip(
  List<({String name, List<int> data, bool deflate, bool useDataDescriptor})> entries, {
  String comment = '',
}) {
  final out = BytesBuilder(copy: false);
  final cd = BytesBuilder(copy: false);

  void writeU16(BytesBuilder b, int v) {
    b.add(<int>[v & 0xFF, (v >> 8) & 0xFF]);
  }

  void writeU32(BytesBuilder b, int v) {
    b.add(<int>[
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);
  }

  for (final e in entries) {
    final nameBytes = utf8.encode(e.name);
    final payload = e.deflate ? ZLibEncoder(raw: true).convert(e.data) : e.data;
    final method = e.deflate ? 8 : 0;
    final flags = 0x0800 | (e.useDataDescriptor ? 0x0008 : 0);
    final localOffset = out.length;

    // Local File Header (30 bytes + name)
    writeU32(out, 0x04034b50);
    writeU16(out, 20); // version needed
    writeU16(out, flags);
    writeU16(out, method);
    writeU16(out, 0); // mod time
    writeU16(out, 0); // mod date
    writeU32(out, 0); // crc32 (not checked by extractor)
    writeU32(out, e.useDataDescriptor ? 0 : payload.length);
    writeU32(out, e.useDataDescriptor ? 0 : e.data.length);
    writeU16(out, nameBytes.length);
    writeU16(out, 0); // extra len
    out.add(nameBytes);
    out.add(payload);

    if (e.useDataDescriptor) {
      writeU32(out, 0x08074b50);
      writeU32(out, 0);
      writeU32(out, payload.length);
      writeU32(out, e.data.length);
    }

    // Central Directory Header (46 bytes + name)
    writeU32(cd, 0x02014b50);
    writeU16(cd, 20); // version made by
    writeU16(cd, 20); // version needed
    writeU16(cd, flags);
    writeU16(cd, method);
    writeU16(cd, 0);
    writeU16(cd, 0);
    writeU32(cd, 0);
    writeU32(cd, payload.length);
    writeU32(cd, e.data.length);
    writeU16(cd, nameBytes.length);
    writeU16(cd, 0); // extra len
    writeU16(cd, 0); // comment len
    writeU16(cd, 0); // disk start
    writeU16(cd, 0); // internal attrs
    writeU32(cd, 0); // external attrs
    writeU32(cd, localOffset);
    cd.add(nameBytes);
  }

  final cdOffset = out.length;
  final cdBytes = cd.toBytes();
  out.add(cdBytes);

  final commentBytes = utf8.encode(comment);
  // End of Central Directory (22 bytes + comment)
  writeU32(out, 0x06054b50);
  writeU16(out, 0);
  writeU16(out, 0);
  writeU16(out, entries.length);
  writeU16(out, entries.length);
  writeU32(out, cdBytes.length);
  writeU32(out, cdOffset);
  writeU16(out, commentBytes.length);
  out.add(commentBytes);

  return out.toBytes();
}

class _MockBytesAdapter implements HttpClientAdapter {
  _MockBytesAdapter(this.handler);

  final Uint8List Function(RequestOptions options) handler;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    final bytes = handler(options);
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/zip'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _GraphMemPrefs extends PrefsStore {
  _GraphMemPrefs(this._sync);
  UiPrefs _ui = const UiPrefs();
  SyncConfig _sync;

  @override
  Future<UiPrefs> loadUiPrefs() async => _ui;

  @override
  Future<void> saveUiPrefs(UiPrefs ui) async => _ui = ui;

  @override
  Future<SyncConfig> loadSyncConfig() async => _sync;

  @override
  Future<void> saveSyncConfig(SyncConfig config) async => _sync = config;
}

class _GraphMemStorage extends LocalFileStorageAdapter {
  _GraphMemStorage(this._docsTree);

  WorkspaceData _ws = WorkspaceData(
    meta: const Meta(lastOpenDate: '2026-12-31'),
    tasks: const <Task>[],
    projects: const <Project>[],
    notes: const <Note>[],
  );
  SyncState _sync = const SyncState();
  List<DocEntry> _docsTree;
  List<String> _pinned = const <String>[];
  final Map<String, CachedDoc> cachedDocs = <String, CachedDoc>{};

  @override
  Future<WorkspaceData> loadWorkspace() async => _ws;

  @override
  Future<void> saveWorkspace(WorkspaceData data) async => _ws = data;

  @override
  Future<SyncState> loadSyncState() async => _sync;

  @override
  Future<void> saveSyncState(SyncState state) async => _sync = state;

  @override
  Future<List<DocEntry>> loadDocsTree() async => _docsTree;

  @override
  Future<void> saveDocsTree(List<DocEntry> entries) async => _docsTree = entries;

  @override
  Future<List<String>> loadPinnedDocs() async => _pinned;

  @override
  Future<void> savePinnedDocs(List<String> paths) async => _pinned = paths;

  @override
  Future<CachedDoc?> loadCachedDoc(String relPath) async => cachedDocs[relPath];

  @override
  Future<void> saveCachedDoc(CachedDoc doc) async => cachedDocs[doc.relPath] = doc;
}

class _FakeArchiveRemoteClient implements RemoteClient {
  _FakeArchiveRemoteClient({
    required this.files,
    this.archiveBytes,
    this.throwOnArchive = false,
  });

  final Map<String, String> files;
  final Uint8List? archiveBytes;
  final bool throwOnArchive;

  int archiveCalls = 0;
  int getFileCalls = 0;

  @override
  Future<Uint8List> downloadArchiveZip(String ref) async {
    archiveCalls++;
    if (throwOnArchive) {
      throw const SyncError(code: 'server', status: 503, message: 'archive unavailable');
    }
    return archiveBytes ?? Uint8List(0);
  }

  @override
  Future<({String text, String? sha})> getFileContent(String path, String branch) async {
    getFileCalls++;
    final content = files[path];
    if (content == null) {
      throw const SyncError(code: 'not_found', status: 404, message: 'not found');
    }
    return (text: content, sha: 'sha_$getFileCalls');
  }

  @override
  Future<({String name, String sha})> getBranch(String branch) async =>
      (name: branch, sha: 'head');

  @override
  Future<List<RemoteTreeEntry>> getTree(String sha) async => const <RemoteTreeEntry>[];

  @override
  Future<String> getBlobText(String sha) async => '';

  @override
  Future<Uint8List> getBlobBytes(String sha) async => Uint8List(0);

  @override
  Future<({String? sha})> putBytes(String path, Uint8List bytes, RemoteWriteOptions opts) async =>
      (sha: 'sha');

  @override
  Future<({String? sha})> putFile(String path, String contentText, RemoteWriteOptions opts) async =>
      (sha: 'sha');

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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('zip_extract 纯 Dart ZIP 解压器', () {
    test('提取 STORE 与 DEFLATE 混合归档中的目标 Markdown 与 UTF-8 中文路径，过滤非目标文件', () {
      final zip = _buildTestZip(
        [
          (
            name: 'owner-anchor-main/docs/',
            data: const <int>[],
            deflate: false,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/docs/工作/2026-12月报.md',
            data: utf8.encode('\uFEFF# 月报\n关联 [[架构/总览.md]]'),
            deflate: true,
            useDataDescriptor: true,
          ),
          (
            name: 'owner-anchor-main/docs/架构/总览.md',
            data: utf8.encode('# 架构总览\n参见 [月报](../工作/2026-12月报.md)'),
            deflate: false,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/docs/未请求文档.md',
            data: utf8.encode('# 不在 wanted 集合中'),
            deflate: true,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/docs/附件/截图.png',
            data: <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A],
            deflate: false,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/docs/手册.pdf',
            data: utf8.encode('%PDF-1.7 binary'),
            deflate: false,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/README.md',
            data: utf8.encode('# 仓库根目录非 docs 文档'),
            deflate: false,
            useDataDescriptor: false,
          ),
          (
            name: 'owner-anchor-main/tasks.json',
            data: utf8.encode('{}'),
            deflate: false,
            useDataDescriptor: false,
          ),
        ],
        comment: 'anchor archive comment',
      );

      final extracted = extractDocsMarkdownFromZip(
        zip,
        const <String>{'工作/2026-12月报.md', '架构/总览.md', '附件/截图.png', '手册.pdf'},
      );

      expect(extracted.keys.toSet(), <String>{'工作/2026-12月报.md', '架构/总览.md'});
      expect(extracted['工作/2026-12月报.md'], '# 月报\n关联 [[架构/总览.md]]');
      expect(extracted['架构/总览.md'], '# 架构总览\n参见 [月报](../工作/2026-12月报.md)');
    });

    test('损坏或非法 ZIP 字节安全抛出 FormatException', () {
      expect(
        () => extractDocsMarkdownFromZip(Uint8List(0), const {'a.md'}),
        throwsFormatException,
      );
      expect(
        () => extractDocsMarkdownFromZip(
          Uint8List.fromList(utf8.encode('not a zip payload at all 1234567890')),
          const {'a.md'},
        ),
        throwsFormatException,
      );

      // 构造损坏的 DEFLATE 数据流
      final validZip = _buildTestZip([
        (
          name: 'repo-main/docs/broken.md',
          data: utf8.encode('hello world ' * 20),
          deflate: true,
          useDataDescriptor: false,
        ),
      ]);
      // 破坏本地数据载荷区
      final corrupted = Uint8List.fromList(validZip);
      final payloadIdx = 30 + utf8.encode('repo-main/docs/broken.md').length;
      corrupted[payloadIdx] ^= 0xFF;
      corrupted[payloadIdx + 1] ^= 0xAA;
      expect(
        () => extractDocsMarkdownFromZip(corrupted, const {'broken.md'}),
        throwsFormatException,
      );
    });
  });

  group('三家 RemoteClient.downloadArchiveZip 契约校验', () {
    test('Gitee / GitHub / GitLab 使用正确归档端点、参数与 Accept 头', () async {
      final sampleBytes = Uint8List.fromList(<int>[0x50, 0x4B, 0x05, 0x06]);

      // Gitee
      final giteeAdapter = _MockBytesAdapter((_) => sampleBytes);
      final gitee = GiteeClient(
        owner: 'u',
        repo: 'r',
        token: 'tok_g',
        dio: Dio(BaseOptions(baseUrl: 'https://gitee.com/api/v5/'))..httpClientAdapter = giteeAdapter,
      );
      final giteeBytes = await gitee.downloadArchiveZip('main');
      expect(giteeBytes, sampleBytes);
      expect(giteeAdapter.lastRequest!.path, 'repos/u/r/zipball');
      expect(giteeAdapter.lastRequest!.queryParameters['ref'], 'main');
      expect(giteeAdapter.lastRequest!.queryParameters['access_token'], 'tok_g');
      expect(giteeAdapter.lastRequest!.headers['Accept'], 'application/zip, */*');

      // GitHub
      final ghAdapter = _MockBytesAdapter((_) => sampleBytes);
      final github = GitHubClient(
        owner: 'u',
        repo: 'r',
        token: 'tok_gh',
        dio: Dio(BaseOptions(baseUrl: 'https://api.github.com/'))..httpClientAdapter = ghAdapter,
      );
      final ghBytes = await github.downloadArchiveZip('feat/v2');
      expect(ghBytes, sampleBytes);
      expect(ghAdapter.lastRequest!.path, 'repos/u/r/zipball/feat%2Fv2');
      expect(ghAdapter.lastRequest!.headers['Authorization'], 'Bearer tok_gh');

      // GitLab
      final glAdapter = _MockBytesAdapter((_) => sampleBytes);
      final gitlab = GitLabClient(
        owner: 'u',
        repo: 'r',
        token: 'tok_gl',
        dio: Dio(BaseOptions(baseUrl: 'https://gitlab.com/api/v4/'))..httpClientAdapter = glAdapter,
      );
      final glBytes = await gitlab.downloadArchiveZip('main');
      expect(glBytes, sampleBytes);
      expect(glAdapter.lastRequest!.path, 'projects/u%2Fr/repository/archive.zip');
      expect(glAdapter.lastRequest!.queryParameters['sha'], 'main');
      expect(glAdapter.lastRequest!.headers['Authorization'], 'Bearer tok_gl');
    });
  });

  group('WorkbenchNotifier.indexAllDocsForGraph ZIP 极速建图与优雅降级', () {
    test('未缓存 >= 8 篇时 1 次归档请求全部补全缓存与 linkIndex，并弹出极速建图提示', () async {
      final docPaths = List<String>.generate(10, (i) => '目录/文档_$i.md');
      final docsTree = docPaths
          .map((p) => DocEntry(relPath: p, name: p.split('/').last, isDir: false))
          .toList();
      final zipBytes = _buildTestZip([
        for (var i = 0; i < docPaths.length; i++)
          (
            name: 'anchor-data-main/docs/${docPaths[i]}',
            data: utf8.encode('# 文档 $i\n链接 [下一篇](文档_${(i + 1) % docPaths.length}.md)'),
            deflate: i.isEven,
            useDataDescriptor: i.isOdd,
          ),
      ]);

      final fakeClient = _FakeArchiveRemoteClient(
        files: const <String, String>{},
        archiveBytes: zipBytes,
      );
      final storage = _GraphMemStorage(docsTree);
      final prefs = _GraphMemPrefs(
        const SyncConfig(
          provider: SyncProvider.gitee,
          repo: 'owner/anchor-data',
          branch: 'main',
          token: 'secret',
          autoPull: false,
          autoPush: false,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          prefsStoreProvider.overrideWithValue(prefs),
          remoteClientProvider.overrideWithValue((_) => fakeClient),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(workbenchProvider.notifier);
      await notifier.init();

      var archiveNotified = 0;
      final contents = await notifier.indexAllDocsForGraph(
        onArchiveComplete: (n) => archiveNotified = n,
      );

      expect(fakeClient.archiveCalls, 1);
      expect(fakeClient.getFileCalls, 0);
      expect(archiveNotified, 10);
      expect(contents.length, 10);
      expect(storage.cachedDocs.length, 10);
      expect(container.read(workbenchProvider).syncState.linkIndex['目录/文档_0.md'], <String>['目录/文档_1.md']);
      expect(
        container.read(workbenchProvider).toast?.text,
        '归档极速建图完成，本次补全 10 篇文档航线',
      );
    });

    test('归档接口失败时自动无缝降级到温和节流逐篇扫描', () async {
      final docPaths = List<String>.generate(8, (i) => 'doc_$i.md');
      final docsTree = docPaths
          .map((p) => DocEntry(relPath: p, name: p, isDir: false))
          .toList();
      final remoteFiles = <String, String>{
        for (var i = 0; i < docPaths.length; i++)
          'docs/${docPaths[i]}': '# Doc $i\nSee [next](doc_${(i + 1) % docPaths.length}.md)',
      };

      final fakeClient = _FakeArchiveRemoteClient(
        files: remoteFiles,
        throwOnArchive: true,
      );
      final storage = _GraphMemStorage(docsTree);
      final prefs = _GraphMemPrefs(
        const SyncConfig(
          provider: SyncProvider.gitee,
          repo: 'owner/anchor-data',
          branch: 'main',
          token: 'secret',
          autoPull: false,
          autoPush: false,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          prefsStoreProvider.overrideWithValue(prefs),
          remoteClientProvider.overrideWithValue((_) => fakeClient),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(workbenchProvider.notifier);
      await notifier.init();

      final contents = await notifier.indexAllDocsForGraph();

      expect(fakeClient.archiveCalls, 1);
      expect(fakeClient.getFileCalls, 8);
      expect(contents.length, 8);
      expect(storage.cachedDocs.length, 8);
      expect(container.read(workbenchProvider).syncState.linkIndex['doc_0.md'], <String>['doc_1.md']);
    });
  });
}
