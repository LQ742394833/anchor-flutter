import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('PressableScale 按压缩放', () {
    testWidgets('点击时回调触发且缩放回弹', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PressableScale(
              haptics: false,
              onTap: () => tapped++,
              child: const SizedBox(width: 100, height: 40, child: Text('press')),
            ),
          ),
        ),
      );

      await tester.tap(find.text('press'));
      await tester.pumpAndSettle();
      expect(tapped, 1);

      // 松手后必须回弹到原始尺寸，否则会永久停留在缩小的视觉状态
      final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scale.scale, 1.0);
    });

    testWidgets('未提供 onTap 时不响应点击', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PressableScale(child: SizedBox(width: 100, height: 40, child: Text('disabled'))),
          ),
        ),
      );
      await tester.tap(find.text('disabled'));
      await tester.pumpAndSettle();
      final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scale.scale, 1.0);
    });
  });

  group('CollapsibleChildren 展开收起', () {
    testWidgets('展开后子内容可见且可点击，收起后不可见', (tester) async {
      var childTap = 0;
      Widget build(bool expanded) => MaterialApp(
            home: Scaffold(
              body: CollapsibleChildren(
                expanded: expanded,
                child: PressableScale(
                  haptics: false,
                  onTap: () => childTap++,
                  child: const SizedBox(width: 80, height: 30, child: Text('child')),
                ),
              ),
            ),
          );

      await tester.pumpWidget(build(false));
      await tester.pumpAndSettle();
      // 收起态：子内容被 IgnorePointer 屏蔽，点击不应触发
      await tester.tap(find.text('child'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(childTap, 0);

      await tester.pumpWidget(build(true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('child'));
      await tester.pumpAndSettle();
      expect(childTap, 1);

      // 再次收起：高度应回到 0（Align 的 heightFactor 归零）
      await tester.pumpWidget(build(false));
      await tester.pumpAndSettle();
      final align = tester.widget<Align>(
        find.descendant(of: find.byType(CollapsibleChildren), matching: find.byType(Align)).first,
      );
      expect(align.heightFactor, 0.0);
    });
  });

  group('TabSwitchTransition 切换过渡', () {
    testWidgets('tabKey 变化后透明度恢复到 1', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: TabSwitchTransition(tabKey: 0, child: Text('page')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        const MaterialApp(
          home: TabSwitchTransition(tabKey: 1, child: Text('page')),
        ),
      );
      await tester.pumpAndSettle();
      final opacity = tester.widget<Opacity>(
        find.descendant(of: find.byType(TabSwitchTransition), matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, 1.0);
    });
  });
}
