import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/tabs/schedule_tab.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class _MemCalendarPrefs extends PrefsStore {
  _MemCalendarPrefs(this._ui);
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

class _MemCalendarStorage extends LocalFileStorageAdapter {
  WorkspaceData _ws = WorkspaceData(
    meta: const Meta(lastOpenDate: '2026-12-30'),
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

/// v1.9.7 布局与日程回归：
/// 1. `AnchorPageHeader` 在左右按钮宽度不对称时标题仍严格居中，且长标题只压缩标题列、不挤按钮；
/// 2. 日历状态色：`statusGreenInk` 在所有皮肤下都有可读的反白/深色文字（绿底圆点可读）。
void main() {
  ThemeData theme() => buildAnchorThemeData(
        prefs: const UiPrefs(),
        brightness: Brightness.dark,
      );

  group('AnchorPageHeader 居中布局（v1.9.7）', () {
    testWidgets('右侧单个「编辑」按钮时，标题中心仍在屏幕中线', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: AnchorPageHeader(
              leading: const SizedBox(width: 36, height: 36, child: Placeholder()),
              title: '待办详情',
              trailing: FilledButton(onPressed: () {}, child: const Text('编辑')),
            ),
          ),
        ),
      );
      final header = tester.getRect(find.byType(AnchorPageHeader));
      final title = tester.getRect(find.text('待办详情'));
      expect(
        (title.center.dx - header.center.dx).abs(),
        lessThan(0.6),
        reason: '右侧按钮更宽时标题也不应偏移：title=${title.center.dx} header=${header.center.dx}',
      );
    });

    testWidgets('左右各多个按钮（回收站：清空 + 删除）标题仍居中', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: AnchorPageHeader(
              leading: const SizedBox(width: 36, height: 36, child: Placeholder()),
              title: '回收站（3）',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(onPressed: () {}, child: const Text('清空')),
                  FilledButton(onPressed: () {}, child: const Text('确认')),
                ],
              ),
            ),
          ),
        ),
      );
      final header = tester.getRect(find.byType(AnchorPageHeader));
      final title = tester.getRect(find.text('回收站（3）'));
      expect((title.center.dx - header.center.dx).abs(), lessThan(0.6));
    });

    testWidgets('超长标题单行省略且不遮挡右侧按钮', (tester) async {
      const longTitle = '今天要完成的客户巡检模板适配与数据核对说明以及后续跟进事项的全部内容都要显示出来';
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: AnchorPageHeader(
              leading: const SizedBox(width: 36, height: 36, child: Placeholder()),
              title: longTitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton(onPressed: () {}, child: const Text('目录')),
                  FilledButton(onPressed: () {}, child: const Text('编辑')),
                ],
              ),
            ),
          ),
        ),
      );
      final titleRect = tester.getRect(find.text(longTitle));
      final editRect = tester.getRect(find.text('编辑'));
      expect(titleRect.right, lessThanOrEqualTo(editRect.left + 0.6), reason: '标题不得压到右侧按钮');
      final textWidget = tester.widget<Text>(find.text(longTitle));
      expect(textWidget.maxLines, 1);
      expect(textWidget.overflow, TextOverflow.ellipsis);
    });
  });

  group('主题绿色徽章文字 token（v1.9.7）', () {
    test('全部 12 套皮肤预设都有 statusGreenInk，且与 statusGreen 有对比', () {
      for (final entry in kAnchorSkinPresets.entries) {
        final t = entry.value;
        expect(
          t.statusGreenInk,
          isA<Color>(),
          reason: '${entry.key} 缺少 statusGreenInk',
        );
        expect(
          t.statusGreenInk == t.statusGreen,
          isFalse,
          reason: '${entry.key} 的绿色徽章文字色不应与底色相同',
        );
      }
    });
  });

  group('日程月历 2D 弹簧液态玻璃滑块（v1.12.1）', () {
    testWidgets('展开月历渲染 14dp 圆润方囊滑块，同月跨行 2D 平滑飞滑且切月防乱飞', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const prefs = UiPrefs(
        themeMode: 'dark',
        skinId: 'frost-night',
        accentId: 'green',
        compactWeek: false,
      );
      final fakePrefs = _MemCalendarPrefs(prefs);
      final fakeStorage = _MemCalendarStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(fakePrefs),
            localStorageProvider.overrideWithValue(fakeStorage),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final ui = ref.watch(workbenchProvider.select((s) => s.uiPrefs));
              return MaterialApp(
                theme: buildAnchorThemeData(prefs: ui, brightness: Brightness.dark),
                home: const Scaffold(body: ScheduleTab()),
              );
            },
          ),
        ),
      );
      // 显式触发初始化，确保 compactWeek = false 生效
      final element = tester.element(find.byType(ScheduleTab));
      await ProviderScope.containerOf(element).read(workbenchProvider.notifier).init();
      await tester.pumpAndSettle();

      final lensFinder = find.byKey(const ValueKey<String>('schedule_calendar_spring_lens'));
      expect(lensFinder, findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      final lensContainer = tester.widget<Container>(
        find.descendant(of: lensFinder, matching: find.byType(Container)).first,
      );
      final lensDeco = lensContainer.decoration! as BoxDecoration;
      expect(lensDeco.borderRadius, const BorderRadius.all(Radius.circular(14)));

      final beforeCenter = tester.getCenter(lensFinder);
      // 挑一个与今天不同行的日期点击（本月 15 日，若今天恰为 15 日则选 5 日）
      final targetDayText = DateTime.now().day == 15 ? '5' : '15';
      await tester.tap(find.text(targetDayText).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final midCenter = tester.getCenter(lensFinder);
      await tester.pumpAndSettle();
      final afterCenter = tester.getCenter(lensFinder);

      expect((afterCenter - beforeCenter).distance, greaterThan(20.0));
      // 中途帧应位于起点与终点之间的平滑过渡位置（不是硬切瞬移）
      expect((midCenter - beforeCenter).distance, greaterThan(1.0));
      expect((afterCenter - midCenter).distance, greaterThan(0.5));

      // 点击切换上月箭头：直接瞬移到位、无报错无溢出
      await tester.tap(find.byIcon(LucideIcons.chevronLeft));
      await tester.pumpAndSettle();
      expect(lensFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
