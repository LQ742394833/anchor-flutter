import 'package:anchor_mobile/domain/changelog.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/sheets/search_sheet.dart';
import 'package:anchor_mobile/ui/sheets/settings_sheet.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// v1.9.6 回归测试用内存偏好存储
class _FakePrefs extends PrefsStore {
  UiPrefs ui = const UiPrefs();
  SyncConfig sync = const SyncConfig();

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
  @override
  Future<WorkspaceData> loadWorkspace() async => const WorkspaceData(
        meta: Meta(lastOpenDate: '2026-12-28'),
        tasks: <Task>[],
        projects: <Project>[],
        notes: <Note>[],
      );

  @override
  Future<SyncState> loadSyncState() async => const SyncState();

  @override
  Future<List<DocEntry>> loadDocsTree() async => const <DocEntry>[];

  @override
  Future<List<String>> loadPinnedDocs() async => const <String>[];
}

/// 挂载一个带入口按钮的宿主页，用于验证全屏页面路由
Future<void> _pumpHost(
  WidgetTester tester, {
  required void Function(BuildContext ctx) onOpen,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              onPressed: () => onOpen(ctx),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('全屏页面转场（v1.9.6）', () {
    test('AnchorPageRoute 的时长与曲线对齐 PWA：进入 340ms、退出 300ms', () {
      final route = AnchorPageRoute<void>(builder: (_) => const SizedBox.shrink());
      expect(route.transitionDuration, const Duration(milliseconds: 340));
      expect(route.reverseTransitionDuration, const Duration(milliseconds: 300));
      expect(route.barrierDismissible, isFalse);
    });

    testWidgets('showAnchorPage 推入全屏页，系统返回键返回上一页', (tester) async {
      await _pumpHost(
        tester,
        onOpen: (ctx) => showAnchorPage<void>(
          context: ctx,
          builder: (_) => const Scaffold(body: Center(child: Text('second-page'))),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('second-page'), findsOneWidget);

      // 系统返回：全屏页应被弹出，回到宿主页
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('second-page'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('AnchorInputPage 关闭按钮返回 null，确认按钮返回输入内容', (tester) async {
      String? confirmed = 'unset';
      await _pumpHost(
        tester,
        onOpen: (ctx) async {
          confirmed = await showAnchorInputPage(
            context: ctx,
            strings: const AnchorStrings('zh'),
            title: '新建文档',
            hintText: '文件路径',
            confirmLabel: '创建',
          );
        },
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('新建文档'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  notes/a.md ');
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
      expect(confirmed, 'notes/a.md');

      // 关闭路径：返回 null
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(confirmed, isNull);
    });

    testWidgets('内容型页面（待办详情 / 搜索）已不再使用底部抽屉', (tester) async {
      final container = ProviderContainer(overrides: [
        localStorageProvider.overrideWithValue(_MemoryStorage()),
        prefsStoreProvider.overrideWithValue(_FakePrefs()),
      ]);
      addTearDown(container.dispose);
      await container.read(workbenchProvider.notifier).init();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.light),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showAnchorPage<void>(
                      context: ctx,
                      builder: (_) => const TaskEditorSheet(),
                    ),
                    child: const Text('open-task'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-task'));
      await tester.pumpAndSettle();
      // 全屏页：占据整屏（含 Scaffold 底色），且不是 ModalBottomSheet 的圆角容器
      expect(find.byType(TaskEditorSheet), findsOneWidget);
      expect(find.byType(AnchorPageScaffold), findsWidgets);
      expect(find.text('新建待办'), findsOneWidget);
    });
  });

  group('全量英文化（v1.9.6）', () {
    test('AnchorStrings 关键键在英文下不再含中文', () {
      final en = AnchorStrings('en');
      final zh = AnchorStrings('zh');
      final samples = <String>[
        en.tabTasks,
        en.tabSchedule,
        en.tabKnowledge,
        en.tabNotes,
        en.tabReview,
        en.newTask,
        en.taskDetail,
        en.noteDetail,
        en.syncTitle,
        en.settings,
        en.setLanguage,
      ];
      for (final s in samples) {
        expect(RegExp(r'[\u4e00-\u9fff]').hasMatch(s), isFalse, reason: '英文文案不应含中文：$s');
      }
      expect(zh.tabTasks, '待办');
    });

    test('更新日志每个版本与条目都有英文，且英文不含中文', () {
      final zhRe = RegExp(r'[\u4e00-\u9fff]');
      for (final e in kChangelog) {
        expect(e.titleEn, isNotEmpty, reason: '${e.version} 缺英文标题');
        expect(zhRe.hasMatch(e.titleEn), isFalse, reason: '${e.version} 英文标题含中文：${e.titleEn}');
        for (final it in e.items) {
          expect(it.textEn, isNotEmpty, reason: '${e.version} 缺英文条目：${it.text}');
          expect(zhRe.hasMatch(it.textEn), isFalse, reason: '${e.version} 英文条目含中文：${it.textEn}');
        }
        expect(e.titleFor('en'), e.titleEn);
        expect(e.titleFor('zh'), e.title);
      }
      for (final it in kChangelog.first.items) {
        expect(it.textFor('en'), it.textEn);
        expect(it.textFor('zh'), it.text);
      }
    });

    test('更新日志类别标签带英文', () {
      expect(changelogTypeLabel('feat', 'en'), 'New');
      expect(changelogTypeLabel('fix', 'en'), 'Fix');
      expect(changelogTypeLabel('opt', 'en'), 'Opt');
      expect(changelogTypeLabel('feat', 'zh'), '新增');
    });

    testWidgets('切换语言后设置页与搜索页整体切到英文', (tester) async {
      final fakePrefs = _FakePrefs();
      final container = ProviderContainer(overrides: [
        localStorageProvider.overrideWithValue(_MemoryStorage()),
        prefsStoreProvider.overrideWithValue(fakePrefs),
      ]);
      addTearDown(container.dispose);
      await container.read(workbenchProvider.notifier).init();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.light),
            home: const SettingsSheet(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsOneWidget);

      // 进入语言二级页 → 选 English
      await tester.tap(find.text('界面语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      // 设置页主列表整体英文化
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Interface language'), findsNothing, reason: '英文键名应为 Language');
      expect(find.text('Language'), findsOneWidget);

      // 搜索页：全屏页 + 英文文案
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.light),
            home: const SearchSheet(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recent Searches'), findsNothing, reason: '无最近搜索时不显示分组');
      expect(find.textContaining('Type keywords to search across Anchor'), findsOneWidget);
    });
  });
}
