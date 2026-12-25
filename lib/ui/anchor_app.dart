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
    final prefs = ref.watch(workbenchProvider.select((s) => s.uiPrefs));
    // Toast 提到 MaterialApp.builder 层：设置页 / 文档页等 push 出来的全屏路由与底部抽屉
    // 都能看到 Toast，否则 Toast 留在 AnchorShell 的 Stack 里会被新路由盖住。
    final toast = ref.watch(workbenchProvider.select((s) => s.toast));
    // 把「触感反馈」开关同步到全局 HapticTap，各调用点无需各自判断
    HapticTap.setEnabled(prefs.hapticsEnabled);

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
  UpdateCheckResult? _availableUpdate;
  double? _updateProgress;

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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    _updateCheckTimer?.cancel();
    super.dispose();
  }

  void _scheduleSilentUpdateCheck() {
    if (!Platform.isAndroid) return;
    _updateCheckTimer?.cancel();
    _updateCheckTimer = Timer(const Duration(seconds: 2), () async {
      try {
        final res = await AppUpdater().checkForUpdate();
        if (!mounted || !res.available || res.downloadUrl.isEmpty) return;
        final ignored = ref.read(workbenchProvider).uiPrefs.ignoredUpdateVersion;
        if (ignored == res.latestVersion) return;
        setState(() => _availableUpdate = res);
      } catch (_) {
        // Silent background check: ignore offline/network errors.
      }
    });
  }

  Future<void> _startBannerUpdate(UpdateCheckResult update) async {
    if (_updateProgress != null) return;
    setState(() => _updateProgress = 0.0);
    try {
      await AppUpdater().downloadAndInstallApk(
        update.downloadUrl,
        onProgress: (p) {
          if (mounted) setState(() => _updateProgress = p);
        },
      );
      if (mounted) {
        setState(() {
          _updateProgress = null;
          _availableUpdate = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _updateProgress = null);
        ref.read(workbenchProvider.notifier).showToast(
              '下载更新失败：$e',
              isError: true,
            );
      }
    }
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
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          left: tabWidth * activeTab.index,
                          top: 0,
                          bottom: 0,
                          width: tabWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.accentSoft.withValues(alpha: isDark ? 0.32 : 0.22),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : t.accent.withValues(alpha: 0.28),
                                width: 0.8,
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: tabMetas.map((m) {
                            final selected = m.tab == activeTab;
                            return Expanded(
                              child: PressableScale(
                                pressedScale: 0.90,
                                onTap: () {
                                  if (_activeTab == m.tab) return;
                                  setState(() => _activeTab = m.tab);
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

          // Floating Liquid Glass Update Banner (auto-shown when newer release is available)
          if (_availableUpdate != null)
            Positioned(
              left: 14,
              right: 14,
              top: topBarHeight + 8,
              child: LiquidGlassSurface(
                borderRadius: BorderRadius.circular(16),
                blur: 20,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.sparkles, size: 17, color: t.accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.t(
                              '发现新版本 v${_availableUpdate!.latestVersion}',
                              'Update v${_availableUpdate!.latestVersion} available',
                            ),
                            style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (_updateProgress == null) ...[
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () {
                              final ver = _availableUpdate!.latestVersion;
                              setState(() => _availableUpdate = null);
                              notifier.updateUiPrefs((p) => p.copyWith(ignoredUpdateVersion: ver));
                            },
                            child: Text(s.t('忽略', 'Ignore'), style: TextStyle(color: t.text3, fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: t.accent,
                              foregroundColor: t.accentInk,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: () => _startBannerUpdate(_availableUpdate!),
                            child: Text(s.t('立即更新', 'Update'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ] else
                          Text(
                            '${((_updateProgress ?? 0) * 100).toStringAsFixed(0)}%',
                            style: TextStyle(color: t.accent, fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    if (_updateProgress != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _updateProgress,
                          minHeight: 5,
                          backgroundColor: t.bgSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

        ],
      ),
    );
  }
}
