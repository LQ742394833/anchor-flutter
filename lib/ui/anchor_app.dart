import 'dart:async';
import 'dart:ui';

import 'package:anchor_mobile/l10n/strings.dart';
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
          child: child ?? const SizedBox.shrink(),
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnightRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    super.dispose();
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
    final activeTab = state.uiPrefs.activeTab;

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
            onPressed: () => showAnchorSheet<void>(
              context: context,
              builder: (_) => const SettingsSheet(),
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
                child: Row(
                  children: tabMetas.map((m) {
                    final selected = m.tab == activeTab;
                    return Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => notifier.updateUiPrefs(
                          (p) => p.copyWith(activeTab: m.tab),
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          decoration: selected
                              ? BoxDecoration(
                                  color: t.accentSoft.withValues(alpha: isDark ? 0.32 : 0.22),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.16)
                                        : t.accent.withValues(alpha: 0.28),
                                    width: 0.8,
                                  ),
                                )
                              : null,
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
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),

          AnchorToastOverlay(
            toast: state.toast,
            onDismiss: notifier.dismissToast,
          ),
        ],
      ),
    );
  }
}
