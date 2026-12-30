import 'dart:math' as math;

import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const sampleItems = <WaterRippleNavItem>[
    WaterRippleNavItem(label: '待办', icon: LucideIcons.circleCheck),
    WaterRippleNavItem(label: '日程', icon: LucideIcons.calendarDays),
    WaterRippleNavItem(label: '知识库', icon: LucideIcons.bookOpen),
    WaterRippleNavItem(label: '随手记', icon: LucideIcons.lightbulb),
    WaterRippleNavItem(label: '复盘', icon: LucideIcons.chartColumn),
  ];

  group('computeBottomWaveGeometry 三圆弧 G1 相切几何', () {
    void expectG1AndConcentricGap(BottomWaveGeometry g) {
      // 1. 中心弧半径与悬浮球同心间隙恒为 4.0px
      expect(g.r1, closeTo(g.orbRadius + 4.0, 1e-9));
      expect(g.coveCenter, Offset(g.curX, g.orbCy));

      // 在中心弧上均匀采样 40 个点，验证每一点到球缘距离恒为 4.0px
      const samples = 40;
      for (var i = 0; i <= samples; i++) {
        final angle = g.coveStartAngle + (g.coveSweep * i / samples);
        final pt = Offset(
          g.coveCenter.dx + g.r1 * math.cos(angle),
          g.coveCenter.dy + g.r1 * math.sin(angle),
        );
        final gapToOrb = (pt - g.coveCenter).distance - g.orbRadius;
        expect(gapToOrb, closeTo(4.0, 1e-6));
      }

      // 2. 左/右切点同时落在肩部圆与中心圆上，且两圆心距离严格等于 r1 + r2
      expect((g.leftTangent - g.coveCenter).distance, closeTo(g.r1, 1e-6));
      expect((g.rightTangent - g.coveCenter).distance, closeTo(g.r1, 1e-6));
      expect((g.leftTangent - g.leftShoulderCenter).distance, closeTo(g.r2, 1e-6));
      expect((g.rightTangent - g.rightShoulderCenter).distance, closeTo(g.r2, 1e-6));
      expect((g.coveCenter - g.leftShoulderCenter).distance, closeTo(g.r1 + g.r2, 1e-6));
      expect((g.coveCenter - g.rightShoulderCenter).distance, closeTo(g.r1 + g.r2, 1e-6));

      // 3. 验证左右切点处弧段端点重合 + 单位切向量 G1 连续
      final leftArcEndAngle = g.leftShoulderStartAngle + g.leftShoulderSweep;
      final leftArcEnd = Offset(
        g.leftShoulderCenter.dx + g.r2 * math.cos(leftArcEndAngle),
        g.leftShoulderCenter.dy + g.r2 * math.sin(leftArcEndAngle),
      );
      final coveStart = Offset(
        g.coveCenter.dx + g.r1 * math.cos(g.coveStartAngle),
        g.coveCenter.dy + g.r1 * math.sin(g.coveStartAngle),
      );
      expect((leftArcEnd - g.leftTangent).distance, closeTo(0.0, 1e-6));
      expect((coveStart - g.leftTangent).distance, closeTo(0.0, 1e-6));

      // 左肩顺时针切向量 (-sin, cos) 与中心弧逆时针切向量 (sin, -cos)
      final leftShoulderTan = Offset(-math.sin(leftArcEndAngle), math.cos(leftArcEndAngle));
      final coveStartTan = Offset(math.sin(g.coveStartAngle), -math.cos(g.coveStartAngle));
      expect(leftShoulderTan.dx, closeTo(coveStartTan.dx, 1e-6));
      expect(leftShoulderTan.dy, closeTo(coveStartTan.dy, 1e-6));

      // 右切点重合与切向量连续
      final coveEndAngle = g.coveStartAngle + g.coveSweep;
      final coveEnd = Offset(
        g.coveCenter.dx + g.r1 * math.cos(coveEndAngle),
        g.coveCenter.dy + g.r1 * math.sin(coveEndAngle),
      );
      final rightArcStart = Offset(
        g.rightShoulderCenter.dx + g.r2 * math.cos(g.rightShoulderStartAngle),
        g.rightShoulderCenter.dy + g.r2 * math.sin(g.rightShoulderStartAngle),
      );
      expect((coveEnd - g.rightTangent).distance, closeTo(0.0, 1e-6));
      expect((rightArcStart - g.rightTangent).distance, closeTo(0.0, 1e-6));

      final coveEndTan = Offset(math.sin(coveEndAngle), -math.cos(coveEndAngle));
      final rightShoulderTan = Offset(
        -math.sin(g.rightShoulderStartAngle),
        math.cos(g.rightShoulderStartAngle),
      );
      expect(coveEndTan.dx, closeTo(rightShoulderTan.dx, 1e-6));
      expect(coveEndTan.dy, closeTo(rightShoulderTan.dy, 1e-6));

      // 左右海平线切点位于 y = 0 且切线水平向右 (+1, 0)
      final leftSeaTan = Offset(
        -math.sin(g.leftShoulderStartAngle),
        math.cos(g.leftShoulderStartAngle),
      );
      final rightSeaEndAngle = g.rightShoulderStartAngle + g.rightShoulderSweep;
      final rightSeaTan = Offset(-math.sin(rightSeaEndAngle), math.cos(rightSeaEndAngle));
      expect(leftSeaTan.dx, closeTo(1.0, 1e-6));
      expect(leftSeaTan.dy, closeTo(0.0, 1e-6));
      expect(rightSeaTan.dx, closeTo(1.0, 1e-6));
      expect(rightSeaTan.dy, closeTo(0.0, 1e-6));
    }

    test('宽屏使用标准 r2=22.0，三圆弧严格 G1 相切且与悬浮球同心间隙恒为 4.0px', () {
      const width = 600.0;
      for (var tab = 0; tab < 5; tab++) {
        final curX = (tab + 0.5) * (width / 5);
        final g = computeBottomWaveGeometry(width: width, curX: curX);
        expect(g.r2, closeTo(22.0, 1e-9));
        expect(g.leftShoulderStart.dx, greaterThanOrEqualTo(1.0 - 1e-6));
        expect(g.rightShoulderEnd.dx, lessThanOrEqualTo(width - 1.0 + 1e-6));
        expectG1AndConcentricGap(g);
      }
    });

    test('窄屏自动动态收窄 r2，5 个页签零撞边且保持 G1 相切与 4.0px 同心间隙', () {
      for (final width in <double>[412.0, 390.0, 360.0, 320.0]) {
        for (var tab = 0; tab < 5; tab++) {
          final curX = (tab + 0.5) * (width / 5);
          final g = computeBottomWaveGeometry(width: width, curX: curX);
          expect(g.r2, lessThan(22.0));
          expect(g.r2, greaterThan(0.0));
          expect(g.dx, lessThanOrEqualTo(g.tab0X - 1.0 + 1e-6));
          expect(g.leftShoulderStart.dx, greaterThanOrEqualTo(1.0 - 1e-6));
          expect(g.rightShoulderEnd.dx, lessThanOrEqualTo(width - 1.0 + 1e-6));
          expectG1AndConcentricGap(g);
        }
      }
    });
  });

  group('CriticallyDampedSpring 临界阻尼弹簧', () {
    test('正向与反向滑行严格单调收敛、零超调', () {
      final forward = CriticallyDampedSpring(
        start: 39.0,
        target: 351.0,
        omega: kWaterRippleNavSpringOmega,
      );
      var prev = forward.positionAt(0.0);
      for (var ms = 5; ms <= 1500; ms += 5) {
        final pos = forward.positionAt(ms / 1000.0);
        expect(pos, greaterThanOrEqualTo(prev - 1e-9), reason: '正向应单调递增 (t=${ms}ms)');
        expect(pos, lessThanOrEqualTo(351.0 + 1e-9), reason: '正向绝不超调 (t=${ms}ms)');
        prev = pos;
      }
      // 约 480ms 时已进入尾部丝滑收敛区间（>93%）
      final progressAt480 = (forward.positionAt(0.48) - 39.0) / (351.0 - 39.0);
      expect(progressAt480, greaterThan(0.93));
      expect(forward.isSettled(1.2), isTrue);

      final backward = CriticallyDampedSpring(
        start: 351.0,
        target: 39.0,
        omega: kWaterRippleNavSpringOmega,
      );
      prev = backward.positionAt(0.0);
      for (var ms = 5; ms <= 1500; ms += 5) {
        final pos = backward.positionAt(ms / 1000.0);
        expect(pos, lessThanOrEqualTo(prev + 1e-9), reason: '反向应单调递减 (t=${ms}ms)');
        expect(pos, greaterThanOrEqualTo(39.0 - 1e-9), reason: '反向绝不超调 (t=${ms}ms)');
        prev = pos;
      }
      expect(backward.isSettled(1.2), isTrue);
    });

    test('滑行中途高速打断（同向/反向）同样保持零超调', () {
      final midSameDir = CriticallyDampedSpring(
        start: 100.0,
        target: 260.0,
        initialVelocity: 5000.0, // 超大初速度应被安全钳位
        omega: kWaterRippleNavSpringOmega,
      );
      final midReverseDir = CriticallyDampedSpring(
        start: 260.0,
        target: 100.0,
        initialVelocity: 1200.0, // 反向初速度应被立即清零
        omega: kWaterRippleNavSpringOmega,
      );

      for (var ms = 5; ms <= 1200; ms += 5) {
        final t = ms / 1000.0;
        expect(midSameDir.positionAt(t), lessThanOrEqualTo(260.0 + 1e-9));
        expect(midSameDir.positionAt(t), greaterThanOrEqualTo(100.0 - 1e-9));
        expect(midReverseDir.positionAt(t), greaterThanOrEqualTo(100.0 - 1e-9));
        expect(midReverseDir.positionAt(t), lessThanOrEqualTo(260.0 + 1e-9));
      }
    });
  });

  group('WaterRippleNavBar 主题强调色与交互', () {
    Widget wrapNav({
      required String accentId,
      required int selectedIndex,
      required ValueChanged<int> onSelect,
      String skinId = 'nautical',
      Brightness brightness = Brightness.light,
      VoidCallback? onParentBuild,
    }) {
      onParentBuild?.call();
      final prefs = UiPrefs(
        themeMode: brightness == Brightness.dark ? 'dark' : 'light',
        skinId: skinId,
        accentId: accentId,
      );
      return MaterialApp(
        theme: buildAnchorThemeData(prefs: prefs, brightness: brightness),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: WaterRippleNavBar(
                  items: sampleItems,
                  selectedIndex: selectedIndex,
                  onSelect: onSelect,
                ),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets('切换不同 accentId 时悬浮球图标、描边、径向高光与外发光实时跟随 AnchorTokens.accent', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final recordedGlowColors = <Color>[];
      final recordedBorderColors = <Color>[];
      final recordedWavePeakColors = <Color>[];

      for (final accentId in <String>['green', 'brass', 'blue', 'chart', 'graphite']) {
        final expectedTokens = resolveAnchorTokens(
          skinId: 'nautical',
          brightness: Brightness.light,
          accentId: accentId,
        );
        final expectedPalette = WaterRippleNavPalette.resolve(
          expectedTokens,
          brightness: Brightness.light,
          flat: false,
        );

        await tester.pumpWidget(
          wrapNav(
            accentId: accentId,
            selectedIndex: 2,
            onSelect: (_) {},
          ),
        );
        // MaterialApp 默认使用 200ms AnimatedTheme 插值过渡，等待主题切换稳定
        await tester.pumpAndSettle();

        final orbFinder = find.byKey(const ValueKey<String>('water_ripple_nav_orb'));
        expect(orbFinder, findsOneWidget);

        // 悬浮球内图标与文字颜色严格等于当前 AnchorTokens.accent
        final orbIcon = tester.widget<Icon>(
          find.descendant(of: orbFinder, matching: find.byType(Icon)),
        );
        final orbText = tester.widget<Text>(
          find.descendant(of: orbFinder, matching: find.byType(Text)),
        );
        expect(orbIcon.color, expectedTokens.accent);
        expect(orbText.style?.color, expectedTokens.accent);

        // 球体径向高光、描边与外发光颜色实时同步
        final orbContainer = tester.widget<Container>(
          find.descendant(of: orbFinder, matching: find.byType(Container)).first,
        );
        final deco = orbContainer.decoration! as BoxDecoration;
        final gradient = deco.gradient! as RadialGradient;
        expect(gradient.colors.first, expectedPalette.orbRadialHighlight);
        expect((deco.border! as Border).top.color, expectedPalette.orbBorder);
        expect(deco.boxShadow!.first.color, expectedPalette.orbGlow);

        // 顶部水波弧光高光色同步变化
        recordedGlowColors.add(deco.boxShadow!.first.color);
        recordedBorderColors.add((deco.border! as Border).top.color);
        recordedWavePeakColors.add(expectedPalette.wavePeakStroke);
      }

      // 5 档强调色各自产出完全不同的球体描边、外发光与水波弧光，无任何硬编码色值
      expect(recordedGlowColors.toSet().length, 5);
      expect(recordedBorderColors.toSet().length, 5);
      expect(recordedWavePeakColors.toSet().length, 5);
    });

    testWidgets('pure-print 墨水屏去除毛玻璃模糊与外发光，仅留克制实线', (tester) async {
      await tester.pumpWidget(
        wrapNav(
          accentId: 'graphite',
          skinId: 'pure-print',
          brightness: Brightness.light,
          selectedIndex: 1,
          onSelect: (_) {},
        ),
      );
      await tester.pump();

      expect(find.byType(BackdropFilter), findsNothing);
      final orbFinder = find.byKey(const ValueKey<String>('water_ripple_nav_orb'));
      final orbContainer = tester.widget<Container>(
        find.descendant(of: orbFinder, matching: find.byType(Container)).first,
      );
      final deco = orbContainer.decoration! as BoxDecoration;
      expect(deco.gradient, isNull);
      expect(deco.boxShadow, isNull);
    });

    testWidgets('点击切换页签后弹簧丝滑移动到目标中心，动画帧期间不触发父级重建', (tester) async {
      tester.view.physicalSize = const Size(400, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 0;
      var parentBuilds = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrapNav(
              accentId: 'blue',
              selectedIndex: selected,
              onParentBuild: () => parentBuilds++,
              onSelect: (idx) => setState(() => selected = idx),
            );
          },
        ),
      );
      await tester.pump();

      final orbFinder = find.byKey(const ValueKey<String>('water_ripple_nav_orb'));
      // 400px 宽 5 个 tab：tab0 中心 = 40，tab4 中心 = 360
      expect(tester.getCenter(orbFinder).dx, closeTo(40.0, 0.5));

      final buildsBeforeTap = parentBuilds;
      // 点击最右侧「复盘」槽位
      await tester.tap(find.text('复盘').first);
      await tester.pump();
      expect(selected, 4);
      expect(parentBuilds, buildsBeforeTap + 1);

      // 动画推进多帧，检查父级 build 计数保持不变，且球体单调向右滑向 360
      var prevX = tester.getCenter(orbFinder).dx;
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        final curX = tester.getCenter(orbFinder).dx;
        expect(curX, greaterThanOrEqualTo(prevX - 0.01));
        expect(curX, lessThanOrEqualTo(360.01));
        prevX = curX;
      }
      expect(parentBuilds, buildsBeforeTap + 1);

      await tester.pumpAndSettle();
      expect(tester.getCenter(orbFinder).dx, closeTo(360.0, 0.5));
      expect(parentBuilds, buildsBeforeTap + 1);
    });
  });
}
