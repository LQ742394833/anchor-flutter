import 'dart:math' as math;

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/assistive_touch_nav.dart';
import 'package:anchor_mobile/ui/widgets/liquid_capsule_nav_bar.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/nav_style_preview.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  group('computeTabRepulsionOffsetX 9px 连续水波排斥微交互', () {
    test('紧邻项达到精确峰值 ±9px，次邻项高斯平滑衰减，重合处为 0', () {
      const step = 75.0;
      const orbX = 2.5 * step; // 中间第 3 项 (index = 2)

      // 自身重合
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 2.5 * step,
          orbX: orbX,
          tabStep: step,
          index: 2,
          count: 5,
        ),
        closeTo(0.0, 1e-9),
      );

      // 左右紧邻 (d = 1) -> 精确 ±9.0
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 1.5 * step,
          orbX: orbX,
          tabStep: step,
          index: 1,
          count: 5,
        ),
        closeTo(-9.0, 1e-9),
      );
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 3.5 * step,
          orbX: orbX,
          tabStep: step,
          index: 3,
          count: 5,
        ),
        closeTo(9.0, 1e-9),
      );

      // 次邻项 (d = 2) -> ±9.0 * exp(-0.72)
      final expectedSecond = 9.0 * math.exp(-0.72);
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 0.5 * step,
          orbX: orbX,
          tabStep: step,
          index: 0,
          count: 5,
        ),
        closeTo(-expectedSecond, 1e-9),
      );
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 4.5 * step,
          orbX: orbX,
          tabStep: step,
          index: 4,
          count: 5,
        ),
        closeTo(expectedSecond, 1e-9),
      );
    });

    test('边缘页签（index 0 与 count-1）按 edgeClamp = 7.2 柔和限幅，且 d=1 处 C1 连续', () {
      const step = 75.0;
      // 球停在 index 1，最左 index 0 (d=1) 理论 -9.0 被限幅到 -7.2
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 0.5 * step,
          orbX: 1.5 * step,
          tabStep: step,
          index: 0,
          count: 5,
        ),
        closeTo(-7.2, 1e-9),
      );
      // 球停在 index 3，最右 index 4 (d=1) 理论 +9.0 被限幅到 +7.2
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 4.5 * step,
          orbX: 3.5 * step,
          tabStep: step,
          index: 4,
          count: 5,
        ),
        closeTo(7.2, 1e-9),
      );

      // C1 连续性：d = 1 ± eps 函数值与一阶导数均趋于 0
      const eps = 1e-4;
      final atOne = computeTabRepulsionOffsetX(
        tabCenterX: 3.5 * step,
        orbX: 2.5 * step,
        tabStep: step,
        index: 3,
        count: 5,
      );
      final leftOfOne = computeTabRepulsionOffsetX(
        tabCenterX: (3.5 - eps) * step,
        orbX: 2.5 * step,
        tabStep: step,
        index: 3,
        count: 5,
      );
      final rightOfOne = computeTabRepulsionOffsetX(
        tabCenterX: (3.5 + eps) * step,
        orbX: 2.5 * step,
        tabStep: step,
        index: 3,
        count: 5,
      );
      expect((atOne - leftOfOne).abs(), lessThan(1e-5));
      expect((atOne - rightOfOne).abs(), lessThan(1e-5));
      // 左右单侧导数在峰值处均为 0
      expect(((atOne - leftOfOne) / eps).abs(), lessThan(1e-2));
      expect(((rightOfOne - atOne) / eps).abs(), lessThan(1e-2));

      // 边界防御：tabStep <= 0 或 maxPush <= 0 返回 0
      expect(
        computeTabRepulsionOffsetX(
          tabCenterX: 100,
          orbX: 50,
          tabStep: 0,
          index: 1,
          count: 5,
        ),
        0.0,
      );
    });
  });

  group('UiPrefs.navStyle 序列化与本地持久化', () {
    test('copyWith / toJson / fromJson 往返一致且非法值回落 wave', () {
      const defaults = UiPrefs();
      expect(defaults.navStyle, 'wave');

      for (final style in <String>['wave', 'capsule', 'assistive']) {
        final updated = defaults.copyWith(navStyle: style, accentId: 'brass');
        expect(updated.navStyle, style);
        final json = updated.toJson();
        expect(json['navStyle'], style);
        final restored = UiPrefs.fromJson(json);
        expect(restored.navStyle, style);
        expect(restored.accentId, 'brass');
      }

      // 非法值安全回落默认 wave
      expect(UiPrefs.fromJson(const {'navStyle': 'unknown'}).navStyle, 'wave');
      expect(defaults.copyWith(navStyle: 'invalid').navStyle, 'wave');
    });

    test('PrefsStore 持久化 navStyle 到本机 SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PrefsStore();

      final initial = await store.loadUiPrefs();
      expect(initial.navStyle, 'wave');

      await store.saveUiPrefs(initial.copyWith(navStyle: 'assistive'));
      final loadedAssistive = await store.loadUiPrefs();
      expect(loadedAssistive.navStyle, 'assistive');

      await store.saveUiPrefs(loadedAssistive.copyWith(navStyle: 'capsule'));
      final loadedCapsule = await store.loadUiPrefs();
      expect(loadedCapsule.navStyle, 'capsule');
    });
  });

  group('三模式导航切换与渲染验证（wave / capsule / assistive）', () {
    Widget buildModeHarness({
      required String navStyle,
      required int selectedIndex,
      required ValueChanged<int> onSelect,
      String skinId = 'nautical',
      String accentId = 'green',
      Brightness brightness = Brightness.dark,
      VoidCallback? onParentBuild,
    }) {
      onParentBuild?.call();
      final prefs = UiPrefs(
        themeMode: brightness == Brightness.dark ? 'dark' : 'light',
        skinId: skinId,
        accentId: accentId,
        navStyle: navStyle,
      );
      return MaterialApp(
        theme: buildAnchorThemeData(prefs: prefs, brightness: brightness),
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: SizedBox.expand()),
              if (navStyle == UiPrefs.navStyleAssistive)
                Positioned.fill(
                  child: AssistiveTouchNav(
                    items: sampleItems,
                    selectedIndex: selectedIndex,
                    onSelect: onSelect,
                  ),
                )
              else if (navStyle == UiPrefs.navStyleCapsule)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LiquidCapsuleNavBar(
                    items: sampleItems,
                    selectedIndex: selectedIndex,
                    onSelect: onSelect,
                  ),
                )
              else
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

    testWidgets('LiquidCapsuleNavBar 正常渲染、点击弹簧滑动零父级重建，且 pure-print 退平面', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 0;
      var parentBuilds = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => buildModeHarness(
            navStyle: UiPrefs.navStyleCapsule,
            selectedIndex: selected,
            accentId: 'brass',
            onParentBuild: () => parentBuilds++,
            onSelect: (idx) => setState(() => selected = idx),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('liquid_capsule_nav_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('liquid_capsule_nav_lens')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);

      final lensFinder = find.byKey(const ValueKey<String>('liquid_capsule_nav_lens'));
      final startX = tester.getCenter(lensFinder).dx;
      final buildsBeforeTap = parentBuilds;

      await tester.tap(find.text('复盘'));
      await tester.pump();
      expect(selected, 4);
      expect(parentBuilds, buildsBeforeTap + 1);

      await tester.pump(const Duration(milliseconds: 60));
      expect(parentBuilds, buildsBeforeTap + 1);
      await tester.pumpAndSettle();
      expect(tester.getCenter(lensFinder).dx, greaterThan(startX + 180));
      expect(parentBuilds, buildsBeforeTap + 1);

      // pure-print 墨水屏退化：去除 BackdropFilter
      await tester.pumpWidget(
        buildModeHarness(
          navStyle: UiPrefs.navStyleCapsule,
          selectedIndex: 2,
          skinId: 'pure-print',
          brightness: Brightness.light,
          onSelect: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('AssistiveTouchNav 支持点击绽放五宫菜单切换页签、拖至边缘自动变形为竖向圆柱及 pure-print 退化', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => buildModeHarness(
            navStyle: UiPrefs.navStyleAssistive,
            selectedIndex: selected,
            accentId: 'chart',
            onSelect: (idx) => setState(() => selected = idx),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ballBody = find.byKey(const ValueKey<String>('assistive_ball_body'));
      final hitTarget = find.byKey(const ValueKey<String>('assistive_ball_hit_target'));
      expect(ballBody, findsOneWidget);
      expect(tester.getSize(ballBody).width, closeTo(54.0, 0.5));
      expect(tester.getSize(ballBody).height, closeTo(54.0, 0.5));

      // 点击悬浮球展开 244×244 五宫圆形菜单
      await tester.tap(hitTarget);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('assistive_radial_panel')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('assistive_radial_close')), findsOneWidget);

      // 点击五宫中第 3 项（知识库）切换页签并沿原路收起
      await tester.tap(find.byKey(const ValueKey<String>('assistive_radial_item_2')));
      await tester.pumpAndSettle();
      expect(selected, 2);
      expect(find.byKey(const ValueKey<String>('assistive_radial_panel')), findsNothing);

      // 关闭后悬浮球位于右边缘 <=48dp 区间，静止 1.1s + 480ms 动画后自动变形为 11×58 贴边圆柱
      await tester.pump(const Duration(milliseconds: 1150));
      await tester.pumpAndSettle();
      expect(tester.getSize(ballBody).width, closeTo(11.0, 0.5));
      expect(tester.getSize(ballBody).height, closeTo(58.0, 0.5));

      // 点击贴边圆柱依然可丝滑展开五宫菜单，点击中心关闭按钮收起
      await tester.tap(hitTarget);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('assistive_radial_panel')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('assistive_radial_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('assistive_radial_panel')), findsNothing);

      // pure-print 墨水屏退化：去除 BackdropFilter
      await tester.pumpWidget(
        buildModeHarness(
          navStyle: UiPrefs.navStyleAssistive,
          selectedIndex: 2,
          skinId: 'pure-print',
          brightness: Brightness.light,
          onSelect: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('三模式（wave -> capsule -> assistive -> wave）连续动态切换无报错且释放底部高度', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final mode in <String>[
        UiPrefs.navStyleWave,
        UiPrefs.navStyleCapsule,
        UiPrefs.navStyleAssistive,
        UiPrefs.navStyleWave,
      ]) {
        await tester.pumpWidget(
          buildModeHarness(
            navStyle: mode,
            selectedIndex: 1,
            onSelect: (_) {},
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(WaterRippleNavBar), mode == UiPrefs.navStyleWave ? findsOneWidget : findsNothing);
        expect(find.byType(LiquidCapsuleNavBar), mode == UiPrefs.navStyleCapsule ? findsOneWidget : findsNothing);
        expect(find.byType(AssistiveTouchNav), mode == UiPrefs.navStyleAssistive ? findsOneWidget : findsNothing);
      }
    });
  });

  group('LiquidSegmentedBar 全圆角液态胶囊分段切换器', () {
    testWidgets('全圆角 999 造型、弹簧滑块平滑移动零父级重建、支持图标且 pure-print 退化扁平', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var value = 'list';
      var parentBuilds = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            parentBuilds++;
            final prefs = const UiPrefs(
              themeMode: 'dark',
              skinId: 'nautical',
              accentId: 'brass',
            );
            return MaterialApp(
              theme: buildAnchorThemeData(prefs: prefs, brightness: Brightness.dark),
              home: Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LiquidSegmentedBar<String>(
                      value: value,
                      options: const [
                        (key: 'list', label: '列表'),
                        (key: 'status', label: '状态看板'),
                        (key: 'project', label: '项目看板'),
                      ],
                      icons: const {
                        'list': LucideIcons.waves,
                        'status': LucideIcons.panelBottom,
                        'project': LucideIcons.circleDot,
                      },
                      onChanged: (next) => setState(() => value = next),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 校验外层与滑块全圆角胶囊（999）、无逐帧 BackdropFilter 卡顿，且深色滑块为深邃暗调基底（防绿底绿字回归）
      expect(find.byType(BackdropFilter), findsNothing);
      final thumbFinder = find.byKey(const ValueKey<String>('liquid_segmented_thumb'));
      expect(thumbFinder, findsOneWidget);
      final thumbContainer = tester.widget<Container>(
        find.descendant(of: thumbFinder, matching: find.byType(Container)).first,
      );
      final thumbDeco = thumbContainer.decoration! as BoxDecoration;
      expect(thumbDeco.borderRadius, const BorderRadius.all(Radius.circular(999)));
      final gradColors = (thumbDeco.gradient! as LinearGradient).colors;
      expect(gradColors.last.computeLuminance(), lessThan(0.15));

      final startX = tester.getCenter(thumbFinder).dx;
      final buildsBeforeTap = parentBuilds;

      // 点击最右侧「项目看板」，触发弹簧滑行且动画期间零父级重建
      await tester.tap(find.text('项目看板'));
      await tester.pump();
      expect(value, 'project');
      expect(parentBuilds, buildsBeforeTap + 1);

      var prevX = tester.getCenter(thumbFinder).dx;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final curX = tester.getCenter(thumbFinder).dx;
        expect(curX, greaterThanOrEqualTo(prevX - 0.01));
        prevX = curX;
      }
      expect(parentBuilds, buildsBeforeTap + 1);

      await tester.pumpAndSettle();
      expect(tester.getCenter(thumbFinder).dx, greaterThan(startX + 180));
      expect(parentBuilds, buildsBeforeTap + 1);

      // pure-print 墨水屏退化：去除 BackdropFilter 与阴影/渐变
      const flatPrefs = UiPrefs(
        themeMode: 'light',
        skinId: 'pure-print',
        accentId: 'graphite',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAnchorThemeData(prefs: flatPrefs, brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LiquidSegmentedBar<String>(
                  value: 'md',
                  options: const [
                    (key: 'sm', label: '小'),
                    (key: 'md', label: '标准'),
                    (key: 'lg', label: '大'),
                    (key: 'xl', label: '特大'),
                  ],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsNothing);
      final flatThumb = tester.widget<Container>(
        find.descendant(of: thumbFinder, matching: find.byType(Container)).first,
      );
      final flatDeco = flatThumb.decoration! as BoxDecoration;
      expect(flatDeco.gradient, isNull);
      expect(flatDeco.boxShadow, isNull);
    });
  });

  group('NavStylePreview 设置页实时可交互预览卡', () {
    testWidgets('三模式（wave / capsule / assistive）渲染、点击试手感与 pure-print 退化均无溢出', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Widget wrapPreview(String navStyle, {String skinId = 'nautical', Brightness b = Brightness.dark}) {
        final prefs = UiPrefs(
          themeMode: b == Brightness.dark ? 'dark' : 'light',
          skinId: skinId,
          accentId: 'green',
          navStyle: navStyle,
        );
        return MaterialApp(
          theme: buildAnchorThemeData(prefs: prefs, brightness: b),
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: NavStylePreview(
                  navStyle: navStyle,
                  strings: const AnchorStrings('zh'),
                ),
              ),
            ),
          ),
        );
      }

      // 1. wave：真实三圆弧 ClipPath + 可点击 5 页签试手感
      await tester.pumpWidget(wrapPreview(UiPrefs.navStyleWave));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('nav_preview_wave')), findsOneWidget);
      expect(find.byType(ClipPath), findsOneWidget);
      await tester.tap(find.text('复盘').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. capsule：磨砂胶囊 + 弹簧透镜 + 可点击 5 页签
      await tester.pumpWidget(wrapPreview(UiPrefs.navStyleCapsule));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('nav_preview_capsule')), findsOneWidget);
      await tester.tap(find.text('待办').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. assistive：左侧 9×42dp 贴边圆柱 + 中央圆形五宫盘 + 右下角迷你悬浮球
      await tester.pumpWidget(wrapPreview(UiPrefs.navStyleAssistive));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('nav_preview_assistive')), findsOneWidget);
      final pill = find.byKey(const ValueKey<String>('nav_preview_assistive_pill'));
      expect(tester.getSize(pill).width, closeTo(9.0, 0.5));
      expect(tester.getSize(pill).height, closeTo(42.0, 0.5));
      expect(find.byKey(const ValueKey<String>('nav_preview_assistive_disc')), findsOneWidget);
      final miniBall = find.byKey(const ValueKey<String>('nav_preview_assistive_ball'));
      expect(miniBall, findsOneWidget);
      await tester.tap(miniBall);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. pure-print 退化：去除 BackdropFilter
      await tester.pumpWidget(
        wrapPreview(UiPrefs.navStyleWave, skinId: 'pure-print', b: Brightness.light),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('AssistiveTouchNav 双环反向光弧 + 星轨螺旋旋出特效', () {
    testWidgets('展开过程绘制双环反向光弧，5 项图标从圆心星轨旋出至 82dp 五宫且零父级重建', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var parentBuilds = 0;
      var selected = 2;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            parentBuilds++;
            const prefs = UiPrefs(
              themeMode: 'dark',
              skinId: 'nautical',
              accentId: 'chart',
              navStyle: UiPrefs.navStyleAssistive,
            );
            return MaterialApp(
              theme: buildAnchorThemeData(prefs: prefs, brightness: Brightness.dark),
              home: Scaffold(
                body: Stack(
                  children: [
                    Positioned.fill(
                      child: AssistiveTouchNav(
                        items: sampleItems,
                        selectedIndex: selected,
                        onSelect: (idx) => setState(() => selected = idx),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      final buildsBeforeOpen = parentBuilds;
      await tester.tap(find.byKey(const ValueKey<String>('assistive_ball_hit_target')));
      await tester.pump(const Duration(milliseconds: 220));

      // 展开中：双环反向光弧 CustomPaint 存在，且不触发父级重建
      expect(find.byKey(const ValueKey<String>('assistive_dual_arcs')), findsOneWidget);
      expect(parentBuilds, buildsBeforeOpen);

      // 中途帧：第 0 项正处于星轨螺旋展开途中（距中心半径 < 82）
      final stageFinder = find.byKey(const ValueKey<String>('assistive_radial_panel'));
      final stageCenter = tester.getCenter(stageFinder);
      final item0Mid = tester.getCenter(find.byKey(const ValueKey<String>('assistive_radial_item_0')));
      expect((item0Mid - stageCenter).distance, lessThan(kAssistiveRadialRadius));

      // 终态：5 项精确落位于 82dp 五宫，第 0 项位于正上方 -90°，零父级重建
      await tester.pumpAndSettle();
      expect(parentBuilds, buildsBeforeOpen);
      for (var i = 0; i < 5; i++) {
        final itemCenter = tester.getCenter(
          find.byKey(ValueKey<String>('assistive_radial_item_$i')),
        );
        expect((itemCenter - stageCenter).distance, closeTo(kAssistiveRadialRadius, 1.0));
      }
      final item0Final = tester.getCenter(find.byKey(const ValueKey<String>('assistive_radial_item_0')));
      expect(item0Final.dx, closeTo(stageCenter.dx, 1.0));
      expect(item0Final.dy, closeTo(stageCenter.dy - kAssistiveRadialRadius, 1.0));
    });

    testWidgets('disableAnimations 开启时直接落于终态五宫无残余动画', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const prefs = UiPrefs(
        themeMode: 'light',
        skinId: 'pure-print',
        accentId: 'graphite',
        navStyle: UiPrefs.navStyleAssistive,
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: MaterialApp(
            theme: buildAnchorThemeData(prefs: prefs, brightness: Brightness.light),
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: AssistiveTouchNav(
                      items: sampleItems,
                      selectedIndex: 0,
                      onSelect: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('assistive_ball_hit_target')));
      await tester.pump();

      final stageCenter = tester.getCenter(find.byKey(const ValueKey<String>('assistive_radial_panel')));
      final item0Center = tester.getCenter(find.byKey(const ValueKey<String>('assistive_radial_item_0')));
      expect((item0Center - stageCenter).distance, closeTo(kAssistiveRadialRadius, 1.0));
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
