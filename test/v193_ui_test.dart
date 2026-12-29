import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/anchor_app.dart';
import 'package:anchor_mobile/ui/sheets/settings_sheet.dart';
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
  testWidgets('关于锚点页（v1.9.4）：检测新版本红点 + 当前版本介绍 + 无历史版本 + 暂不更新不写忽略', (tester) async {
    const res = UpdateCheckResult(
      available: true,
      currentVersion: '1.9.4',
      latestVersion: '1.9.5',
      releaseNotes: '- 修复问题\n- 新增能力',
      downloadUrl: 'https://example.com/anchor-v1.9.5.apk',
      htmlUrl: 'https://example.com/releases/v1.9.5',
      source: 'gitee',
    );
    final fakePrefs = _FakePrefsStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(_MemoryStorageAdapter()),
          prefsStoreProvider.overrideWithValue(fakePrefs),
        ],
        child: MaterialApp(
          home: const SettingsSheet(openAbout: true, initialUpdate: res),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 检测新版本行 + 红点 + 更新卡按钮
    expect(find.text('检测新版本'), findsOneWidget);
    expect(find.text('发现 v1.9.5'), findsOneWidget);
    expect(find.text('发现新版本 v1.9.5'), findsOneWidget);
    expect(find.text('暂不更新'), findsOneWidget);
    expect(find.text('下载并安装'), findsOneWidget);
    // 当前版本介绍：当前版本号 + 本版 changelog 标题
    // v1.9.5 起更新卡条目更长，「当前版本」区域需要滚动到可见后再断言（列表懒构建）
    await tester.scrollUntilVisible(
      find.text('当前版本'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('当前版本'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsWidgets);
    // 历史版本入口与分区标签已移除（changelog 正文里出现「历史版本」字样不算）
    expect(find.text('历史版本'), findsNothing);
    expect(find.textContaining('更多 · 历史版本'), findsNothing);

    // 点「暂不更新」只折叠更新卡，不写忽略版本
    // v1.9.8：changelog 条目变多后页面整体更高，「暂不更新」可能被顶出视口，先滚回可见再点
    await tester.scrollUntilVisible(
      find.text('暂不更新'),
      -220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂不更新'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v1.9.5'), findsNothing);
    // 折叠后列表变短，把视口滚回顶部再断言「检测新版本」行（列表懒构建，顶行可能已被回收）
    await tester.scrollUntilVisible(
      find.text('检测新版本'),
      -220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('检测新版本'), findsOneWidget);
    expect(fakePrefs._ui.ignoredUpdateVersion, isEmpty);
  });

  testWidgets('设置页子页按系统返回键回到设置主列表，而不是退出（v1.9.4）', (tester) async {
    final fakePrefs = _FakePrefsStore();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(_MemoryStorageAdapter()),
          prefsStoreProvider.overrideWithValue(fakePrefs),
        ],
        child: MaterialApp(
          navigatorKey: key,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).push<void>(
                    MaterialPageRoute<void>(builder: (_) => const SettingsSheet()),
                  ),
                  child: const Text('open-settings'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-settings'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);

    // 进入「存储空间」子页
    await tester.tap(find.text('存储空间'));
    await tester.pumpAndSettle();
    expect(find.text('缓存总占用'), findsOneWidget);

    // 触发系统返回：应回到设置主列表（页面标题变为「设置」），而不是退出设置页
    final popped = await key.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(popped, isTrue, reason: '返回键在子页应先被页面消费（回到设置主列表）');
    expect(find.text('设置'), findsOneWidget, reason: '子页返回键应回到设置主列表，而非直接退出到知识库');
    expect(find.text('缓存总占用'), findsNothing);
    expect(find.text('存储空间'), findsOneWidget);

    // 主列表再按返回：退出设置页
    await key.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('open-settings'), findsOneWidget);
  });

  testWidgets('界面语言：点选即切换并回到设置主列表（v1.9.6 全屏二级页）', (tester) async {
    final fakePrefs = _FakePrefsStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(_MemoryStorageAdapter()),
          prefsStoreProvider.overrideWithValue(fakePrefs),
        ],
        child: const MaterialApp(home: SettingsSheet()),
      ),
    );
    await tester.pumpAndSettle();

    // 点击「界面语言」：进入设置页内的语言二级页（不再弹底部面板）
    await tester.tap(find.text('界面语言'));
    await tester.pumpAndSettle();
    expect(find.text('选择界面显示语言'), findsOneWidget);
    expect(fakePrefs._ui.lang, 'zh', reason: '进入语言页不应改变当前语言');

    // 选 English：立即写入偏好并回到设置主列表
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(fakePrefs._ui.lang, 'en');
    expect(find.text('选择界面显示语言'), findsNothing);
    // 回到设置主列表后标题已是英文（说明英文界面真正生效，而不是只写偏好）
    expect(find.text('Settings'), findsOneWidget, reason: '选完语言应回到设置主列表且界面切到英文');
    expect(find.text('Appearance'), findsOneWidget, reason: '设置主列表文案应随语言切换为英文');
  });

  testWidgets('日程页去掉「排入新任务」按钮，改为右下角 + 号 FAB（v1.9.4）', (tester) async {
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
    await tester.tap(find.text('日程').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('排入新任务'), findsNothing);
    expect(find.byType(FloatingActionButton), findsWidgets);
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
