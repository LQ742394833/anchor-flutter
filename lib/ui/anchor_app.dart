import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/store/workbench_state.dart';
import 'package:anchor_mobile/ui/sheets/search_sheet.dart';
import 'package:anchor_mobile/ui/sheets/settings_sheet.dart';
import 'package:anchor_mobile/ui/sheets/sync_sheet.dart';
import 'package:anchor_mobile/ui/tabs/knowledge_tab.dart';
import 'package:anchor_mobile/ui/tabs/notes_tab.dart';
import 'package:anchor_mobile/ui/tabs/review_tab.dart';
import 'package:anchor_mobile/ui/tabs/schedule_tab.dart';
import 'package:anchor_mobile/ui/tabs/tasks_tab.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class AnchorApp extends ConsumerStatefulWidget {
  const AnchorApp({super.key});

  @override
  ConsumerState<AnchorApp> createState() => _AnchorAppState();
}

class _AnchorAppState extends ConsumerState<AnchorApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(workbenchProvider.notifier).init());
  }

  @override
  Widget build(BuildContext context) {
    // v1.9.4：只订阅主题 / 字号真正用到的 4 个字段（记录按值比较），
    // 开关「本地待办提醒 / 触感反馈」等无关偏好变化不再重建 MaterialApp 与整棵树，
    // 修复设置页开关切换卡顿。触感总开关由 WorkbenchNotifier.updateUiPrefs 同步。
    final style = ref.watch(workbenchProvider.select((s) => (
      s.uiPrefs.themeMode,
      s.uiPrefs.skinId,
      s.uiPrefs.accentId,
      s.uiPrefs.fontScale,
    )));
    final prefs = UiPrefs(
      themeMode: style.$1,
      skinId: style.$2,
      accentId: style.$3,
      fontScale: style.$4,
    );
    // Toast 提到 MaterialApp.builder 层：设置页 / 文档页等 push 出来的全屏路由与底部抽屉
    // 都能看到 Toast，否则 Toast 留在 AnchorShell 的 Stack 里会被新路由盖住。
    final toast = ref.watch(workbenchProvider.select((s) => s.toast));

    return MaterialApp(
      title: 'Anchor',
      debugShowCheckedModeBanner: false,
      themeMode: resolveThemeMode(prefs.themeMode),
      theme: buildAnchorThemeData(prefs: prefs, brightness: Brightness.light),
      darkTheme: buildAnchorThemeData(prefs: prefs, brightness: Brightness.dark),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(prefs.textScaleFactor),
          ),
          child: Stack(
            children: [
              child ?? const SizedBox.shrink(),
              AnchorToastOverlay(
                toast: toast,
                onDismiss: () => ref.read(workbenchProvider.notifier).dismissToast(),
              ),
            ],
          ),
        );
      },
      home: const AnchorShell(),
    );
  }
}

class AnchorShell extends ConsumerStatefulWidget {
  const AnchorShell({super.key});

  @override
  ConsumerState<AnchorShell> createState() => _AnchorShellState();
}

class _AnchorShellState extends ConsumerState<AnchorShell>
    with WidgetsBindingObserver {
  Timer? _midnightTimer;
  Timer? _updateCheckTimer;

  /// 底部滑块是否已进入「可动画」状态：首帧为 false（瞬时落位到当前页签），
  /// 用户第一次切换页签后置 true，之后才播放滑动动画（v1.9.5）。
  bool _tabIndicatorReady = false;

  /// 当前页签（壳层局部状态，v1.9.1 卡顿修复）。
  ///
  /// 为什么不放回 `uiPrefs`：`uiPrefs` 一旦变化，`AnchorApp` 会重建 MaterialApp 与主题、
  /// 壳层与 5 个页签全部重算，切页签就掉帧。这里只在壳层 setState 局部重建，
  /// 页签名仍由 [WorkbenchNotifier.saveActiveTab] 异步落盘，下次冷启动照常恢复。
  AnchorTab? _activeTab;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnightRefresh();
    _scheduleSilentUpdateCheck();
    // v1.9.5：首帧空闲时预热提醒服务（时区数据解析 + 通知插件初始化），
    // 避免首次点击「本地待办提醒」开关时才在主 isolate 做初始化造成卡顿
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(workbenchProvider.notifier).warmUpServices();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    _updateCheckTimer?.cancel();
    super.dispose();
  }

  /// 启动后 2 秒静默检查更新：命中新版本（未被忽略且有下载地址）时跳转到设置「关于锚点」页，
  /// 「检测新版本」行出现红点并展开更新卡；**不自动下载**，用户可点「下载并安装」或「暂不更新」（v1.9.4）。
  /// 离线 / 限流 / 未发布 Release / 已忽略版本均静默跳过，不打扰用户。
  void _scheduleSilentUpdateCheck() {
    if (!Platform.isAndroid) return;
    _updateCheckTimer?.cancel();
    _updateCheckTimer = Timer(const Duration(seconds: 2), () async {
      try {
        final res = await AppUpdater().checkForUpdate();
        if (!mounted || !res.available || res.downloadUrl.isEmpty) return;
        final ignored = ref.read(workbenchProvider).uiPrefs.ignoredUpdateVersion;
        if (ignored == res.latestVersion) return;
        final navigator = Navigator.of(context);
        // 避免重复压栈（例如检查期间用户已手动打开设置页 / 已有弹层）
        if (navigator.canPop()) return;
        await navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => SettingsSheet(openAbout: true, initialUpdate: res),
          ),
        );
      } catch (_) {
        // 静默检查失败（离线 / 网络错误）：忽略
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(workbenchProvider.notifier).onAppResumed());
    }
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 2);
    final delay = nextMidnight.difference(now);
    _midnightTimer = Timer(delay, () {
      ref.read(workbenchProvider.notifier).refreshToday();
      _scheduleMidnightRefresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;

    // v1.9.5：初始化未完成时不挂载壳层，先展示品牌过渡页。
    // 根因：壳层不等 initialized 就渲染，第一帧用默认页签建好底部指示器与 5 个页签，
    // 等本地偏好读回后再把指示器滑到持久化页签，肉眼可见「从日程滑到知识库」。
    if (!state.initialized) {
      return _StartupTransition(skinId: state.uiPrefs.skinId, lang: state.uiPrefs.lang);
    }

    // 首次构建取持久化偏好里的上次页签；之后由壳层 _activeTab 接管，不再经过 provider
    final activeTab = _activeTab ??= state.uiPrefs.activeTab;

    final tabMetas = <({AnchorTab tab, String label, IconData icon})>[
      (tab: AnchorTab.tasks, label: s.tabTasks, icon: LucideIcons.circleCheck),
      (tab: AnchorTab.schedule, label: s.tabSchedule, icon: LucideIcons.calendarDays),
      (tab: AnchorTab.knowledge, label: s.tabKnowledge, icon: LucideIcons.bookOpen),
      (tab: AnchorTab.notes, label: s.tabNotes, icon: LucideIcons.lightbulb),
      (tab: AnchorTab.review, label: s.tabReview, icon: LucideIcons.chartColumn),
    ];

    final currentMeta = tabMetas.firstWhere((m) => m.tab == activeTab);
    final indicator = state.syncIndicator;

    final (Color dotColor, String pillText) = switch (indicator.kind) {
      SyncIndicatorKind.syncing => (t.statusSky, s.syncSyncing),
      SyncIndicatorKind.unconfigured => (t.statusGray, s.syncUnconfigured),
      SyncIndicatorKind.error => (t.statusRed, s.syncError),
      SyncIndicatorKind.pending => (t.statusOrange, s.syncPending(indicator.pendingCount)),
      SyncIndicatorKind.unsynced => (t.statusGray, s.syncUnsynced),
      SyncIndicatorKind.stale => (t.statusOrange, s.syncStale),
      SyncIndicatorKind.synced => (t.statusGreen, s.syncSynced),
    };

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topBarHeight = MediaQuery.of(context).padding.top + kToolbarHeight;

    return Scaffold(
      backgroundColor: t.canvas,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: t.glass.withValues(alpha: isDark ? 0.62 : 0.78),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? Colors.white.withValues(alpha: 0.08) : t.hairlineSoft,
                    width: 0.6,
                  ),
                ),
              ),
            ),
          ),
        ),
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: t.accent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(currentMeta.icon, size: 16, color: t.accentInk),
            ),
            const SizedBox(width: 9),
            Text(
              currentMeta.label,
              style: TextStyle(color: t.text1, fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => showAnchorSheet<void>(
                context: context,
                builder: (_) => const SyncSheet(),
              ),
              child: indicator.kind == SyncIndicatorKind.synced
                  ? Padding(
                      padding: const EdgeInsets.all(6),
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                      ),
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: t.bgSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: t.hairlineSoft),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            pillText,
                            style: TextStyle(color: t.text2, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: s.search,
            onPressed: () => showAnchorSheet<void>(
              context: context,
              builder: (_) => const SearchSheet(),
            ),
            icon: Icon(LucideIcons.search, size: 19, color: t.text2),
          ),
          IconButton(
            tooltip: s.syncNow,
            onPressed: state.syncing
                ? null
                : () {
                    if (!state.syncConfig.isConfigured) {
                      showAnchorSheet<void>(
                        context: context,
                        builder: (_) => const SyncSheet(),
                      );
                    } else {
                      unawaited(notifier.syncNow());
                    }
                  },
            icon: state.syncing
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: t.accent),
                  )
                : Icon(LucideIcons.refreshCw, size: 19, color: t.text2),
          ),
          IconButton(
            tooltip: s.settings,
            // v1.9.1：设置页改为全屏页（push 新路由），不再用底部抽屉
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(builder: (_) => const SettingsSheet()),
            ),
            icon: Icon(LucideIcons.settings, size: 19, color: t.text2),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          // Signature nautical bathymetric contour wave background
          Positioned.fill(
            child: AnchorContourBackground(skinId: state.uiPrefs.skinId),
          ),

          Padding(
            padding: EdgeInsets.only(top: topBarHeight),
            child: IndexedStack(
              index: activeTab.index,
              children: const [
                TasksTab(),
                ScheduleTab(),
                KnowledgeTab(),
                NotesTab(),
                ReviewTab(),
              ],
            ),
          ),

          // Floating Liquid Glass 5-tab bottom capsule (matches PWA .m-floating-tabbar)
          Positioned(
            left: 14,
            right: 14,
            bottom: MediaQuery.of(context).padding.bottom + 10,
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(28),
              blur: 22,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: SizedBox(
                height: 54,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final tabWidth = box.maxWidth / tabMetas.length;
                    return Stack(
                      children: [
                        // 滑动指示器：对齐 PWA 的 420ms 弹性曲线滑块，而不是各页签各自高亮
                        // v1.9.5：首帧落位瞬时（不播动画），避免首帧宽度未定时滑块从左侧滑出
                        _TabIndicator(
                          left: tabWidth * activeTab.index,
                          width: tabWidth,
                          isDark: isDark,
                          animate: _tabIndicatorReady,
                        ),
                        Row(
                          children: tabMetas.map((m) {
                            final selected = m.tab == activeTab;
                            return Expanded(
                              child: PressableScale(
                                pressedScale: 0.90,
                                onTap: () {
                                  if (_activeTab == m.tab) return;
                                  setState(() {
                                    _tabIndicatorReady = true;
                                    _activeTab = m.tab;
                                  });
                                  // 只落盘页签名，不写 uiPrefs，避免整树重建
                                  unawaited(notifier.saveActiveTab(m.tab));
                                },
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      m.icon,
                                      size: 19,
                                      color: selected ? t.accent : t.text3,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      m.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: selected ? t.accent : t.text3,
                                        fontSize: 10.5,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),

        ],
      ),
    );
  }
}

/// 底部 5 页签滑动指示器（v1.9.5 抽出）。
///
/// [animate] 为 false 时用瞬时 `Positioned` 落位，首帧不播放从 0 滑到当前页签的动画；
/// 为 true 时用 `AnimatedPositioned`（320ms easeOutCubic，对齐 PWA 的弹性滑块）。
class _TabIndicator extends StatelessWidget {
  const _TabIndicator({
    required this.left,
    required this.width,
    required this.isDark,
    required this.animate,
  });

  final double left;
  final double width;
  final bool isDark;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final decoration = BoxDecoration(
      color: t.accentSoft.withValues(alpha: isDark ? 0.32 : 0.22),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: isDark ? Colors.white.withValues(alpha: 0.16) : t.accent.withValues(alpha: 0.28),
        width: 0.8,
      ),
    );
    if (!animate) {
      return Positioned(
        left: left,
        top: 0,
        bottom: 0,
        width: width,
        child: DecoratedBox(decoration: decoration),
      );
    }
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      left: left,
      top: 0,
      bottom: 0,
      width: width,
      child: DecoratedBox(decoration: decoration),
    );
  }
}

/// 首次启动过渡页（v1.9.5）：在 `WorkbenchNotifier.init()` 读本地数据期间展示，
/// 品牌图标 + 应用名 + 淡入 + loading 指示器，取代原先的「先挂壳层再跳页签」的闪烁。
class _StartupTransition extends StatefulWidget {
  const _StartupTransition({required this.skinId, required this.lang});

  final String skinId;
  final String lang;

  @override
  State<_StartupTransition> createState() => _StartupTransitionState();
}

class _StartupTransitionState extends State<_StartupTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = AnchorStrings(widget.lang);
    return Scaffold(
      backgroundColor: t.canvas,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnchorContourBackground(skinId: widget.skinId),
          ),
          Center(
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [
                        BoxShadow(color: Color(0x40000000), blurRadius: 26, offset: Offset(0, 10)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/app_icon.png',
                        width: 76,
                        height: 76,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Anchor ${s.appName}',
                    style: TextStyle(color: t.text1, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.t('正在载入本地数据…', 'Loading local data…'),
                    style: TextStyle(color: t.text3, fontSize: 12.5),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: t.accent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
