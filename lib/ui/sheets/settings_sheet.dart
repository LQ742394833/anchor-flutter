import 'dart:io';

import 'package:anchor_mobile/domain/changelog.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/sheets/sync_sheet.dart';
import 'package:anchor_mobile/ui/sheets/trash_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 设置子页：v1.9.0 起「更新日志」并入「关于锚点」页，不再作为独立子页。
enum _SettingsPage { main, theme, font, storage, about }

/// 设置页（v1.9.1 起改为全屏页）：
///
/// 职责：
/// - 以 `Navigator.push(MaterialPageRoute)` 方式推入的全屏页面，替代 v1.9.0 的底部抽屉；
/// - 顶部固定 header（左方形圆角关闭/返回按钮 + 居中标题），内容区为隐藏滚动条的 `ListView`；
/// - 主列表 → 二级页（主题/字体/存储/关于）通过页内 `_page` 状态切换，不额外压栈；
/// - 「远程同步设置」「回收站」仍以底部抽屉浮于本页之上，关闭后回到设置页。
///
/// 协作对象：`anchor_app.dart`（顶部设置按钮 push 本页）、`sync_sheet.dart` / `trash_sheet.dart`（子弹层）、
/// `liquid_glass.dart`（`AnchorSquareIconButton` 方形圆角图标按钮）。
class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({
    super.key,
    this.openAbout = false,
    this.autoStartUpdate = false,
    this.initialUpdate,
  });

  /// 是否直接进入「关于锚点」子页（启动时命中新版本自动跳转用）
  final bool openAbout;

  /// 是否在打开后自动开始下载安装（配合 [initialUpdate] 使用，只触发一次）
  final bool autoStartUpdate;

  /// 启动时静默检查到的更新结果；由调用方传入，避免设置页再查一次或漏查
  final UpdateCheckResult? initialUpdate;

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  _SettingsPage _page = _SettingsPage.main;
  ({int docsCount, int docsBytes, int blobsCount, int blobsBytes})? _cacheStats;
  bool _checkingUpdate = false;
  double? _downloadProgress;
  UpdateCheckResult? _latestUpdate;
  String? _updateMessage;
  /// 历史版本列表中展开的版本号（null 表示全部折叠）
  String? _expandedVersion;
  /// 「关于锚点」页底部的「历史版本」折叠入口是否展开（默认折叠，只展示当前版本/更新卡）
  bool _historyExpanded = false;
  /// 自动升级是否已触发过（保证只触发一次）
  bool _autoUpdateTriggered = false;

  @override
  void initState() {
    super.initState();
    final preset = widget.initialUpdate;
    if (widget.openAbout) {
      // 启动自动更新直达：直接落在「关于锚点」页
      _page = _SettingsPage.about;
    }
    if (preset != null) {
      // 调用方已检查过更新：直接复用结果，不再重复请求
      _latestUpdate = preset;
    }
    _loadStats();
    if (preset == null) {
      _silentCheckUpdate();
    } else if (widget.autoStartUpdate &&
        Platform.isAndroid &&
        preset.available &&
        preset.downloadUrl.isNotEmpty) {
      // 首帧后再触发下载安装（此时 context / ref 已就绪），只触发一次
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _autoUpdateTriggered) return;
        _autoUpdateTriggered = true;
        final s = AnchorStrings(ref.read(workbenchProvider).uiPrefs.lang);
        _onDownloadAndInstall(s);
      });
    }
  }

  /// 静默检查更新（仅 Android）：抽屉打开时问一次，有新版本就点亮「关于锚点」红点并展示升级卡；
  /// 失败静默忽略（离线 / 限流 / 未发布 Release 都不打扰用户）。
  Future<void> _silentCheckUpdate() async {
    if (!Platform.isAndroid) return;
    try {
      final res = await AppUpdater().checkForUpdate();
      if (!mounted || !res.available) return;
      final ignored = ref.read(workbenchProvider).uiPrefs.ignoredUpdateVersion;
      if (ignored == res.latestVersion) return;
      setState(() => _latestUpdate = res);
    } catch (_) {
      // 静默失败：不弹错，等待用户手动点「检查更新」
    }
  }

  Future<void> _loadStats() async {
    final st = await ref.read(localStorageProvider).getCacheStats();
    if (mounted) setState(() => _cacheStats = st);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final notifier = ref.read(workbenchProvider.notifier);
    final prefs = state.uiPrefs;
    final s = AnchorStrings(prefs.lang);
    final t = context.tokens;

    final pageTitle = switch (_page) {
      _SettingsPage.main => s.settings,
      _SettingsPage.theme => s.t('主题设置', 'Theme Settings'),
      _SettingsPage.font => s.t('字体设置', 'Font Settings'),
      _SettingsPage.storage => s.t('存储空间', 'Storage'),
      _SettingsPage.about => s.setAbout,
    };

    return Scaffold(
      backgroundColor: t.canvas,
      // 全屏设置页：顶部安全区由 AppBar 自动处理；内容区 ListView 隐藏滚动条
      appBar: AppBar(
        backgroundColor: t.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: _page == _SettingsPage.main
                ? AnchorSquareIconButton(
                    icon: LucideIcons.x,
                    tooltip: s.close,
                    onTap: () => Navigator.of(context).pop(),
                  )
                : AnchorSquareIconButton(
                    icon: LucideIcons.chevronLeft,
                    tooltip: s.t('返回', 'Back'),
                    onTap: () => setState(() => _page = _SettingsPage.main),
                  ),
          ),
        ),
        title: Text(
          pageTitle,
          style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: t.hairlineSoft),
        ),
      ),
      body: ScrollConfiguration(
        // 去掉 Android 默认的滚动条与 overscroll 光晕，滑动更干净
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false, overscroll: false),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: switch (_page) {
            _SettingsPage.main => _buildMainList(context, state, notifier, s),
            _SettingsPage.theme => _buildThemePage(context, state, notifier, s),
            _SettingsPage.font => _buildFontPage(context, state, notifier, s),
            _SettingsPage.storage => _buildStoragePage(context, notifier, s),
            _SettingsPage.about => _buildAboutPage(context, s),
          },
        ),
      ),
    );
  }

  List<Widget> _buildMainList(
    BuildContext context,
    dynamic state,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final prefs = state.uiPrefs;
    final syncCfg = state.syncConfig;
    final skinMeta = kPoeticSkins.firstWhere(
      (k) => k.id == prefs.skinId,
      orElse: () => kPoeticSkins.first,
    );
    final modeLabel = switch (prefs.themeMode) {
      'light' => s.setModeLight,
      'dark' => s.setModeDark,
      _ => s.t('自动', 'Auto'),
    };
    final fontLabel = switch (prefs.fontScale) {
      'sm' => s.t('小', 'Small'),
      'lg' => s.t('大', 'Large'),
      'xl' => s.t('特大', 'XL'),
      _ => s.t('标准', 'Medium'),
    };
    final trashCount = state.workspace.tasks.where((e) => !e.isActive).length +
        state.workspace.notes.where((e) => !e.isActive).length;
    final totalCache = _cacheStats == null
        ? '…'
        : _formatBytes(_cacheStats!.docsBytes + _cacheStats!.blobsBytes);

    return [
      // 第 1 组：外观（主题 / 字体 / 语言）
      _SectionLabel(s.t('外观', 'Appearance')),
      _GroupCard(children: [
        _NavRow(
          icon: LucideIcons.palette,
          tint: const Color(0xFFD2AA6B),
          title: s.t('主题设置', 'Theme Settings'),
          value: '$modeLabel · ${prefs.lang == 'en' ? skinMeta.enName : skinMeta.zhName}',
          onTap: () => setState(() => _page = _SettingsPage.theme),
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.type,
          tint: const Color(0xFF4A9BFF),
          title: s.t('字体设置', 'Font Settings'),
          value: fontLabel,
          onTap: () => setState(() => _page = _SettingsPage.font),
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.languages,
          tint: const Color(0xFF57C08A),
          title: s.setLanguage,
          value: prefs.lang == 'en' ? 'English' : '简体中文',
          onTap: () => notifier.updateUiPrefs(
            (p) => p.copyWith(lang: p.lang == 'en' ? 'zh' : 'en'),
          ),
        ),
      ]),
      const SizedBox(height: 18),

      // 第 2 组：系统（提醒开关 / 触感开关 / 同步）
      _SectionLabel(s.t('系统', 'System')),
      _GroupCard(children: [
        _SwitchRow(
          icon: LucideIcons.bell,
          tint: const Color(0xFFE0AE60),
          title: s.t('本地待办提醒', 'Local Reminders'),
          checked: prefs.remindersEnabled,
          onChanged: (next) {
            // 关闭前先震动一下让用户有感知；开启时由 HapticTap 读最新状态
            if (!next) HapticTap.tap();
            notifier.toggleReminders(next);
          },
        ),
        _SwitchRow(
          divider: true,
          icon: LucideIcons.vibrate,
          tint: const Color(0xFFA98BD6),
          title: s.t('触感反馈', 'Haptic Feedback'),
          checked: prefs.hapticsEnabled,
          onChanged: (next) {
            // 切换本身按目标值给一次反馈：先同步全局开关再触发，开启时能立刻感知，关闭时不震
            HapticTap.setEnabled(next);
            if (next) HapticTap.tap();
            notifier.updateUiPrefs((p) => p.copyWith(hapticsEnabled: next));
          },
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.cloud,
          tint: const Color(0xFF6FA8DC),
          title: '${syncProviderLabel(syncCfg.provider)} ${s.t('同步设置', 'Sync')}',
          value: syncCfg.isConfigured ? '${syncCfg.repo} · ${syncCfg.branch}' : s.t('尚未配置', 'Not set'),
          onTap: () {
            // 全屏设置页上直接浮出同步抽屉，关闭后回到设置页（不再 pop 设置页）
            showAnchorSheet<void>(
              context: context,
              builder: (_) => const SyncSheet(),
            );
          },
        ),
      ]),
      const SizedBox(height: 18),

      // 第 3 组：数据（存储 / 回收站 / 备份）
      _SectionLabel(s.t('数据', 'Data')),
      _GroupCard(children: [
        _NavRow(
          icon: LucideIcons.database,
          tint: const Color(0xFF8094A4),
          title: s.t('存储空间', 'Storage'),
          value: totalCache,
          onTap: () {
            _loadStats();
            setState(() => _page = _SettingsPage.storage);
          },
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.rotateCcw,
          tint: const Color(0xFFEC7872),
          title: s.t('回收站', 'Trash'),
          value: trashCount > 0 ? s.t('$trashCount 条', '$trashCount items') : s.t('空', 'Empty'),
          onTap: () {
            // 同理：回收站抽屉浮在当前设置页之上，关闭后仍停留在设置页
            showAnchorSheet<void>(
              context: context,
              builder: (_) => const TrashSheet(),
            );
          },
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.download,
          tint: const Color(0xFFD2AA6B),
          title: s.t('导出备份', 'Export Backup'),
          value: s.t('JSON · 不含令牌', 'JSON · No token'),
          onTap: () async {
            final json = notifier.exportBackupJson();
            await Clipboard.setData(ClipboardData(text: json));
            notifier.showToast(s.t('已复制工作区 JSON 备份（不含令牌）', 'Copied JSON backup (no token)'));
          },
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.upload,
          tint: const Color(0xFFD2AA6B),
          title: s.t('从备份恢复', 'Restore Backup'),
          value: s.t('LWW 合并本机数据', 'Merge via LWW'),
          onTap: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (data?.text != null && data!.text!.trim().isNotEmpty) {
              await notifier.importBackupJson(data.text!);
            } else {
              notifier.showToast(s.t('剪贴板为空，请先复制备份 JSON', 'Clipboard is empty'), isError: true);
            }
          },
        ),
      ]),
      const SizedBox(height: 18),

      // 第 4 组：关于（关于锚点与版本合并成单行，有新版本时右侧带红点）
      _SectionLabel(s.t('关于', 'About')),
      _GroupCard(children: [
        _NavRow(
          icon: LucideIcons.info,
          tint: const Color(0xFF8094A4),
          title: s.setAbout,
          value: 'v$kAppVersion',
          dot: _latestUpdate?.available ?? false,
          onTap: () => setState(() => _page = _SettingsPage.about),
        ),
      ]),
    ];
  }

  List<Widget> _buildThemePage(
    BuildContext context,
    dynamic state,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final prefs = state.uiPrefs;
    final t = context.tokens;

    return [
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.setMode, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: t.bgSubtle,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  children: [
                    ('light', s.setModeLight),
                    ('dark', s.setModeDark),
                    ('system', s.t('自动', 'Auto')),
                  ].map((item) {
                    final sel = prefs.themeMode == item.$1;
                    return Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => notifier.updateUiPrefs((p) => p.copyWith(themeMode: item.$1)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: sel ? t.bgCardSolid : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            item.$2,
                            style: TextStyle(
                              color: sel ? t.text1 : t.text3,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: t.hairlineSoft),

        // 2-column Poetic Skins grid (matches PWA SettingsSheet)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.setSkin, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                s.t('与 PC 端一致，共 11 套', '11 poetic skins aligned with Anchor PC'),
                style: TextStyle(color: t.text3, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 3.1,
                ),
                itemCount: kPoeticSkins.length,
                itemBuilder: (_, i) {
                  final skin = kPoeticSkins[i];
                  final active = prefs.skinId == skin.id;
                  final previewB = skin.polarity == 'dark' ? Brightness.dark : Brightness.light;
                  final prev = resolveAnchorTokens(skinId: skin.id, brightness: previewB);
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      final nextMode = skin.polarity == 'dark'
                          ? 'dark'
                          : skin.polarity == 'light'
                              ? 'light'
                              : prefs.themeMode;
                      notifier.updateUiPrefs((p) => p.copyWith(skinId: skin.id, themeMode: nextMode));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: t.bgSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: active ? t.accent : t.hairline,
                          width: active ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: prev.canvas,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: prev.line),
                            ),
                            alignment: Alignment.bottomRight,
                            child: Container(
                              width: 11,
                              height: 11,
                              margin: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: prev.accent,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              prefs.lang == 'en' ? skin.enName : skin.zhName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? t.accent : t.text1,
                                fontSize: 12.5,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        Divider(height: 1, color: t.hairlineSoft),

        // 5 Accent Colors
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.setAccent, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kAccentMetas.map((ac) {
                  final sel = prefs.accentId == ac.id;
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  final dot = kAnchorAccentPresets['${ac.id}_${isDark ? 'dark' : 'light'}']?.accent ?? t.accent;
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => notifier.updateUiPrefs((p) => p.copyWith(accentId: ac.id)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: sel ? t.accentSoft : t.bgSubtle,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: sel ? t.accent : t.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                          const SizedBox(width: 6),
                          Text(
                            prefs.lang == 'en' ? ac.en : ac.zh,
                            style: TextStyle(
                              color: sel ? t.accent : t.text1,
                              fontSize: 12.5,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ]),
    ];
  }

  List<Widget> _buildFontPage(
    BuildContext context,
    dynamic state,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final prefs = state.uiPrefs;
    final t = context.tokens;

    return [
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.setFontScale, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Row(
                children: [('sm', '小'), ('md', '标准'), ('lg', '大'), ('xl', '特大')].map((f) {
                  final sel = prefs.fontScale == f.$1;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => notifier.updateUiPrefs((p) => p.copyWith(fontScale: f.$1)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: sel ? t.accentSoft : t.bgSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: sel ? t.accent : t.hairline),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            f.$2,
                            style: TextStyle(
                              color: sel ? t.accent : t.text2,
                              fontSize: 13,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ]),
      const SizedBox(height: 14),
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t('预览效果', 'Preview'),
                style: TextStyle(color: t.text3, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                s.t(
                  '锚点是一款面向个人工作与知识管理的双端协同工具，所有数据以纯文本 JSON 与 Markdown 存放在你的私人 Git 仓库中。',
                  'Anchor keeps your tasks, notes, and Markdown knowledge base in your own private Git repository.',
                ),
                style: TextStyle(color: t.text1, fontSize: 14.5, height: 1.65),
              ),
            ],
          ),
        ),
      ]),
    ];
  }

  List<Widget> _buildStoragePage(
    BuildContext context,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final st = _cacheStats;
    final storage = ref.read(localStorageProvider);

    return [
      _GroupCard(children: [
        _StorageRow(
          divider: false,
          icon: LucideIcons.fileText,
          title: s.t('Markdown 文档缓存', 'Markdown Doc Cache'),
          desc: s.t('已缓存 ${st?.docsCount ?? 0} 篇（清除时自动保留未推送的本地修改）', '${st?.docsCount ?? 0} docs cached (dirty edits preserved)'),
          size: _formatBytes(st?.docsBytes ?? 0),
          onClear: () async {
            final n = await storage.clearCleanDocCache();
            await _loadStats();
            notifier.showToast(s.t('已清理 $n 篇文档缓存', 'Cleared $n cached docs'));
          },
        ),
        _StorageRow(
          icon: LucideIcons.image,
          title: s.t('PDF 与二进制缓存', 'PDF & Binary Cache'),
          desc: s.t('已缓存 ${st?.blobsCount ?? 0} 个文件，清除后下次打开自动重新拉取', '${st?.blobsCount ?? 0} files cached'),
          size: _formatBytes(st?.blobsBytes ?? 0),
          onClear: () async {
            final n = await storage.clearBlobCache();
            await _loadStats();
            notifier.showToast(s.t('已清理 $n 个二进制缓存', 'Cleared $n cached blobs'));
          },
        ),
      ]),
    ];
  }

  Future<void> _onCheckUpdate(AnchorStrings s) async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
      _latestUpdate = null;
    });
    try {
      final res = await AppUpdater().checkForUpdate();
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _latestUpdate = res;
        _updateMessage = res.available
            ? s.t('发现新版本 v${res.latestVersion}（来源：${res.source}）', 'New version v${res.latestVersion} available')
            : s.t('当前已是最新版本 v$kAppVersion', 'Already up to date (v$kAppVersion)');
      });
      if (res.available && Platform.isAndroid && res.downloadUrl.isNotEmpty && mounted) {
        final ok = await showAnchorConfirm(
          context: context,
          title: s.t('发现新版本 v${res.latestVersion}', 'New Version v${res.latestVersion}'),
          message: res.releaseNotes.trim().isNotEmpty
              ? res.releaseNotes.trim()
              : s.t('当前版本 v$kAppVersion，是否立即下载并覆盖安装？', 'Download and install v${res.latestVersion} now?'),
          confirmLabel: s.t('立即更新', 'Update Now'),
          cancelLabel: s.cancel,
        );
        if (ok && mounted) {
          await _onDownloadAndInstall(s);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _updateMessage = s.t('检查更新失败：$e', 'Update check failed: $e');
      });
    }
  }

  Future<void> _onDownloadAndInstall(AnchorStrings s) async {
    final url = _latestUpdate?.downloadUrl ?? '';
    if (url.isEmpty || _downloadProgress != null) return;
    setState(() => _downloadProgress = 0.0);
    try {
      await AppUpdater().downloadAndInstallApk(
        url,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _updateMessage = s.t('下载完成，已调起系统安装器', 'Downloaded, installer launched');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _updateMessage = s.t('下载或安装失败：$e', 'Download/install failed: $e');
        });
      }
    }
  }

  List<Widget> _buildAboutPage(BuildContext context, AnchorStrings s) {
    final t = context.tokens;
    final current = getCurrentChangelog(kAppVersion);
    return [
      // 品牌头：真实应用图标 + 应用名 + 当前版本
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 6, 0, 18),
        child: Column(
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                boxShadow: const [
                  BoxShadow(color: Color(0x38000000), blurRadius: 22, offset: Offset(0, 8)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.asset(
                  'assets/app_icon.png',
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Anchor ${s.appName}',
              style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              'v$kAppVersion',
              style: TextStyle(color: t.text3, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),

      // 版本与更新：有新版时展示强调卡（红点 + 建议更新 + 检查更新 / 下载并安装）
      _SectionLabel(s.t('版本与更新', 'Version & Updates')),
      if (_latestUpdate != null && _latestUpdate!.available)
        _buildUpdateCard(context, s)
      else
        _GroupCard(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Platform.isAndroid
                            ? s.t('从 GitHub Releases 下载安装包覆盖安装', 'Download from GitHub Releases to upgrade')
                            : s.t('当前平台仅支持查看更新日志', 'Changelog available on this platform'),
                        style: TextStyle(color: t.text1, fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        current == null
                            ? '${s.t('当前版本', 'Current version')} v$kAppVersion'
                            : '${s.t('当前版本', 'Current version')} v$kAppVersion · ${current.title}',
                        style: TextStyle(color: t.text3, fontSize: 11.5, height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (Platform.isAndroid)
                  ScaleOnPress(
                    enabled: !_checkingUpdate,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: t.text1,
                        side: BorderSide(color: t.hairline),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: _checkingUpdate ? null : () => _onCheckUpdate(s),
                      icon: _checkingUpdate
                          ? SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2, color: t.text1),
                            )
                          : const Icon(LucideIcons.refreshCw, size: 12),
                      label: Text(
                        _checkingUpdate ? s.t('检查中', 'Checking') : s.t('检查更新', 'Check'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ]),

      if (_updateMessage != null && !(_latestUpdate?.available ?? false)) ...[
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            _updateMessage!,
            style: TextStyle(color: _latestUpdate?.available ?? false ? t.accent : t.text3, fontSize: 12),
          ),
        ),
      ],

      const SizedBox(height: 6),

      // 历史版本默认折叠：只留一行不显眼的小字入口，展开后才渲染完整历史（当前版本带圆点标记）
      Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _historyExpanded = !_historyExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _historyExpanded
                      ? s.t('收起 · 历史版本', 'Less · Version History')
                      : s.t('更多 · 历史版本', 'More · Version History'),
                  style: TextStyle(color: t.text4, fontSize: 11.5, fontWeight: FontWeight.w500),
                ),
                const SizedBox(width: 2),
                Icon(
                  _historyExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 13,
                  color: t.text4,
                ),
              ],
            ),
          ),
        ),
      ),

      if (_historyExpanded) ...[
        const SizedBox(height: 10),
        _SectionLabel(s.t('历史版本', 'Version History')),
        ...kChangelog.map((entry) => _buildChangelogEntry(context, entry, s)),
      ],

      const SizedBox(height: 18),
      Center(
        child: Text(
          s.t('© 2026 Anchor · 与 PC 端 v1.8.3 数据互通', '© 2026 Anchor · Data compatible with PC v1.8.3'),
          style: TextStyle(color: t.text4, fontSize: 11.5),
        ),
      ),
      const SizedBox(height: 8),
    ];
  }

  /// 新版本强调卡：红点 + 版本号 + 「建议更新」标签 + 更新内容 + 进度条 / 两按钮
  Widget _buildUpdateCard(BuildContext context, AnchorStrings s) {
    final t = context.tokens;
    final upd = _latestUpdate!;
    final notes = upd.releaseNotes.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: BoxDecoration(
        color: t.accentSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.t('发现新版本 v${upd.latestVersion}', 'New version v${upd.latestVersion} found'),
                  style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: t.accent),
                ),
                child: Text(
                  s.t('建议更新', 'Recommended'),
                  style: TextStyle(color: t.accent, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              notes.length > 400 ? notes.substring(0, 400) : notes,
              style: TextStyle(color: t.text2, fontSize: 12, height: 1.6),
            ),
          ],
          if (_updateMessage != null) ...[
            const SizedBox(height: 8),
            Text(_updateMessage!, style: TextStyle(color: t.text3, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          if (_downloadProgress != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _downloadProgress,
                minHeight: 8,
                backgroundColor: t.bgSubtle,
                valueColor: AlwaysStoppedAnimation<Color>(t.accent),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${((_downloadProgress ?? 0) * 100).toStringAsFixed(0)}%',
              style: TextStyle(color: t.text3, fontSize: 12),
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: t.text1,
                      side: BorderSide(color: t.line),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: _checkingUpdate ? null : () => _onCheckUpdate(s),
                    icon: _checkingUpdate
                        ? SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2, color: t.text1),
                          )
                        : const Icon(LucideIcons.refreshCw, size: 13),
                    label: Text(
                      _checkingUpdate ? s.t('检查中', 'Checking') : s.t('检查更新', 'Check'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ScaleOnPress(
                    enabled: Platform.isAndroid && upd.downloadUrl.isNotEmpty,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: t.accent,
                        foregroundColor: t.accentInk,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: Platform.isAndroid && upd.downloadUrl.isNotEmpty
                          ? () => _onDownloadAndInstall(s)
                          : null,
                      icon: const Icon(LucideIcons.download, size: 13),
                      label: Text(
                        s.t('下载并安装', 'Download & Install'),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// 单个历史版本折叠卡：当前版本带圆点，展开显示该版本标题与逐条变更
  Widget _buildChangelogEntry(BuildContext context, ChangelogEntry entry, AnchorStrings s) {
    final t = context.tokens;
    final isCurrent = entry.version == kAppVersion;
    final expanded = _expandedVersion == entry.version;
    final items = entry.items
        .map(
          (it) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: it.type == 'feat'
                        ? t.accentSoft
                        : it.type == 'fix'
                            ? t.statusRedSoft
                            : t.bgSubtle,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    kChangelogTypeLabel[it.type] ?? it.type,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: it.type == 'feat'
                          ? t.accent
                          : it.type == 'fix'
                              ? t.statusRed
                              : t.text3,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    it.text,
                    style: TextStyle(color: t.text2, fontSize: 12, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        )
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressableScale(
        onTap: () => setState(() => _expandedVersion = expanded ? null : entry.version),
        pressedScale: 0.99,
        child: Container(
          decoration: context.cardTokens.decoration(radius: 14, small: true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    if (isCurrent) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      'v${entry.version}',
                      style: TextStyle(
                        color: isCurrent ? t.accent : t.text1,
                        fontSize: 13.5,
                        fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isCurrent
                            ? '${s.t('当前版本', 'Current')} · ${entry.date}'
                            : entry.date,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.text3, fontSize: 11.5),
                      ),
                    ),
                    Icon(
                      expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 15,
                      color: t.text4,
                    ),
                  ],
                ),
              ),
              CollapsibleChildren(
                expanded: expanded,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Divider(height: 1, color: t.hairlineSoft),
                      const SizedBox(height: 10),
                      Text(
                        entry.title,
                        style: TextStyle(color: t.text1, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      ...items,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 分组标签：对齐 PWA `.m-slabel`（11.5px、text3、w600、左缩进 14）
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Text(
        text,
        style: TextStyle(color: t.text3, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// iOS Inset Grouped 分组卡片：立体卡片装饰（渐变纸面 + 描边 + 投影，纯印退平面），圆角 18。
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: context.cardTokens.decoration(radius: 18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 图标底色：按传入色（`--ic`）以 14% 透明度铺底，未传时回落 accentSoft/accent。
class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, this.tint});
  final IconData icon;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = tint ?? t.accent;
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 17, color: c),
    );
  }
}

/// 分组导航行：图标 + 标题 + 右值（可选红点）+ 箭头。
/// 分隔线由相邻行之间的 `_RowDivider` 负责（左缩进 56，对齐 PWA `.m-irow + .m-irow::before`），
/// 首行不画线，由调用方传入 `divider: false`。
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    this.value,
    this.tint,
    this.dot = false,
    this.divider = false,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final Color? tint;

  /// 右侧新版本红点（仅「关于锚点」使用）
  final bool dot;
  final bool divider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // 用 PressableScale 替代 InkWell：整行被不透明 Container 覆盖时 InkWell 的水波纹不可见，
    // 缩放缓动 + 轻触震动才有明确的按压反馈
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Column(
        children: [
          if (divider)
            Padding(
              padding: const EdgeInsets.only(left: 56),
              child: Divider(height: 1, thickness: 0.6, color: t.hairlineSoft),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  _IconBadge(icon: icon, tint: tint),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(color: t.text1, fontSize: 14, fontWeight: FontWeight.w400),
                    ),
                  ),
                  if (value != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        value!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.text3, fontSize: 13),
                      ),
                    ),
                  if (dot) ...[
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5484D),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(LucideIcons.chevronRight, size: 15, color: t.text4),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 分组开关行：图标 + 标题 + iOS 风格开关（触感反馈 / 本地待办提醒，直接切换不进二级页）。
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    this.tint,
    required this.checked,
    required this.onChanged,
    this.divider = false,
  });

  final IconData icon;
  final String title;
  final Color? tint;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressableScale(
      onTap: () => onChanged(!checked),
      pressedScale: 0.98,
      haptics: false, // 开关切换的触感由 onChanged 按目标值显式触发
      child: Column(
        children: [
          if (divider)
            Padding(
              padding: const EdgeInsets.only(left: 56),
              child: Divider(height: 1, thickness: 0.6, color: t.hairlineSoft),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  _IconBadge(icon: icon, tint: tint),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(color: t.text1, fontSize: 14, fontWeight: FontWeight.w400),
                    ),
                  ),
                  // iOS 风格开关：42×25 轨道，21×21 圆钮，开启时滑块右移 17
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    width: 42,
                    height: 25,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: checked ? t.accent : t.bgSubtle,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: checked ? t.accent : t.hairline,
                        width: 0.8,
                      ),
                    ),
                    child: AnimatedAlign(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      alignment: checked ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        width: 21,
                        height: 21,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1)),
                          ],
                        ),
                      ),
                    ),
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

class _StorageRow extends StatelessWidget {
  const _StorageRow({
    required this.icon,
    required this.title,
    required this.desc,
    required this.size,
    this.divider = true,
    required this.onClear,
  });

  final IconData icon;
  final String title;
  final String desc;
  final String size;
  final bool divider;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: divider
          ? BoxDecoration(border: Border(top: BorderSide(color: t.hairlineSoft, width: 0.6)))
          : null,
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: t.bgSubtle, borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 16, color: t.text2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(title, style: TextStyle(color: t.text1, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 6),
                    Text(size, style: TextStyle(color: t.text2, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(desc, style: TextStyle(color: t.text3, fontSize: 11, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: t.text1,
              side: BorderSide(color: t.hairline),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const StadiumBorder(),
            ),
            onPressed: onClear,
            child: const Text('清除', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
