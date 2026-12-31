import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/task_content.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/sheets/note_editor_sheet.dart';
import 'package:anchor_mobile/ui/tabs/schedule_tab.dart';
import 'package:anchor_mobile/ui/tabs/tasks_tab.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:anchor_mobile/ui/widgets/swipeable_task_row.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemPrefs extends PrefsStore {
  _MemPrefs([this._ui = const UiPrefs()]);
  UiPrefs _ui;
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

class _MemStorage extends LocalFileStorageAdapter {
  _MemStorage(this._ws);
  WorkspaceData _ws;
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
  group('1. taskSecondaryPreview 智能去重副文本', () {
    test('完全重合、大小写不敏感、截断前缀均返回空串', () {
      expect(
        taskSecondaryPreview(title: '完善移动端手势体验', note: '完善移动端手势体验'),
        '',
      );
      expect(
        taskSecondaryPreview(title: 'Fix Login Bug', note: 'fix login bug'),
        '',
      );
      expect(
        taskSecondaryPreview(title: '排查接口超时问题并补充监控', note: '排查接口超时问题'),
        '',
      );
    });

    test('剥离完整标题 + 常见分隔符（· / : / ： / - / |），仅保留元信息', () {
      expect(
        taskSecondaryPreview(
          title: '整理月度复盘',
          note: '整理月度复盘 · 来源：我的日报/2026-12.md · 12.29',
        ),
        '来源：我的日报/2026-12.md · 12.29',
      );
      expect(
        taskSecondaryPreview(
          title: '同步需求文档',
          note: '同步需求文档：请在下班前发出',
        ),
        '请在下班前发出',
      );
      expect(
        taskSecondaryPreview(
          title: 'Release v1.12',
          note: 'release v1.12 | QA passed',
        ),
        'QA passed',
      );
      expect(
        taskSecondaryPreview(
          title: '客户回访记录',
          note: '客户回访记录 - 重点确认续费节奏',
        ),
        '重点确认续费节奏',
      );
    });

    test('连续两行重复标题与高重合截断前缀被连续剥离', () {
      expect(
        taskSecondaryPreview(
          title: '排查接口超时问题并补监控',
          note: '排查接口超时问题并补监控\n排查接口超时问题\n来源：我的日报/2026-12.md · 12.29',
        ),
        '来源：我的日报/2026-12.md · 12.29',
      );
      expect(
        taskSecondaryPreview(
          title: '排查接口超时问题并补监控',
          note: '排查接口超时问题 · 补充告警阈值',
        ),
        '补充告警阈值',
      );
      expect(
        taskSecondaryPreview(
          title: '排查接口超时问题并补监控',
          note: '排查接口超时问题并补，补充告警日志',
        ),
        '补充告警日志',
      );
    });
  });

  group('2. SwipeableTaskRow 横向滑动操作抽屉（二次确认）', () {
    testWidgets('右滑/左滑停靠露出确认按钮而不直接触发，点击按钮二次确认后执行动作', (tester) async {
      var toggleCount = 0;
      var rescheduleCount = 0;
      HapticTap.lastFeedback = null;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.dark),
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SwipeableTaskRow(
                  done: false,
                  onToggleDone: () => toggleCount++,
                  onReschedule: () => rescheduleCount++,
                  child: Container(
                    height: 60,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    color: const Color(0xFF1A222D),
                    child: const Text('测试任务卡片'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // 小幅滑动（30dp）回弹不展开
      await tester.drag(find.text('测试任务卡片'), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(toggleCount, 0);
      expect(find.byKey(const ValueKey<String>('swipe_right_underlay')), findsNothing);

      // 右滑 90dp 仅停靠露出「完成」确认按钮，不直接触发
      await tester.drag(find.text('测试任务卡片'), const Offset(90, 0));
      await tester.pumpAndSettle();
      expect(toggleCount, 0);
      expect(find.byKey(const ValueKey<String>('swipe_right_underlay')), findsOneWidget);
      expect(HapticTap.lastFeedback, 'tap');

      // 点击露出的「完成」按钮二次确认
      await tester.tap(find.byKey(const ValueKey<String>('swipe_right_underlay')));
      await tester.pumpAndSettle();
      expect(toggleCount, 1);

      // 左滑 -90dp 仅停靠露出「改期」确认按钮，不直接触发
      HapticTap.lastFeedback = null;
      await tester.drag(find.text('测试任务卡片'), const Offset(-90, 0));
      await tester.pumpAndSettle();
      expect(rescheduleCount, 0);
      expect(find.byKey(const ValueKey<String>('swipe_left_underlay')), findsOneWidget);
      expect(HapticTap.lastFeedback, 'tap');

      // 点击露出的「改期」按钮二次确认
      await tester.tap(find.byKey(const ValueKey<String>('swipe_left_underlay')));
      await tester.pumpAndSettle();
      expect(rescheduleCount, 1);
    });

    testWidgets('pure-print 与 disableAnimations 下正常渲染不报错', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: MaterialApp(
            theme: buildAnchorThemeData(
              prefs: const UiPrefs(themeMode: 'light', skinId: 'pure-print'),
              brightness: Brightness.light,
            ),
            home: Scaffold(
              body: SwipeableTaskRow(
                done: true,
                onToggleDone: () {},
                onReschedule: () {},
                child: const SizedBox(height: 56, child: Center(child: Text('墨水屏卡片'))),
              ),
            ),
          ),
        ),
      );
      await tester.drag(find.text('墨水屏卡片'), const Offset(80, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('3. TasksTab 今日清空引导卡与状态看板底部分页标签', () {
    testWidgets('今日清空且有已完成待办时展示温暖引导卡，并可切至已完成及状态看板标签', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = todayStr();
      final ws = WorkspaceData(
        meta: Meta(lastOpenDate: today),
        tasks: [
          Task(
            id: 't_done_1',
            title: '已完成任务 A',
            done: true,
            status: 'done',
            due: today,
            createdAt: 1000,
            updatedAt: 1000,
          ),
          Task(
            id: 't_done_2',
            title: '已完成任务 B',
            done: true,
            status: 'done',
            due: shiftDate(today, -1),
            createdAt: 900,
            updatedAt: 900,
          ),
        ],
        projects: const <Project>[],
        notes: const <Note>[],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(_MemPrefs(const UiPrefs())),
            localStorageProvider.overrideWithValue(_MemStorage(ws)),
          ],
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.dark),
            home: const Scaffold(body: TasksTab()),
          ),
        ),
      );
      final el = tester.element(find.byType(TasksTab));
      await ProviderScope.containerOf(el).read(workbenchProvider.notifier).init();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('tasks_today_cleared_card')), findsOneWidget);
      expect(find.textContaining('今日待办已清空 · 最近已完成 2 项'), findsOneWidget);
      expect(find.text('新建待办'), findsOneWidget);
      expect(find.text('查看已完成'), findsOneWidget);

      // 点击「查看已完成」切换到已完成筛选
      await tester.tap(find.text('查看已完成'));
      await tester.pumpAndSettle();
      expect(find.text('已完成任务 A'), findsOneWidget);

      // 切到状态看板并验证底部紧凑页码圆点可点击切换
      await tester.tap(find.text('状态看板'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('board_pager_dot_0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('board_pager_dot_3')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('board_pager_dot_3')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('4. ScheduleTab 计数角标、隐藏已完成切换与滑动完成', () {
    testWidgets('展示共 N 项角标与隐藏/显示已完成切换，且当日任务卡支持右滑完成', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = todayStr();
      final ws = WorkspaceData(
        meta: Meta(lastOpenDate: today),
        tasks: [
          Task(id: 's1', title: '今日未完成排期', done: false, status: 'todo', due: today, createdAt: 200, updatedAt: 200),
          Task(id: 's2', title: '今日已完成排期', done: true, status: 'done', due: today, createdAt: 100, updatedAt: 100),
        ],
        projects: const <Project>[],
        notes: const <Note>[],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(_MemPrefs(const UiPrefs(compactWeek: true))),
            localStorageProvider.overrideWithValue(_MemStorage(ws)),
          ],
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.dark),
            home: const Scaffold(body: ScheduleTab()),
          ),
        ),
      );
      final el = tester.element(find.byType(ScheduleTab));
      await ProviderScope.containerOf(el).read(workbenchProvider.notifier).init();
      await tester.pumpAndSettle();

      expect(find.text('共 2 项'), findsOneWidget);
      expect(find.text('隐藏已完成'), findsOneWidget);
      expect(find.text('今日已完成排期'), findsOneWidget);

      // 切换隐藏已完成
      await tester.tap(find.byKey(const ValueKey<String>('schedule_toggle_completed')));
      await tester.pumpAndSettle();
      expect(find.text('显示已完成'), findsOneWidget);
      expect(find.text('今日已完成排期'), findsNothing);
      expect(find.text('今日未完成排期'), findsOneWidget);

      // 右滑当日任务卡露出「完成」按钮，再点击按钮二次确认标记完成
      await tester.drag(find.text('今日未完成排期'), const Offset(90, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('swipe_right_underlay')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('swipe_right_underlay')));
      await tester.pumpAndSettle();
      expect(find.textContaining('均已完成并已隐藏'), findsOneWidget);
    });
  });

  group('5. NoteEditorSheet 空正文禁用保存与快捷 #标签条', () {
    testWidgets('空正文禁用保存，快捷标签条汇总高频并补齐默认标签，点击插入正文并启用保存', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = todayStr();
      final ws = WorkspaceData(
        meta: Meta(lastOpenDate: today),
        tasks: const <Task>[],
        projects: const <Project>[],
        notes: [
          Note(id: 'n1', text: '旧随手记 1', tags: const ['架构'], createdAt: 100, updatedAt: 100),
          Note(id: 'n2', text: '旧随手记 2', tags: const ['架构', '产品'], createdAt: 200, updatedAt: 200),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(_MemPrefs(const UiPrefs())),
            localStorageProvider.overrideWithValue(_MemStorage(ws)),
          ],
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: const UiPrefs(), brightness: Brightness.dark),
            home: const NoteEditorSheet(),
          ),
        ),
      );
      final el = tester.element(find.byType(NoteEditorSheet));
      await ProviderScope.containerOf(el).read(workbenchProvider.notifier).init();
      await tester.pumpAndSettle();

      // 空正文时保存按钮禁用
      final saveBtnFinder = find.byKey(const ValueKey<String>('note_editor_save_btn'));
      expect(tester.widget<FilledButton>(saveBtnFinder).onPressed, isNull);

      // 快捷标签条包含高频 #架构 与补齐的 #灵感 / #工作 / #复盘
      expect(find.byKey(const ValueKey<String>('note_quick_tag_架构')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('note_quick_tag_灵感')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('note_quick_tag_工作')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('note_quick_tag_复盘')), findsOneWidget);

      // 点击 #灵感，插入正文并激活保存按钮
      await tester.tap(find.byKey(const ValueKey<String>('note_quick_tag_灵感')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(saveBtnFinder).onPressed, isNotNull);

      final textFields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(textFields.first.controller!.text, contains('#灵感 '));
      expect(textFields.last.controller!.text, contains('灵感'));
    });
  });
}
