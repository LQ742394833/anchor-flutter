import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
}
