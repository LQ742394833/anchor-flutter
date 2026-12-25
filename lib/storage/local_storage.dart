import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:path_provider/path_provider.dart';

/// File-backed [SyncStorageAdapter] storing workspace shards, sync state,
/// cached Markdown documents, pinned docs, and binary blobs (PDF/images)
/// inside the app's private support directory.
class LocalFileStorageAdapter implements SyncStorageAdapter {
  LocalFileStorageAdapter({Directory? baseDir}) : _overrideDir = baseDir;

  final Directory? _overrideDir;
  Directory? _resolvedDir;

  Future<Directory> _root() async {
    if (_resolvedDir != null) return _resolvedDir!;
    final base = _overrideDir ?? await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}anchor_mobile_data');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDir = dir;
    return dir;
  }

  Future<File> _file(String name) async {
    final dir = await _root();
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<File> _docFile(String relPath) async {
    final dir = await _root();
    final sub = Directory('${dir.path}${Platform.pathSeparator}docs');
    if (!await sub.exists()) await sub.create(recursive: true);
    final key = base64Url.encode(utf8.encode(relPath));
    return File('${sub.path}${Platform.pathSeparator}$key.json');
  }

  Future<File> _blobFile(String relPath) async {
    final dir = await _root();
    final sub = Directory('${dir.path}${Platform.pathSeparator}blobs');
    if (!await sub.exists()) await sub.create(recursive: true);
    final key = base64Url.encode(utf8.encode(relPath));
    return File('${sub.path}${Platform.pathSeparator}$key.bin');
  }

  Future<void> _atomicWriteString(File file, String content) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  @override
  Future<WorkspaceData> loadWorkspace() async {
    try {
      final f = await _file('workspace.json');
      if (!await f.exists()) return createEmptyWorkspace();
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) {
        return normalizeWorkspace(WorkspaceData.fromJson(raw));
      }
    } catch (_) {}
    return createEmptyWorkspace();
  }

  @override
  Future<void> saveWorkspace(WorkspaceData data) async {
    final f = await _file('workspace.json');
    await _atomicWriteString(f, jsonEncode(data.toJson()));
  }

  @override
  Future<SyncState> loadSyncState() async {
    try {
      final f = await _file('sync_state.json');
      if (!await f.exists()) return const SyncState();
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) {
        return _syncStateFromJson(raw);
      }
    } catch (_) {}
    return const SyncState();
  }

  @override
  Future<void> saveSyncState(SyncState state) async {
    final f = await _file('sync_state.json');
    await _atomicWriteString(f, jsonEncode(_syncStateToJson(state)));
  }

  Future<List<DocEntry>> loadDocsTree() async {
    try {
      final f = await _file('docs_tree.json');
      if (!await f.exists()) return const <DocEntry>[];
      final raw = jsonDecode(await f.readAsString());
      if (raw is List) {
        return raw.whereType<Map<String, dynamic>>().map(DocEntry.fromJson).toList();
      }
    } catch (_) {}
    return const <DocEntry>[];
  }

  @override
  Future<void> saveDocsTree(List<DocEntry> entries) async {
    final f = await _file('docs_tree.json');
    await _atomicWriteString(
      f,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<String>> loadPinnedDocs() async {
    try {
      final f = await _file('pinned_docs.json');
      if (!await f.exists()) return const <String>[];
      final raw = jsonDecode(await f.readAsString());
      if (raw is List) return raw.whereType<String>().toList();
    } catch (_) {}
    return const <String>[];
  }

  Future<void> savePinnedDocs(List<String> paths) async {
    final f = await _file('pinned_docs.json');
    await _atomicWriteString(f, jsonEncode(paths));
  }

  @override
  Future<CachedDoc?> loadCachedDoc(String relPath) async {
    try {
      final f = await _docFile(relPath);
      if (!await f.exists()) return null;
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) {
        return CachedDoc(
          relPath: raw['relPath']?.toString() ?? relPath,
          content: raw['content']?.toString() ?? '',
          updatedAt: raw['updatedAt'] is num ? (raw['updatedAt'] as num).toInt() : 0,
          sha: raw['sha'] is String ? raw['sha'] as String : null,
          baseSha: raw['baseSha'] is String ? raw['baseSha'] as String : null,
          dirty: raw['dirty'] == true,
        );
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<void> saveCachedDoc(CachedDoc doc) async {
    final f = await _docFile(doc.relPath);
    await _atomicWriteString(
      f,
      jsonEncode(<String, dynamic>{
        'relPath': doc.relPath,
        'content': doc.content,
        'updatedAt': doc.updatedAt,
        'sha': doc.sha,
        'baseSha': doc.baseSha,
        'dirty': doc.dirty,
      }),
    );
  }

  Future<Uint8List?> loadCachedBlob(String relPath) async {
    try {
      final f = await _blobFile(relPath);
      if (!await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedBlob(String relPath, Uint8List bytes) async {
    final f = await _blobFile(relPath);
    await f.writeAsBytes(bytes, flush: true);
  }

  Future<void> clearAllData() async {
    final dir = await _root();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _resolvedDir = null;
  }

  /// Returns byte/file statistics for cached Markdown docs and binary blobs.
  Future<({int docsCount, int docsBytes, int blobsCount, int blobsBytes})> getCacheStats() async {
    final dir = await _root();
    var docsCount = 0;
    var docsBytes = 0;
    var blobsCount = 0;
    var blobsBytes = 0;

    final docsDir = Directory('${dir.path}${Platform.pathSeparator}docs');
    if (await docsDir.exists()) {
      await for (final entity in docsDir.list()) {
        if (entity is File) {
          docsCount++;
          docsBytes += await entity.length();
        }
      }
    }
    final blobsDir = Directory('${dir.path}${Platform.pathSeparator}blobs');
    if (await blobsDir.exists()) {
      await for (final entity in blobsDir.list()) {
        if (entity is File) {
          blobsCount++;
          blobsBytes += await entity.length();
        }
      }
    }
    return (
      docsCount: docsCount,
      docsBytes: docsBytes,
      blobsCount: blobsCount,
      blobsBytes: blobsBytes,
    );
  }

  /// Clears cached Markdown docs that are NOT dirty (preserving unsynced edits).
  Future<int> clearCleanDocCache() async {
    final dir = await _root();
    final docsDir = Directory('${dir.path}${Platform.pathSeparator}docs');
    if (!await docsDir.exists()) return 0;
    var removed = 0;
    await for (final entity in docsDir.list()) {
      if (entity is File) {
        try {
          final raw = jsonDecode(await entity.readAsString());
          if (raw is Map && raw['dirty'] == true) continue;
        } catch (_) {}
        await entity.delete();
        removed++;
      }
    }
    return removed;
  }

  /// Clears cached binary blobs (PDFs / images).
  Future<int> clearBlobCache() async {
    final dir = await _root();
    final blobsDir = Directory('${dir.path}${Platform.pathSeparator}blobs');
    if (!await blobsDir.exists()) return 0;
    var removed = 0;
    await for (final entity in blobsDir.list()) {
      if (entity is File) {
        await entity.delete();
        removed++;
      }
    }
    return removed;
  }
}

Map<String, dynamic> _syncStateToJson(SyncState s) => <String, dynamic>{
      'lastSyncAt': s.lastSyncAt,
      'lastSyncedShas': s.lastSyncedShas,
      'docsBaseShas': s.docsBaseShas,
      'assetShas': s.assetShas,
      'docUpdatedAt': s.docUpdatedAt,
      'dirty': s.dirty,
      'dirtyShards': s.dirtyShards,
      'dirtyDocs': s.dirtyDocs,
      'pendingDeletes': s.pendingDeletes,
      'linkIndex': s.linkIndex,
      'pendingLinkCheck': s.pendingLinkCheck
          .map((p) => <String, dynamic>{
                'relPath': p.relPath,
                'oldNorm': p.oldNorm,
                'newNorm': p.newNorm,
                'isDir': p.isDir,
              })
          .toList(),
      'lastHeadSha': s.lastHeadSha,
    };

SyncState _syncStateFromJson(Map<String, dynamic> j) {
  Map<String, String> strMap(dynamic raw) {
    if (raw is! Map) return const <String, String>{};
    return raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
  }

  Map<String, int> intMap(dynamic raw) {
    if (raw is! Map) return const <String, int>{};
    final out = <String, int>{};
    for (final e in raw.entries) {
      if (e.value is num) out[e.key.toString()] = (e.value as num).toInt();
    }
    return out;
  }

  List<String> strList(dynamic raw) =>
      raw is List ? raw.whereType<String>().toList() : const <String>[];

  final linkIndex = <String, List<String>>{};
  if (j['linkIndex'] is Map) {
    for (final e in (j['linkIndex'] as Map).entries) {
      linkIndex[e.key.toString()] = strList(e.value);
    }
  }

  final pendingChecks = <PendingLinkCheck>[];
  if (j['pendingLinkCheck'] is List) {
    for (final item in j['pendingLinkCheck'] as List) {
      if (item is Map) {
        pendingChecks.add(PendingLinkCheck(
          relPath: item['relPath']?.toString() ?? '',
          oldNorm: item['oldNorm']?.toString() ?? '',
          newNorm: item['newNorm']?.toString() ?? '',
          isDir: item['isDir'] == true,
        ));
      }
    }
  }

  return SyncState(
    lastSyncAt: j['lastSyncAt'] is num ? (j['lastSyncAt'] as num).toInt() : null,
    lastSyncedShas: strMap(j['lastSyncedShas']),
    docsBaseShas: strMap(j['docsBaseShas']),
    assetShas: strMap(j['assetShas']),
    docUpdatedAt: intMap(j['docUpdatedAt']),
    dirty: j['dirty'] == true,
    dirtyShards: strList(j['dirtyShards']),
    dirtyDocs: strList(j['dirtyDocs']),
    pendingDeletes: strList(j['pendingDeletes']),
    linkIndex: linkIndex,
    pendingLinkCheck: pendingChecks,
    lastHeadSha: j['lastHeadSha'] is String ? j['lastHeadSha'] as String : null,
  );
}
