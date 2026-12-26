import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/anchor_app.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/update_progress_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// v1.9.3 回归测试用内存偏好存储：只实现本测试用到的读写口子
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

/// v1.9.3 回归测试用内存工作区存储（空工作区即可让日程/复盘页渲染）
class _MemoryStorageAdapter extends LocalFileStorageAdapter {
  WorkspaceData _ws = WorkspaceData(
    meta: const Meta(lastOpenDate: '2026-12-26'),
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
  testWidgets('UpdateProgressDialog 渲染新版本信息与稍后可关闭', (tester) async {
    const res = UpdateCheckResult(
      available: true,
      currentVersion: '1.9.3',
      latestVersion: '1.9.4',
      releaseNotes: '- 修复问题\n- 新增能力',
      downloadUrl: 'https://example.com/anchor-v1.9.4.apk',
      htmlUrl: 'https://example.com/releases/v1.9.4',
      source: 'gitee',
    );
    final theme = buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.dark);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: ctx,
                    builder: (_) => const UpdateProgressDialog(update: res),
                  ),
                  child: const Text('open-dialog'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-dialog'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v1.9.4'), findsOneWidget);
    expect(find.text('当前版本 v1.9.3'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v1.9.4'), findsNothing);
  });

  testWidgets('日程/复盘嵌套 GridView 不再继承顶部 padding（v1.9.3 去空白）', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(_MemoryStorageAdapter()),
          prefsStoreProvider.overrideWithValue(_FakePrefsStore()),
        ],
        child: const AnchorApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // 切到日程页
    await tester.tap(find.text('日程').last);
    await tester.pump(const Duration(milliseconds: 300));
    final scheduleGrids = tester.widgetList<GridView>(find.byType(GridView)).toList();
    expect(scheduleGrids, isNotEmpty);
    for (final g in scheduleGrids) {
      expect(g.padding, EdgeInsets.zero, reason: '日程日历 GridView 必须显式 padding: EdgeInsets.zero');
      expect(g.primary, isFalse, reason: '嵌套 GridView 不能抢占 primary 滚动控制器');
    }

    // 切到复盘页
    await tester.tap(find.text('复盘').last);
    await tester.pump(const Duration(milliseconds: 300));
    final reviewGrids = tester.widgetList<GridView>(find.byType(GridView)).toList();
    expect(reviewGrids, isNotEmpty);
    for (final g in reviewGrids) {
      expect(g.padding, EdgeInsets.zero, reason: '热力图 GridView 必须显式 padding: EdgeInsets.zero');
      expect(g.primary, isFalse);
      final delegate = g.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 7, reason: '热力图一行 7 天');
    }
    // 默认折叠：最近 7 天，展开按钮仍显示完整区间 28 天
    expect(find.text('展开全部 28 天'), findsOneWidget);
  });
}
