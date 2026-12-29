import 'dart:convert';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/sync/gitee_client.dart';
import 'package:anchor_mobile/sync/github_client.dart';
import 'package:anchor_mobile/sync/gitlab_client.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';

const List<String> kCoreShardFiles = <String>[
  'meta.json',
  'tasks.json',
  'projects.json',
  'notes.json',
];

const int kMaxPushAttempts = 3;

class SyncConfig {
  const SyncConfig({
    this.provider = SyncProvider.gitee,
    this.repo = '',
    this.branch = 'main',
    this.token = '',
    this.autoPull = true,
    this.autoPush = false,
  });

  final SyncProvider provider;
  final String repo;
  final String branch;
  final String token;
  final bool autoPull;
  final bool autoPush;

  bool get isConfigured => repo.trim().isNotEmpty && token.trim().isNotEmpty;
}

class CachedDoc {
  const CachedDoc({
    required this.relPath,
    required this.content,
    required this.updatedAt,
    this.sha,
    this.baseSha,
    this.dirty = false,
  });

  final String relPath;
  final String content;
  final int updatedAt;
  final String? sha;
  final String? baseSha;
  final bool dirty;
}

class PendingLinkCheck {
  const PendingLinkCheck({
    required this.relPath,
    required this.oldNorm,
    required this.newNorm,
    required this.isDir,
  });

  final String relPath;
  final String oldNorm;
  final String newNorm;
  final bool isDir;
}

class SyncState {
  const SyncState({
    this.lastSyncAt,
    this.lastSyncedShas = const <String, String>{},
    this.docsBaseShas = const <String, String>{},
    this.assetShas = const <String, String>{},
    this.docUpdatedAt = const <String, int>{},
    this.dirty = false,
    this.dirtyShards = const <String>[],
    this.dirtyDocs = const <String>[],
    this.pendingDeletes = const <String>[],
    this.linkIndex = const <String, List<String>>{},
    this.pendingLinkCheck = const <PendingLinkCheck>[],
    this.lastHeadSha,
  });

  final int? lastSyncAt;
  final Map<String, String> lastSyncedShas;
  final Map<String, String> docsBaseShas;
  final Map<String, String> assetShas;
  final Map<String, int> docUpdatedAt;
  final bool dirty;
  final List<String> dirtyShards;
  final List<String> dirtyDocs;
  final List<String> pendingDeletes;
  final Map<String, List<String>> linkIndex;
  final List<PendingLinkCheck> pendingLinkCheck;
  final String? lastHeadSha;
}

abstract class SyncStorageAdapter {
  Future<WorkspaceData> loadWorkspace();
  Future<void> saveWorkspace(WorkspaceData data);
  Future<SyncState> loadSyncState();
  Future<void> saveSyncState(SyncState state);
  Future<void> saveDocsTree(List<DocEntry> entries);
  Future<CachedDoc?> loadCachedDoc(String relPath);
  Future<void> saveCachedDoc(CachedDoc doc);
}

class SyncRunResult {
  const SyncRunResult({
    required this.pulled,
    required this.pushed,
    required this.conflicts,
    required this.durationMs,
    required this.headSha,
    required this.workspace,
    required this.syncState,
    required this.docsTree,
  });

  final List<String> pulled;
  final List<String> pushed;
  final List<String> conflicts;
  final int durationMs;
  final String headSha;
  final WorkspaceData workspace;
  final SyncState syncState;
  final List<DocEntry> docsTree;
}

RemoteClient createRemoteClient(SyncConfig config) {
  if (!config.isConfigured) {
    throw SyncError(
      code: 'config',
      message: AppLang.strings.t(
        '请先填写 ${syncProviderLabel(config.provider)} 仓库路径与私人令牌',
        'Enter the ${syncProviderLabel(config.provider)} repository path and access token first',
      ),
    );
  }
  final parsed = parseRepoPath(config.repo, provider: config.provider);
  return switch (config.provider) {
    SyncProvider.gitee => GiteeClient(owner: parsed.owner, repo: parsed.repo, token: config.token.trim()),
    SyncProvider.github => GitHubClient(owner: parsed.owner, repo: parsed.repo, token: config.token.trim()),
    SyncProvider.gitlab => GitLabClient(owner: parsed.owner, repo: parsed.repo, token: config.token.trim()),
  };
}

String formatSyncCommitMessage([DateTime? now]) {
  final d = now ?? DateTime.now();
  String p2(int n) => n.toString().padLeft(2, '0');
  return 'sync(anchor-mobile): ${d.year}-${p2(d.month)}-${p2(d.day)} ${p2(d.hour)}:${p2(d.minute)}';
}

List<DocEntry> buildDocsIndexFromTree(List<RemoteTreeEntry> tree) {
  final byPath = <String, DocEntry>{};
  for (final item in tree) {
    if (item.type != 'blob' || !item.path.startsWith('docs/')) continue;
    final rel = normalizeDocRelPath(item.path.substring('docs/'.length));
    if (rel.isEmpty) continue;

    // Ensure all parent directory nodes exist
    var parent = getParentRelPath(rel);
    while (parent.isNotEmpty) {
      byPath.putIfAbsent(
        parent,
        () => DocEntry(relPath: parent, name: getBaseName(parent), isDir: true),
      );
      parent = getParentRelPath(parent);
    }

    if (isManageableDocPath(rel)) {
      byPath[rel] = DocEntry(
        relPath: rel,
        name: getBaseName(rel),
        isDir: false,
        updatedAt: 0,
        size: item.size,
      );
    }
  }
  final list = byPath.values.toList()..sort((a, b) => a.relPath.compareTo(b.relPath));
  return list;
}

bool _shouldCreateMissing(String file, dynamic value, Set<String> dirtyShards) {
  if (file == 'meta.json') return dirtyShards.contains('meta.json');
  return value is List && value.isNotEmpty;
}

bool _isRetryableConflict(Object err) {
  if (err is SyncError) {
    return err.code == 'conflict' || err.status == 409 || err.status == 422;
  }
  return false;
}

/// Executes a full Pull -> Merge -> Push cycle with optimistic locking,
/// `stickies.json` zero-touch protection, dirty doc conflict copies, and pending delete cleanup.
Future<SyncRunResult> runSync({
  required SyncConfig config,
  required SyncStorageAdapter storage,
  RemoteClient? client,
  DateTime? now,
}) async {
  final sw = Stopwatch()..start();
  final effectiveClient = client ?? createRemoteClient(config);
  final branch = config.branch.trim().isEmpty ? 'main' : config.branch.trim();

  for (var attempt = 1; attempt <= kMaxPushAttempts; attempt++) {
    try {
      return await _attemptSync(
        client: effectiveClient,
        branch: branch,
        storage: storage,
        now: now ?? DateTime.now(),
        sw: sw,
      );
    } catch (err) {
      if (_isRetryableConflict(err) && attempt < kMaxPushAttempts) {
        continue;
      }
      rethrow;
    }
  }
  throw SyncError(
    code: 'conflict',
    status: 409,
    message: AppLang.strings.t('同步冲突重试次数已达上限', 'Sync conflict retries exhausted'),
  );
}

/// 从 (fromSha, toSha] 的提交历史还原「仓库路径 → 最后修改时间（毫秒）」。
/// PC 端用本地文件 mtime 统计复盘文档，移动端无法读 mtime，只能用每次变更的 commit 时间还原；
/// 提交按时间升序返回，后提交的覆盖先提交的。
Future<Map<String, int>> _loadCommitFileTimes(
  RemoteClient client,
  String? fromSha,
  String toSha,
) async {
  final times = <String, int>{};
  if (fromSha == null || fromSha.isEmpty || fromSha == toSha) return times;
  final commits = await client.getCommits(fromSha, toSha);
  for (final c in commits) {
    if (c.timestamp <= 0) continue;
    for (final p in c.files) {
      times[p] = c.timestamp;
    }
  }
  return times;
}

Future<SyncRunResult> _attemptSync({
  required RemoteClient client,
  required String branch,
  required SyncStorageAdapter storage,
  required DateTime now,
  required Stopwatch sw,
}) async {
  final nowMs = now.millisecondsSinceEpoch;
  final message = formatSyncCommitMessage(now);

  // 1. Fetch branch HEAD + recursive tree (single tree call)
  final branchInfo = await client.getBranch(branch);
  final tree = await client.getTree(branchInfo.sha);
  final treeByPath = <String, RemoteTreeEntry>{
    for (final e in tree)
      if (e.type == 'blob') e.path: e,
  };

  final prevState = await storage.loadSyncState();
  final localWs = await storage.loadWorkspace();
  final dirtyShardSet = prevState.dirtyShards.toSet();

  // 2. Incrementally download changed core shards (NEVER touch stickies.json)
  final pulled = <String>[];
  final downloadedRaw = <String, dynamic>{};
  for (final file in kCoreShardFiles) {
    final entry = treeByPath[file];
    if (entry == null) continue;
    if (prevState.lastSyncedShas[file] == entry.sha) continue;
    final text = await client.getBlobText(entry.sha);
    downloadedRaw[file] = jsonDecode(text);
    pulled.add(file);
  }

  // 3. Semantic LWW Merge
  final remoteWs = WorkspaceData(
    meta: downloadedRaw['meta.json'] is Map<String, dynamic>
        ? Meta.fromJson(downloadedRaw['meta.json'] as Map<String, dynamic>)
        : localWs.meta,
    tasks: downloadedRaw['tasks.json'] is List
        ? (downloadedRaw['tasks.json'] as List).whereType<Map<String, dynamic>>().map(Task.fromJson).toList()
        : localWs.tasks,
    projects: downloadedRaw['projects.json'] is List
        ? (downloadedRaw['projects.json'] as List).whereType<Map<String, dynamic>>().map(Project.fromJson).toList()
        : localWs.projects,
    notes: downloadedRaw['notes.json'] is List
        ? (downloadedRaw['notes.json'] as List).whereType<Map<String, dynamic>>().map(Note.fromJson).toList()
        : localWs.notes,
    stickies: const <StickyNote>[],
  );

  final mergedRaw = mergeWorkspaces(localWs, remoteWs, nowTs: nowMs);
  // Enforce zero-touch stickies rule on mobile
  final merged = WorkspaceData(
    meta: mergedRaw.meta,
    tasks: mergedRaw.tasks,
    projects: mergedRaw.projects,
    notes: mergedRaw.notes,
    stickies: localWs.stickies,
  );

  // 4. Push only shards that differ from remote
  final pushed = <String>[];
  final nextSyncedShas = Map<String, String>.from(prevState.lastSyncedShas);
  final mergedJsonByFile = <String, dynamic>{
    'meta.json': merged.meta.toJson(),
    'tasks.json': merged.tasks.map((t) => t.toJson()).toList(),
    'projects.json': merged.projects.map((p) => p.toJson()).toList(),
    'notes.json': merged.notes.map((n) => n.toJson()).toList(),
  };

  for (final file in kCoreShardFiles) {
    final remoteEntry = treeByPath[file];
    final mergedVal = mergedJsonByFile[file];
    bool needPush;
    if (remoteEntry == null) {
      needPush = _shouldCreateMissing(file, mergedVal, dirtyShardSet);
    } else if (downloadedRaw.containsKey(file)) {
      needPush = stableStringify(mergedVal) != stableStringify(downloadedRaw[file]);
    } else {
      needPush = dirtyShardSet.contains(file);
    }

    if (needPush) {
      final res = await client.putFile(
        file,
        serializeShard(mergedVal),
        RemoteWriteOptions(branch: branch, message: message, sha: remoteEntry?.sha),
      );
      pushed.add(file);
      if (res.sha != null && res.sha!.isNotEmpty) {
        nextSyncedShas[file] = res.sha!;
      } else {
        nextSyncedShas.remove(file);
      }
    } else if (remoteEntry != null) {
      nextSyncedShas[file] = remoteEntry.sha;
    }
  }

  // 5. Rebuild docs baseline & assetShas
  // 文档变更时间：优先用 Git 提交历史还原每篇文档的真实最后修改时间（对齐 PC 端本地文件 mtime），
  // 提交历史未覆盖到的文档退回统一 nowMs
  final commitFileTimes = await _loadCommitFileTimes(client, prevState.lastHeadSha, branchInfo.sha);
  final nextDocsTree = buildDocsIndexFromTree(tree);
  final nextDocsBaseShas = <String, String>{};
  final nextAssetShas = <String, String>{};
  final nextDocUpdatedAt = <String, int>{};

  for (final item in tree) {
    if (item.type != 'blob') continue;
    if (item.path.startsWith('attachments/')) {
      nextAssetShas[item.path] = item.sha;
      continue;
    }
    if (!item.path.startsWith('docs/')) continue;
    final rel = normalizeDocRelPath(item.path.substring('docs/'.length));
    if (rel.isEmpty) continue;
    if (isManageableDocPath(rel)) {
      nextDocsBaseShas[rel] = item.sha;
      final prevSha = prevState.docsBaseShas[rel];
      final prevTs = prevState.docUpdatedAt[rel];
      final commitTs = commitFileTimes[item.path];
      if (commitTs != null) {
        // 提交历史精确给出本轮增量内最后一次修改该文档的时间，权威于历史缓存与 nowMs
        nextDocUpdatedAt[rel] = commitTs;
      } else if (prevSha == item.sha && prevTs != null) {
        nextDocUpdatedAt[rel] = prevTs;
      } else if (prevSha != null && prevSha != item.sha) {
        nextDocUpdatedAt[rel] = nowMs;
      } else if (prevSha == null && prevState.docsBaseShas.isNotEmpty) {
        nextDocUpdatedAt[rel] = nowMs;
      } else if (prevTs != null) {
        nextDocUpdatedAt[rel] = prevTs;
      }
    } else {
      nextAssetShas[item.path] = item.sha;
    }
  }

  // 6. Sync dirty Markdown docs with conflict copy protection
  final conflicts = <String>[];
  final remainingDirtyDocs = <String>[];
  final uniqueDirtyDocs = prevState.dirtyDocs.map(normalizeDocRelPath).where((p) => p.isNotEmpty).toSet();

  for (final rel in uniqueDirtyDocs) {
    final cached = await storage.loadCachedDoc(rel);
    if (cached == null) continue;
    final remoteSha = nextDocsBaseShas[rel];
    try {
      if (remoteSha == null) {
        final w = await client.putFile(
          'docs/$rel',
          remoteDocContent(cached.content),
          RemoteWriteOptions(branch: branch, message: message, sha: null),
        );
        pushed.add('docs/$rel');
        if (w.sha != null) nextDocsBaseShas[rel] = w.sha!;
        await storage.saveCachedDoc(
          CachedDoc(relPath: rel, content: cached.content, updatedAt: nowMs, sha: w.sha, baseSha: w.sha, dirty: false),
        );
      } else if (cached.baseSha == remoteSha) {
        final w = await client.putFile(
          'docs/$rel',
          remoteDocContent(cached.content),
          RemoteWriteOptions(branch: branch, message: message, sha: remoteSha),
        );
        pushed.add('docs/$rel');
        if (w.sha != null) nextDocsBaseShas[rel] = w.sha!;
        await storage.saveCachedDoc(
          CachedDoc(relPath: rel, content: cached.content, updatedAt: nowMs, sha: w.sha, baseSha: w.sha, dirty: false),
        );
      } else {
        // Both sides modified: keep remote original, save local as `.conflict-YYYYMMDD-HHMMSS.md`
        final conflictRel = buildConflictCopyRelPath(
          rel,
          now: now,
          existingRelPaths: <String>[...nextDocsBaseShas.keys, ...conflicts],
        );
        final w = await client.putFile(
          'docs/$conflictRel',
          remoteDocContent(cached.content),
          RemoteWriteOptions(branch: branch, message: message, sha: null),
        );
        conflicts.add(conflictRel);
        pushed.add('docs/$conflictRel');
        if (w.sha != null) nextDocsBaseShas[conflictRel] = w.sha!;
        nextDocsTree.add(DocEntry(relPath: conflictRel, name: getBaseName(conflictRel), isDir: false));

        // Restore main doc cache from remote
        final remoteText = await client.getBlobText(remoteSha);
        await storage.saveCachedDoc(
          CachedDoc(relPath: rel, content: remoteText, updatedAt: nowMs, sha: remoteSha, baseSha: remoteSha, dirty: false),
        );
      }
    } catch (_) {
      remainingDirtyDocs.add(rel);
    }
  }

  // 6.5 Clean up pendingDeletes (strictly scoped inside docs/, never docs/meta.json)
  final stillPendingDeletes = <String>[];
  for (final rawPath in prevState.pendingDeletes) {
    final normPath = normalizeDocRelPath(rawPath);
    if (!normPath.startsWith('docs/') || normPath == 'docs/meta.json') continue;
    final entry = treeByPath[normPath];
    if (entry == null) continue;
    try {
      await client.deleteFile(normPath, branch: branch, message: message, sha: entry.sha);
      pushed.add('delete:$normPath');
    } catch (_) {
      stillPendingDeletes.add(normPath);
    }
  }

  // Filter linkIndex & pendingLinkCheck to docs still present in remote tree
  final nextLinkIndex = <String, List<String>>{
    for (final e in prevState.linkIndex.entries)
      if (nextDocsBaseShas.containsKey(e.key) && isMarkdownDocPath(e.key)) e.key: e.value,
  };
  final nextPendingLinks = prevState.pendingLinkCheck
      .where((p) => nextDocsBaseShas.containsKey(p.relPath) && isMarkdownDocPath(p.relPath))
      .toList();

  // 7. Persist state
  final nextState = SyncState(
    lastSyncAt: nowMs,
    lastSyncedShas: nextSyncedShas,
    docsBaseShas: nextDocsBaseShas,
    assetShas: nextAssetShas,
    docUpdatedAt: nextDocUpdatedAt,
    dirty: remainingDirtyDocs.isNotEmpty || stillPendingDeletes.isNotEmpty,
    dirtyShards: const <String>[],
    dirtyDocs: remainingDirtyDocs,
    pendingDeletes: stillPendingDeletes,
    linkIndex: nextLinkIndex,
    pendingLinkCheck: nextPendingLinks,
    lastHeadSha: branchInfo.sha,
  );

  await storage.saveDocsTree(nextDocsTree);
  await storage.saveWorkspace(merged);
  await storage.saveSyncState(nextState);

  sw.stop();
  return SyncRunResult(
    pulled: pulled,
    pushed: pushed,
    conflicts: conflicts,
    durationMs: sw.elapsedMilliseconds,
    headSha: branchInfo.sha,
    workspace: merged,
    syncState: nextState,
    docsTree: nextDocsTree,
  );
}
