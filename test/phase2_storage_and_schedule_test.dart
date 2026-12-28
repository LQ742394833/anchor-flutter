import 'dart:io';

import 'package:anchor_mobile/domain/schedule.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/anchor_app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePrefsStore extends PrefsStore {
  UiPrefs _ui = const UiPrefs();
  SyncConfig _sync = const SyncConfig();

  @override
  Future<UiPrefs> loadUiPrefs() async => _ui;

  @override
  Future<void> saveUiPrefs(UiPrefs ui) async => _ui = ui;

  @override
  Future<SyncConfig> loadSyncConfig() async => _sync;

  @override
  Future<void> saveSyncConfig(SyncConfig config) async => _sync = config;
}

class _MemoryStorageAdapter extends LocalFileStorageAdapter {
  WorkspaceData _ws = WorkspaceData(
    meta: const Meta(lastOpenDate: '2026-12-25'),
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
}

void main() {
  group('LocalFileStorageAdapter', () {
    late Directory tempDir;
    late LocalFileStorageAdapter adapter;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anchor_storage_test_');
      adapter = LocalFileStorageAdapter(baseDir: tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists workspace, syncState, docsTree, and cachedDoc', () async {
      final ws = WorkspaceData(
        meta: const Meta(lastOpenDate: '2026-12-25'),
        tasks: [
          Task(
            id: 't1',
            title: 'Test Task',
            due: '2026-12-25',
            createdAt: 1000,
            updatedAt: 2000,
          ),
        ],
        projects: [
          Project(
            id: 'p1',
            name: 'Anchor',
            color: 'green',
            createdAt: 1000,
            updatedAt: 1000,
          ),
        ],
        notes: [
          Note(
            id: 'n1',
            text: 'Quick idea',
            tags: ['dev'],
            createdAt: 1000,
            updatedAt: 1000,
          ),
        ],
      );

      await adapter.saveWorkspace(ws);
      final loaded = await adapter.loadWorkspace();
      expect(loaded.tasks.length, 1);
      expect(loaded.tasks.first.title, 'Test Task');
      expect(loaded.projects.first.name, 'Anchor');
      expect(loaded.notes.first.tags, ['dev']);

      await adapter.saveSyncState(const SyncState(
        lastSyncAt: 123456,
        dirty: true,
        dirtyShards: ['tasks.json'],
        lastHeadSha: 'abc123',
      ));
      final st = await adapter.loadSyncState();
      expect(st.lastSyncAt, 123456);
      expect(st.dirty, isTrue);
      expect(st.dirtyShards, ['tasks.json']);
      expect(st.lastHeadSha, 'abc123');

      await adapter.saveCachedDoc(const CachedDoc(
        relPath: 'notes/demo.md',
        content: '# Demo',
        updatedAt: 999,
        sha: 'sha1',
        dirty: true,
      ));
      final doc = await adapter.loadCachedDoc('notes/demo.md');
      expect(doc?.content, '# Demo');
      expect(doc?.dirty, isTrue);

      await adapter.clearAllData();
      final afterClear = await adapter.loadWorkspace();
      expect(afterClear.tasks, isEmpty);
    });
  });

  group('schedule domain', () {
    test('multi-day span intersects intermediate days and builds trimmed month grid', () {
      // 2026-12 从周二开始，6 周网格的末周（1/3-1/9）整周落在下月，应被裁掉 → 5 周 35 天
      final month = buildMonthGridDates('2026-12-25');
      expect(month.length, 35);
      expect(month.length % 7, 0);
      expect(month.first, '2026-11-29');
      expect(month.last, '2027-01-02');
      expect(month.any((d) => d.startsWith('2026-12')), isTrue);
      // 月历每周至少有一天落在本月（不再出现整周相邻月份的空白行）
      for (var w = 0; w < month.length ~/ 7; w++) {
        final slice = month.sublist(w * 7, w * 7 + 7);
        expect(slice.any((d) => d.startsWith('2026-12')), isTrue, reason: '第 ${w + 1} 周');
      }
      // 2026-02 从周日开始且共 28 天 → 恰好 4 周
      expect(buildMonthGridDates('2026-02-14').length, 28);
      final week = buildWeekDates('2026-12-25');
      expect(week.length, 7);
      expect(week.contains('2026-12-25'), isTrue);

      final multi = Task(
        id: 'm1',
        title: 'Sprint',
        startDate: '2026-12-24',
        due: '2026-12-26',
        createdAt: 1,
        updatedAt: 1,
      );
      final unsched = Task(
        id: 'u1',
        title: 'Backlog',
        createdAt: 1,
        updatedAt: 1,
      );

      expect(tasksForDate([multi, unsched], '2026-12-25').map((t) => t.id), ['m1']);
      expect(unscheduledTasks([multi, unsched]).map((t) => t.id), ['u1']);

      // 日历格子计数（v1.9.7 状态点）：跨天覆盖中间日、完成/未完成分别计数
      final doneOne = Task(
        id: 'd1',
        title: 'Done',
        due: '2026-12-25',
        done: true,
        createdAt: 1,
        updatedAt: 1,
      );
      final pendingOne = Task(
        id: 'p1',
        title: 'Pending',
        due: '2026-12-25',
        createdAt: 1,
        updatedAt: 1,
      );
      final counts = countTasksByDates(
        [multi, doneOne, pendingOne],
        ['2026-12-24', '2026-12-25', '2026-12-26'],
      );
      // 24 日只有跨天任务（未完成）→ 红点；25 日含跨天+完成+未完成 → 红点；26 日仅跨天（未完成）
      expect(counts['2026-12-24'], (total: 1, done: 0));
      expect(counts['2026-12-25'], (total: 3, done: 1));
      expect(counts['2026-12-26'], (total: 1, done: 0));
    });
  });

  testWidgets('AnchorApp renders 5-tab shell and switches tabs', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(_MemoryStorageAdapter()),
          prefsStoreProvider.overrideWithValue(_FakePrefsStore()),
        ],
        child: const AnchorApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // All 5 tabs visible in bottom bar
    expect(find.text('待办'), findsWidgets);
    expect(find.text('日程'), findsWidgets);
    expect(find.text('知识库'), findsWidgets);
    expect(find.text('随手记'), findsWidgets);
    expect(find.text('复盘'), findsWidgets);

    // Switch to Tasks tab
    await tester.tap(find.text('待办').last);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('暂无匹配待办'), findsOneWidget);
  });
}
