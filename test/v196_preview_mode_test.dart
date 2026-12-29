import 'package:anchor_mobile/domain/task_content.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/sheets/note_editor_sheet.dart';
import 'package:anchor_mobile/ui/sheets/task_editor_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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

/// 可预置待办与随手记的内存存储
class _MemoryStorage extends LocalFileStorageAdapter {
  _MemoryStorage({required this.tasks, required this.notes});

  final List<Task> tasks;
  final List<Note> notes;

  @override
  Future<WorkspaceData> loadWorkspace() async => WorkspaceData(
        meta: const Meta(lastOpenDate: '2026-12-28'),
        tasks: tasks,
        projects: const <Project>[],
        notes: notes,
      );

  @override
  Future<SyncState> loadSyncState() async => const SyncState();

  @override
  Future<List<DocEntry>> loadDocsTree() async => const <DocEntry>[];

  @override
  Future<List<String>> loadPinnedDocs() async => const <String>[];
}

Task _task({
  String id = 't1',
  String title = '整理周报',
  String note = '',
}) =>
    Task(
      id: id,
      title: title,
      note: note,
      due: '2026-12-28',
      createdAt: 1766900000000,
      updatedAt: 1766900000000,
    );

Note _note({String id = 'n1', String text = '## 想法\n- 先看预览'}) => Note(
      id: id,
      text: text,
      tags: const <String>['灵感'],
      createdAt: 1766900000000,
      updatedAt: 1766900000000,
    );

/// 挂载一个能在测试里点击打开的入口，返回容器。
///
/// v1.9.6：待办/随手记详情已由底部抽屉改为全屏页面（`AnchorPageRoute`），
/// 页面组件自带 `AnchorPageScaffold`，因此这里直接作为 `MaterialApp.home` 挂载，
/// 不再需要用 `showModalBottomSheet` 包一层。
Future<ProviderContainer> _pumpSheetHost(
  WidgetTester tester, {
  required List<Task> tasks,
  required List<Note> notes,
  required Widget Function() sheetBuilder,
}) async {
  final container = ProviderContainer(overrides: [
    localStorageProvider.overrideWithValue(_MemoryStorage(tasks: tasks, notes: notes)),
    prefsStoreProvider.overrideWithValue(_FakePrefs()),
  ]);
  addTearDown(container.dispose);
  await container.read(workbenchProvider.notifier).init();

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.light),
        home: sheetBuilder(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

void main() {
  group('待办抽屉默认只读预览态（v1.9.6）', () {
    testWidgets('点击已有待办先出现详情预览：Markdown 正文可见，无编辑输入框', (tester) async {
      final task = _task(note: '## 本周要点\n- 完成 **预览态** 改造\n- [ ] 补测试');
      await _pumpSheetHost(
        tester,
        tasks: [task],
        notes: const [],
        sheetBuilder: () => TaskEditorSheet(initialTask: task),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // 标题切换为「待办详情」，正文被渲染出来
      expect(find.text('待办详情'), findsOneWidget);
      expect(find.textContaining('本周要点'), findsOneWidget, reason: 'Markdown 标题应被渲染');
      expect(find.textContaining('完成'), findsOneWidget);
      // 不再出现编辑态的文本输入框
      expect(find.byType(TextField), findsNothing, reason: '预览态不应出现任何输入框/软键盘');
      expect(find.text('保存'), findsNothing);
      // 右上角有编辑入口（v1.9.8 起纯铅笔图标，不再带文字）
      expect(find.byIcon(LucideIcons.pencil), findsOneWidget);
      expect(find.text('编辑'), findsNothing);
    });

    testWidgets('预览态点「编辑」才切到编辑表单，并出现保存按钮', (tester) async {
      final task = _task(note: '正文内容');
      await _pumpSheetHost(
        tester,
        tasks: [task],
        notes: const [],
        sheetBuilder: () => TaskEditorSheet(initialTask: task),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byIcon(LucideIcons.pencil));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('编辑待办'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('保存'), findsOneWidget);
    });

    testWidgets('新建待办直接进入编辑态', (tester) async {
      await _pumpSheetHost(
        tester,
        tasks: const [],
        notes: const [],
        sheetBuilder: () => const TaskEditorSheet(),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('新建待办'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('保存'), findsOneWidget);
      expect(find.byIcon(LucideIcons.pencil), findsNothing);
    });

    testWidgets('预览态不出现删除入口，进入编辑态后才出现', (tester) async {
      final task = _task(note: '正文');
      await _pumpSheetHost(
        tester,
        tasks: [task],
        notes: const [],
        sheetBuilder: () => TaskEditorSheet(initialTask: task),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // v1.9.8：删除入口收拢到编辑态（对齐 PWA TaskEditorDrawer：预览态只读不暴露破坏性操作）
      expect(find.byIcon(LucideIcons.trash2), findsNothing, reason: '预览态不应出现删除按钮');

      await tester.tap(find.byIcon(LucideIcons.pencil));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byIcon(LucideIcons.trash2), findsOneWidget, reason: '编辑态应出现删除按钮');
    });

    testWidgets('删除待办需二次确认，取消后不删除', (tester) async {
      final task = _task(note: '正文');
      final container = await _pumpSheetHost(
        tester,
        tasks: [task],
        notes: const [],
        sheetBuilder: () => TaskEditorSheet(initialTask: task),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // v1.9.8：删除按钮只在编辑态出现，先点铅笔进编辑态
      await tester.tap(find.byIcon(LucideIcons.pencil));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byIcon(LucideIcons.trash2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('删除这条待办？'), findsOneWidget, reason: '删除前应有二次确认');

      await tester.tap(find.text('取消'));
      await tester.pump(const Duration(milliseconds: 100));
      final live = container
          .read(workbenchProvider)
          .workspace
          .tasks
          .where((t) => t.deletedAt == null)
          .length;
      expect(live, 1, reason: '取消确认后待办不应被软删除');
    });

    testWidgets('编辑入口按钮为中立态（无强调色背景）', (tester) async {
      final task = _task(note: '正文');
      await _pumpSheetHost(
        tester,
        tasks: [task],
        notes: const [],
        sheetBuilder: () => TaskEditorSheet(initialTask: task),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // v1.9.8：编辑按钮对齐 PWA .m-iconbtn 中立态，不再用 accentSoft 底 / accent 图标
      final btn = tester.widget<AnchorSquareIconButton>(find.byType(AnchorSquareIconButton).last);
      expect(btn.backgroundColor, isNull, reason: '编辑按钮不应叠加强调色底');
      expect(btn.iconColor, isNull, reason: '编辑按钮图标应回落到 --text-2 中立态');
    });
  });

  group('随手记抽屉默认只读预览态（v1.9.6）', () {
    testWidgets('点击已有随手记先出现详情预览，无输入框', (tester) async {
      final note = _note();
      await _pumpSheetHost(
        tester,
        tasks: const [],
        notes: [note],
        sheetBuilder: () => NoteEditorSheet(initialNote: note),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('随手记详情'), findsOneWidget);
      expect(find.textContaining('想法'), findsOneWidget, reason: 'Markdown 正文应被渲染');
      expect(find.byType(TextField), findsNothing, reason: '预览态不应出现输入框');
      // 编辑入口为纯铅笔图标（v1.9.8），不再有文字
      expect(find.byIcon(LucideIcons.pencil), findsOneWidget);
      expect(find.text('编辑'), findsNothing);
      expect(find.text('保存'), findsNothing);
    });

    testWidgets('预览态点「编辑」才出现编辑表单与预览切换', (tester) async {
      final note = _note();
      await _pumpSheetHost(
        tester,
        tasks: const [],
        notes: [note],
        sheetBuilder: () => NoteEditorSheet(initialNote: note),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byIcon(LucideIcons.pencil));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('编辑随手记'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('保存'), findsOneWidget);
    });

    testWidgets('新建随手记直接进入编辑态', (tester) async {
      await _pumpSheetHost(
        tester,
        tasks: const [],
        notes: const [],
        sheetBuilder: () => const NoteEditorSheet(),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('新建随手记'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('保存'), findsOneWidget);
    });
  });

  group('待办卡片正文摘要（v1.9.6）', () {
    test('首行与标题重复时自动跳过，只返回剩余正文', () {
      expect(
        taskSecondaryPreview(title: '整理周报', note: '整理周报\n本周完成了 3 件事'),
        '本周完成了 3 件事',
      );
    });

    test('正文首行不是标题时整体作为摘要', () {
      expect(
        taskSecondaryPreview(title: '整理周报', note: '要点一\n要点二'),
        '要点一 · 要点二',
      );
    });

    test('去掉 Markdown 标记后输出纯文本', () {
      expect(
        taskSecondaryPreview(
          title: '标题',
          note: '标题\n## 小节\n- 完成 **重点** 与 `代码`\n- [ ] 待办项',
        ),
        '小节 · 完成 重点 与 代码 · 待办项',
      );
    });

    test('空正文返回空串', () {
      expect(taskSecondaryPreview(title: '标题', note: '   '), '');
    });
  });

  v198NamingTests();

}

/// v1.9.8：皮肤 / 强调色名称与 PWA `poeticThemes.ts` 逐字对齐（以 PWA 为准）
void v198NamingTests() {
  test('11 套皮肤中文名与 PWA 完全一致', () {
    final zh = kPoeticSkins.map((s) => s.zhName).toList();
    expect(zh, <String>[
      '海月潮生',
      '雨过天青',
      '茂林修竹',
      '云帆沧海',
      '红炉点雪',
      '方塘一鉴',
      '晴窗日暖',
      '秋水文章',
      '松烟点绛',
      '满船星河',
      '淡墨留白',
    ]);
  });

  test('5 个强调色中文名对齐 PWA ACCENTS 并保持顺序', () {
    expect(kAccentMetas.map((a) => a.id).toList(), <String>['brass', 'blue', 'chart', 'green', 'graphite']);
    expect(kAccentMetas.map((a) => a.zh).toList(), <String>['黄铜', '系统蓝', '海图蓝', '航标绿', '石墨']);
  });
}
