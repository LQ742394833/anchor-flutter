import 'package:anchor_mobile/domain/changelog.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/anchor_app.dart';
import 'package:anchor_mobile/ui/sheets/knowledge_planet_page.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// v1.9.5 回归测试用内存偏好存储
class _FakePrefs extends PrefsStore {
  UiPrefs ui = const UiPrefs();
  SyncConfig sync = const SyncConfig();

  @override
  Future<UiPrefs> loadUiPrefs() async => ui;

  @override
  Future<void> saveUiPrefs(UiPrefs next) async => ui = next;

  @override
  Future<void> saveRemindersEnabled(bool enabled) async =>
      ui = ui.copyWith(remindersEnabled: enabled);

  @override
  Future<SyncConfig> loadSyncConfig() async => sync;

  @override
  Future<void> saveSyncConfig(SyncConfig config) async => sync = config;
}

/// 延迟返回工作区数据的存储：用于验证「初始化未完成前先显示启动过渡页」
class _SlowStorage extends LocalFileStorageAdapter {
  _SlowStorage({this.delay = const Duration(milliseconds: 120)});

  final Duration delay;

  @override
  Future<WorkspaceData> loadWorkspace() async {
    await Future<void>.delayed(delay);
    return WorkspaceData(
      meta: const Meta(lastOpenDate: '2026-12-27'),
      tasks: const <Task>[],
      projects: const <Project>[],
      notes: const <Note>[],
    );
  }

  @override
  Future<SyncState> loadSyncState() async => const SyncState();

  @override
  Future<List<DocEntry>> loadDocsTree() async => const <DocEntry>[];

  @override
  Future<List<String>> loadPinnedDocs() async => const <String>[];
}

/// 可预置文档索引的存储（验证知识星球副标题「待扫描」计数）
class _MemoryDocsStorage extends LocalFileStorageAdapter {
  _MemoryDocsStorage({required this.docs});

  final List<DocEntry> docs;

  @override
  Future<WorkspaceData> loadWorkspace() async => WorkspaceData(
        meta: const Meta(lastOpenDate: '2026-12-27'),
        tasks: const <Task>[],
        projects: const <Project>[],
        notes: const <Note>[],
      );

  @override
  Future<SyncState> loadSyncState() async => const SyncState();

  @override
  Future<List<DocEntry>> loadDocsTree() async => docs;

  @override
  Future<List<String>> loadPinnedDocs() async => const <String>[];

  @override
  Future<CachedDoc?> loadCachedDoc(String relPath) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('更新说明展示（v1.9.5）', () {
    test('优先使用内置 changelog 的逐条变更，不展示 Release 下载链接', () {
      const notes = '- APK（国内镜像）：https://gitee.com/x/releases/a.apk\n'
          '- GitHub 直连：https://github.com/x/releases/a.apk\n'
          '- SHA-256：abc123';
      final items = updateHighlights('1.9.4', notes);
      expect(items, isNotEmpty);
      expect(items.first.type, isNotEmpty, reason: '内置 changelog 带类别标签');
      for (final it in items) {
        expect(it.text.contains('http'), isFalse);
        expect(it.text.contains('.apk'), isFalse);
        expect(it.text.contains('SHA-256'), isFalse);
      }
      expect(items.any((it) => it.text.contains('存储空间页对齐 PWA')), isTrue);
    });

    test('内置无该版本时回退 Release 正文并过滤链接 / APK / SHA-256 噪音', () {
      const notes = '## Changes\n'
          '- 修复星图空白问题\n'
          '* 新增横屏适配\n'
          '- APK（国内镜像）：https://gitee.com/a.apk\n'
          '- https://github.com/a.apk\n'
          '- SHA-256：deadbeef\n'
          '---\n'
          '1. 优化滚动体验';
      final items = updateHighlights('9.9.9', notes);
      expect(items.map((e) => e.text).toList(), ['修复星图空白问题', '新增横屏适配', '优化滚动体验']);
      expect(items.every((e) => e.type.isEmpty), isTrue, reason: '远端正文无类别，不硬贴标签');
    });
  });

  test('默认页签为待办（第一个 tab）', () {
    const prefs = UiPrefs();
    expect(prefs.activeTab, AnchorTab.tasks);
  });

  testWidgets('首次启动先显示过渡页，初始化完成后直接落到待办页签（v1.9.5）', (tester) async {
    final slow = _SlowStorage();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(slow),
          prefsStoreProvider.overrideWithValue(_FakePrefs()),
        ],
        child: const AnchorApp(),
      ),
    );
    // 初始化尚未完成：显示过渡页，不挂载底部页签
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('正在载入本地数据…'), findsOneWidget);
    expect(find.text('待办'), findsNothing, reason: '过渡页期间不应渲染底部 5 页签');

    // 等初始化完成：落到默认待办页签（不用 pumpAndSettle，壳层有常驻 ticker/定时器）
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('正在载入本地数据…'), findsNothing);
    expect(find.text('待办'), findsWidgets);
    expect(find.text('暂无匹配待办'), findsOneWidget, reason: '默认页签应为待办');
  });

  test('触感开关与提醒开关的触感行为（v1.9.5）', () async {
    final fakePrefs = _FakePrefs();
    final container = ProviderContainer(overrides: [
      localStorageProvider.overrideWithValue(_SlowStorage(delay: Duration.zero)),
      prefsStoreProvider.overrideWithValue(fakePrefs),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(workbenchProvider.notifier);
    await notifier.init();
    await Future<void>.delayed(Duration.zero);

    // 触感关闭 → 开启：设置页在 updateUiPrefs 之前用 allowedOverride 触发一次
    HapticTap.setEnabled(false);
    HapticTap.lastFeedback = null;
    await HapticTap.tap(allowedOverride: true);
    expect(HapticTap.lastFeedback, 'tap', reason: '开启触感时当前静态开关仍为关，需绕过');
    await notifier.updateUiPrefs((p) => p.copyWith(hapticsEnabled: true));

    // 触感关闭时普通调用不应触发
    HapticTap.setEnabled(false);
    HapticTap.lastFeedback = null;
    await HapticTap.tap();
    expect(HapticTap.lastFeedback, isNull);

    // 提醒开关：状态先落 + 立即 toast，不等权限 / 重排
    HapticTap.setEnabled(true);
    await notifier.toggleReminders(true);
    expect(container.read(workbenchProvider).uiPrefs.remindersEnabled, isTrue);
    expect(container.read(workbenchProvider).toast?.text, contains('提醒'));
    await notifier.toggleReminders(false);
    expect(container.read(workbenchProvider).uiPrefs.remindersEnabled, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  test('更新卡文案：releaseNotes 中的下载信息不会进入变更列表', () {
    const res = UpdateCheckResult(
      available: true,
      currentVersion: '1.9.4',
      latestVersion: '9.9.8',
      releaseNotes: '- APK（国内镜像）：https://gitee.com/x/y.apk\n- SHA-256：1234',
      downloadUrl: 'https://gitee.com/x/y.apk',
      htmlUrl: 'https://gitee.com/x/releases',
      source: 'gitee',
    );
    final items = updateHighlights(res.latestVersion, res.releaseNotes);
    expect(items, isEmpty, reason: '纯下载信息噪音应被全部过滤，而不是展示链接');
  });

  testWidgets('知识星球顶栏对齐 PWA：常驻搜索框 + 关闭 X + 副标题含待扫描计数（v1.9.5）', (tester) async {
    final fakePrefs = _FakePrefs();
    // 预置一篇 Markdown 文档（未缓存正文 → 1 篇待扫描）
    final storage = _MemoryDocsStorage(docs: const <DocEntry>[
      DocEntry(relPath: 'notes/a.md', name: 'a.md', isDir: false),
    ]);
    final container = ProviderContainer(overrides: [
      localStorageProvider.overrideWithValue(storage),
      prefsStoreProvider.overrideWithValue(fakePrefs),
    ]);
    addTearDown(container.dispose);
    await container.read(workbenchProvider.notifier).init();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const KnowledgePlanetPage(),
                    ),
                  ),
                  child: const Text('open-planet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-planet'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('知识星球'), findsOneWidget);
    expect(find.textContaining('1 篇待扫描'), findsOneWidget, reason: '副标题应显示未缓存 Markdown 篇数');
    expect(find.text('搜索飞跃定位…'), findsOneWidget, reason: '搜索框常驻顶栏，不再用独立搜索按钮展开');
    expect(find.byIcon(LucideIcons.x), findsWidgets);
    await tester.pump(const Duration(milliseconds: 50));
  });
}
