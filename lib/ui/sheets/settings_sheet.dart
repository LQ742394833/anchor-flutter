import 'dart:io';

import 'package:anchor_mobile/domain/changelog.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/services/storage_stats.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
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
import 'package:anchor_mobile/ui/widgets/nav_style_preview.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 设置子页：v1.9.0 起「更新日志」并入「关于锚点」页，不再作为独立子页。
enum _SettingsPage { main, theme, navStyle, font, language, storage, about }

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
    this.initialUpdate,
  });

  /// 是否直接进入「关于锚点」子页（启动检测到新版本跳转用）
  final bool openAbout;

  /// 启动时静默检查到的更新结果；由调用方传入，避免设置页再查一次或漏查
  final UpdateCheckResult? initialUpdate;

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  _SettingsPage _page = _SettingsPage.main;

  /// 缓存分类统计（v1.9.4：docs / pdf / asset / runtime 四类 + 脏文档数）
  ({
    int docsCount,
    int docsBytes,
    int dirtyDocs,
    int pdfCount,
    int pdfBytes,
    int assetCount,
    int assetBytes,
    int runtimeCount,
    int runtimeBytes,
  })? _cacheStats;

  /// 设备存储占用分布（仅 Android 原生通道可用；null 时隐藏分布卡）
  DeviceStorageStats? _deviceStats;
  bool _checkingUpdate = false;
  double? _downloadProgress;
  UpdateCheckResult? _latestUpdate;
  String? _updateMessage;
  /// 是否已手动检测过一次（用于「检测新版本」行右侧状态文案）
  bool _checkedOnce = false;
  /// 更新卡是否展开：默认展开，点「暂不更新」折叠（不写忽略版本，下次仍提示）
  bool _updateCardExpanded = true;
  /// 存储空间批量清理中标记，避免重复点击
  bool _clearingStorage = false;

  @override
  void initState() {
    super.initState();
    final preset = widget.initialUpdate;
    if (widget.openAbout) {
      // 启动检测到新版本跳转：直接落在「关于锚点」页
      _page = _SettingsPage.about;
    }
    if (preset != null) {
      // 调用方已检查过更新：直接复用结果，不再重复请求，也不自动下载
      _latestUpdate = preset;
    }
    _loadStats();
    if (preset == null) {
      _silentCheckUpdate();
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

  /// 加载缓存统计与设备存储占用分布
  Future<void> _loadStats() async {
    final st = await ref.read(localStorageProvider).getCacheStats();
    final device = await StorageStatsService.read();
    if (mounted) {
      setState(() {
        _cacheStats = st;
        _deviceStats = device;
      });
    }
  }

  /// 字节格式化为可读文本（支持 B / KB / MB / GB，与 PWA formatBytes 同口径）
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb < 10 ? kb.toStringAsFixed(1) : kb.round()} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }

  /// 四类缓存合计字节数（已清除的脏文档仍占空间，所以直接累加统计值）
  int _totalBytes() {
    final st = _cacheStats;
    if (st == null) return 0;
    return st.docsBytes + st.pdfBytes + st.assetBytes + st.runtimeBytes;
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
      _SettingsPage.navStyle => s.setNavStyle,
      _SettingsPage.font => s.t('字体设置', 'Font Settings'),
      _SettingsPage.language => s.setLanguage,
      _SettingsPage.storage => s.t('存储空间', 'Storage'),
      _SettingsPage.about => s.setAbout,
    };

    return PopScope(
      // v1.9.4：二级子页（主题/字体/存储/关于）按系统返回键先回到设置主列表，
      // 而不是直接 pop 整个设置页退到知识库；只有主列表时才允许退出设置页。
      canPop: _page == _SettingsPage.main,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_page != _SettingsPage.main) {
          setState(() => _page = _SettingsPage.main);
        }
      },
      child: Scaffold(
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
            _SettingsPage.navStyle => _buildNavStylePage(context, state, notifier, s),
            _SettingsPage.font => _buildFontPage(context, state, notifier, s),
            _SettingsPage.language => _buildLanguagePage(context, notifier, s),
            _SettingsPage.storage => _buildStoragePage(context, notifier, s),
            _SettingsPage.about => _buildAboutPage(context, s),
          },
        ),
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
    final totalCache = _cacheStats == null ? '…' : _formatBytes(_totalBytes());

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
          icon: LucideIcons.compass,
          tint: const Color(0xFF3FB896),
          title: s.setNavStyle,
          value: s.navStyleLabel(prefs.navStyle),
          onTap: () => setState(() => _page = _SettingsPage.navStyle),
        ),
        _NavRow(
          divider: true,
          icon: LucideIcons.languages,
          tint: const Color(0xFF57C08A),
          title: s.setLanguage,
          value: prefs.lang == 'en' ? 'English' : s.t('简体中文', 'Chinese (Simplified)'),
          // v1.9.6：语言选择由底部弹层改为设置页内的全屏二级页（与其他子页一致）
          onTap: () => setState(() => _page = _SettingsPage.language),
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
            // v1.9.5：开 / 关都给一次轻触感（触感总开关关闭时 HapticTap 内部自然不震），
            // 修复「关闭有触感、开启没触感」的不一致
            HapticTap.tap();
            // 乐观切换：notifier 先落状态再申请权限（被拒自动回滚），点击即刻响应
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
            // v1.9.5：开启时绕过当前静态开关立刻震一次（对齐 PWA tapHaptic(8, next)），
            // 修复开启瞬间 _enabled 仍为 false 导致「开、关都没触感」的问题；
            // 关闭时用户主动关掉触感，不再震。静态开关由 updateUiPrefs 随后同步。
            if (next) HapticTap.tap(allowedOverride: true);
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
            // v1.9.6：内容型页面改全屏页推入，返回后仍停留在设置页
            showAnchorPage<void>(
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
            // v1.9.6：回收站同样改为全屏页推入，返回后仍停留在设置页
            showAnchorPage<void>(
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
              const SizedBox(height: 10),
              LiquidSegmentedBar<String>(
                key: const ValueKey<String>('settings_theme_mode_segmented'),
                value: prefs.themeMode,
                height: 40,
                commitAfterSettle: true,
                options: [
                  (key: 'light', label: s.setModeLight),
                  (key: 'dark', label: s.setModeDark),
                  (key: 'system', label: s.t('自动', 'Auto')),
                ],
                onChanged: (mode) => notifier.updateUiPrefs((p) => p.copyWith(themeMode: mode)),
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
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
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
                      padding: const EdgeInsets.all(6),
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
                          // 预览块对齐 PWA：画布底 + 内部纸面小块（提亮描边用主题强调色）
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: previewB == Brightness.dark ? prev.canvas : prev.canvas,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: t.hairline),
                            ),
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: prev.surface,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: prev.accent),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              prefs.lang == 'en' ? skin.enName : skin.zhName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? t.accent : t.text2,
                                fontSize: 12,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                          // 选中态 ✓（对齐 PWA：active && <Check size={13} />）
                          if (active) ...[
                            const SizedBox(width: 3),
                            Icon(LucideIcons.check, size: 13, color: t.accent),
                          ],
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

        // 5 个强调色预设：对齐 PWA `ACCENTS` 的纯色圆点（26×26，无文字胶囊，激活态 2px 外框）
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(s.setAccent, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  Text(
                    s.t('所有诗境皮肤均生效', 'Applies to all poetic skins'),
                    style: TextStyle(color: t.text3, fontSize: 11.5),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: kAccentMetas.map((ac) {
                  final sel = prefs.accentId == ac.id;
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  final dot = kAnchorAccentPresets['${ac.id}_${isDark ? 'dark' : 'light'}']?.accent ?? t.accent;
                  return Tooltip(
                    message: prefs.lang == 'en' ? ac.en : ac.zh,
                    child: Semantics(
                      button: true,
                      selected: sel,
                      label: prefs.lang == 'en' ? ac.en : ac.zh,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => notifier.updateUiPrefs((p) => p.copyWith(accentId: ac.id)),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: dot,
                            shape: BoxShape.circle,
                            // 激活态：2px 实线外框（PWA outline: 2px solid var(--text-1); outline-offset: 2px）
                            border: sel
                                ? Border.all(
                                    color: t.text1,
                                    width: 2,
                                    // 外扩 2px 等效 outline-offset: 2px
                                    strokeAlign: BorderSide.strokeAlignOutside,
                                  )
                                : null,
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

      // 底部说明行：对齐 PWA「主题、诗境皮肤与强调色仅保存在本机，不随同步写入仓库。」
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(LucideIcons.check, size: 13, color: t.accent),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                s.t(
                  '主题、诗境皮肤与强调色仅保存在本机，不随同步写入仓库。',
                  'Theme, poetic skin and accent are stored on this device only and not synced.',
                ),
                style: TextStyle(color: t.text3, fontSize: 11, height: 1.55),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildNavStylePage(
    BuildContext context,
    dynamic state,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final prefs = state.uiPrefs;
    final t = context.tokens;
    final current = UiPrefs.normalizeNavStyle(prefs.navStyle);
    final options = <({String id, String label, String desc, IconData icon})>[
      (
        id: UiPrefs.navStyleWave,
        label: s.navStyleWave,
        desc: s.navStyleWaveDesc,
        icon: LucideIcons.waves,
      ),
      (
        id: UiPrefs.navStyleCapsule,
        label: s.navStyleCapsule,
        desc: s.navStyleCapsuleDesc,
        icon: LucideIcons.panelBottom,
      ),
      (
        id: UiPrefs.navStyleAssistive,
        label: s.navStyleAssistive,
        desc: s.navStyleAssistiveDesc,
        icon: LucideIcons.circleDot,
      ),
    ];
    final activeOpt = options.firstWhere((o) => o.id == current, orElse: () => options.first);

    return [
      _GroupCard(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.setNavStyle,
                  style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                LiquidSegmentedBar<String>(
                  key: const ValueKey<String>('settings_nav_style_segmented'),
                  value: current,
                  height: 42,
                  options: options
                      .map((o) => (key: o.id, label: o.label))
                      .toList(growable: false),
                  icons: <String, IconData>{
                    for (final o in options) o.id: o.icon,
                  },
                  onChanged: (next) {
                    if (next == current) return;
                    notifier.updateUiPrefs((p) => p.copyWith(navStyle: next));
                  },
                ),
                const SizedBox(height: 12),
                NavStylePreview(
                  navStyle: current,
                  strings: s,
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      // 当前选中导航样式的简要说明卡片
      _GroupCard(
        children: [
          Padding(
            key: ValueKey<String>('settings_nav_style_desc_${activeOpt.id}'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                _IconBadge(icon: activeOpt.icon, tint: t.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeOpt.label,
                        style: TextStyle(
                          color: t.text1,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        activeOpt.desc,
                        style: TextStyle(color: t.text3, fontSize: 12, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(LucideIcons.check, size: 13, color: t.accent),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                s.t(
                  '导航样式仅保存在本机，不随同步写入仓库。',
                  'Navigation style is stored on this device only and not synced.',
                ),
                style: TextStyle(color: t.text3, fontSize: 11, height: 1.55),
              ),
            ),
          ],
        ),
      ),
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
    // 字体页字号档位（随界面语言切换）
    final fontScaleOptions = <(String, String)>[
      ('sm', s.t('小', 'Small')),
      ('md', s.t('标准', 'Medium')),
      ('lg', s.t('大', 'Large')),
      ('xl', s.t('特大', 'XL')),
    ];

    return [
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.setFontScale, style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              LiquidSegmentedBar<String>(
                key: const ValueKey<String>('settings_font_scale_segmented'),
                value: prefs.fontScale,
                height: 40,
                commitAfterSettle: true,
                options: fontScaleOptions
                    .map((f) => (key: f.$1, label: f.$2))
                    .toList(growable: false),
                onChanged: (scale) => notifier.updateUiPrefs((p) => p.copyWith(fontScale: scale)),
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
                s.t('实时预览', 'Live Preview'),
                style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                s.t('切换档位即可直观感受待办卡片与正文排版变化', 'Switch sizes to preview task cards and body text'),
                style: TextStyle(color: t.text3, fontSize: 11.5),
              ),
              const SizedBox(height: 12),
              // 真实待办小卡预览
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  color: t.bgSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.hairline, width: 0.7),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: t.statusRedSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'P1',
                            style: TextStyle(
                              color: t.statusRed,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            s.t('整理 Q4 产品路线与移动端体验清单', 'Review Q4 roadmap & mobile polish checklist'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: t.text1,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          s.t('今天 18:00', 'Today 18:00'),
                          style: TextStyle(
                            color: t.text3,
                            fontSize: 11,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.t(
                        '梳理核心页面信息密度与触控反馈，确认下周发布前的高优修复项，并同步给研发与设计团队评审。',
                        'Audit core screen density and touch feedback, confirm high-priority fixes before next week\'s release, and share with engineering and design.',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text2, fontSize: 12.5, height: 1.55),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: t.accentSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            s.t('产品迭代', 'Product'),
                            style: TextStyle(
                              color: t.accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          s.t('进行中 · 2/4 子项', 'Doing · 2/4 subtasks'),
                          style: TextStyle(
                            color: t.text3,
                            fontSize: 10.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // 正文段落预览
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: t.bgSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.hairline, width: 0.7),
                ),
                child: Text(
                  s.t(
                    '好工具应当安静而顺手。把零散的想法及时锚定下来，留出专注思考的空间，剩下的交给节奏与复盘。',
                    'A good tool stays quiet and effortless. Anchor scattered thoughts as they arrive, preserve focus, and let rhythm and review do the rest.',
                  ),
                  style: TextStyle(color: t.text2, fontSize: 13, height: 1.68),
                ),
              ),
            ],
          ),
        ),
      ]),
    ];
  }

  /// 界面语言选择（v1.9.6 改为设置页二级页，替代原底部弹层）。
  ///
  /// 交互：点选语言即刻写入偏好并提示，随后自动返回设置主列表；
  /// 与旧版「选完再确认」不同，这里点选即生效（全屏页无需额外的确认动作）。
  List<Widget> _buildLanguagePage(
    BuildContext context,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final t = context.tokens;
    final cur = ref.watch(workbenchProvider.select((st) => st.uiPrefs.lang));
    final options = <({String code, String label, String hint})>[
      (code: 'zh', label: s.t('简体中文', 'Chinese (Simplified)'), hint: s.t('默认语言', 'Default')),
      (code: 'en', label: 'English', hint: 'English interface'),
    ];

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Text(
          s.t('选择界面显示语言', 'Choose interface language'),
          style: TextStyle(color: t.text3, fontSize: 12.5),
        ),
      ),
      _GroupCard(children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) Divider(height: 1, color: t.hairlineSoft),
          PressableScale(
            onTap: () => _applyLanguage(options[i].code, notifier),
            pressedScale: 0.98,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              color: cur == options[i].code ? t.accentSoft : Colors.transparent,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          options[i].label,
                          style: TextStyle(
                            color: cur == options[i].code ? t.accent : t.text1,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          options[i].hint,
                          style: TextStyle(color: t.text3, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  if (cur == options[i].code) Icon(LucideIcons.check, size: 17, color: t.accent),
                ],
              ),
            ),
          ),
        ],
      ]),
    ];
  }

  /// 应用所选界面语言：写偏好 → 按目标语言给提示 → 回到设置主列表。
  Future<void> _applyLanguage(String picked, WorkbenchNotifier notifier) async {
    final cur = ref.read(workbenchProvider).uiPrefs.lang;
    if (picked == cur) {
      setState(() => _page = _SettingsPage.main);
      return;
    }
    await notifier.updateUiPrefs((p) => p.copyWith(lang: picked));
    // 提示文案按**目标语言**给出：选英文提示英文，选中文提示中文
    notifier.showToast(
      picked == 'en'
          ? AnchorStrings('en').t('已切换为英文', 'Switched to English')
          : AnchorStrings('zh').t('已切换为简体中文', 'Switched to Chinese'),
    );
    if (mounted) setState(() => _page = _SettingsPage.main);
  }

  /// 存储空间页（v1.9.4 对齐 PWA）：
  /// - 占用分布卡：Anchor 已用 / 其他已用 / 剩余可用（Android 原生 StatFs 统计）；
  /// - 顶部总数 + 「全部清除」按钮；
  /// - 四个缓存分区：知识库文档 / PDF 文档 / 图片附件 / 离线资源，逐项可清。
  List<Widget> _buildStoragePage(
    BuildContext context,
    WorkbenchNotifier notifier,
    AnchorStrings s,
  ) {
    final t = context.tokens;
    final st = _cacheStats;
    final storage = ref.read(localStorageProvider);
    final total = _totalBytes();
    final dirtyDocs = st?.dirtyDocs ?? 0;
    final hasClearable = st != null &&
        (st.docsCount - st.dirtyDocs > 0 ||
            st.pdfCount > 0 ||
            st.assetCount > 0 ||
            st.runtimeCount > 0);
    final device = _deviceStats;

    Future<void> clearAll() async {
      if (_clearingStorage || !hasClearable) return;
      final ok = await showAnchorConfirm(
        context: context,
        title: s.t('清除全部本地缓存？', 'Clear all local cache?'),
        message: dirtyDocs > 0
            ? s.t(
                '将清除知识库正文、PDF、图片附件与离线资源缓存，并保留 $dirtyDocs 篇尚未推送的本地编辑。不影响远端仓库与 PC 端数据，清除后文件在下次打开时按需重新下载。',
                'Clears doc / PDF / attachment / runtime caches, keeping $dirtyDocs unsynced edits. Files re-download on next open.',
              )
            : s.t(
                '将清除知识库正文、PDF、图片附件与离线资源缓存。不影响远端仓库与 PC 端数据，清除后文件在下次打开时按需重新下载。',
                'Clears doc / PDF / attachment / runtime caches. Files re-download on next open.',
              ),
        confirmLabel: s.t('确认清除', 'Clear'),
        cancelLabel: s.cancel,
        destructive: true,
      );
      if (!ok || !mounted) return;
      setState(() => _clearingStorage = true);
      try {
        final docsRemoved = await storage.clearCleanDocCache();
        final pdf = await storage.clearPdfCache();
        final asset = await storage.clearAssetCache();
        final runtime = await storage.clearRuntimeCache();
        final removed = docsRemoved + pdf.removed + asset.removed + runtime.removed;
        final bytes = pdf.bytes + asset.bytes + runtime.bytes;
        await _loadStats();
        notifier.showToast(
          dirtyDocs > 0
              ? s.t(
                  '已清除 $removed 项缓存（约 ${_formatBytes(bytes)}），保留 $dirtyDocs 篇未推送编辑',
                  'Cleared $removed items (~${_formatBytes(bytes)}), kept $dirtyDocs unsynced edits',
                )
              : s.t(
                  '已清除全部缓存（$removed 项，约 ${_formatBytes(bytes)}）',
                  'Cleared all caches ($removed items, ~${_formatBytes(bytes)})',
                ),
        );
      } finally {
        if (mounted) setState(() => _clearingStorage = false);
      }
    }

    return [
      // 占用分布卡：Anchor 已用 / 其他已用 / 剩余可用（仅 Android 原生统计可用时展示）
      if (device != null) ...[
        _GroupCard(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.t('存储占用分布', 'Storage usage'),
                  style: TextStyle(color: t.text3, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                // 三段占比条：Anchor 已用 / 其他已用 / 剩余可用
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: [
                        Expanded(
                          flex: _pct(device.appBytes, device.totalBytes),
                          child: Container(color: t.accent),
                        ),
                        Expanded(
                          flex: _pct(device.otherBytes, device.totalBytes),
                          child: Container(color: t.statusOrange),
                        ),
                        Expanded(
                          flex: _pct(device.freeBytes, device.totalBytes),
                          child: Container(color: t.bgSubtle),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _StorageLegendRow(
                  color: t.accent,
                  label: s.t('Anchor 已用空间', 'Anchor used'),
                  value: _formatBytes(device.appBytes),
                ),
                const SizedBox(height: 6),
                _StorageLegendRow(
                  color: t.statusOrange,
                  label: s.t('其他已用空间', 'Others used'),
                  value: _formatBytes(device.otherBytes),
                ),
                const SizedBox(height: 6),
                _StorageLegendRow(
                  color: t.text4,
                  label: s.t('剩余可用空间', 'Free space'),
                  value: _formatBytes(device.freeBytes),
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 14),
      ],

      // 顶部总数 + 全部清除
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
                      s.t('缓存总占用', 'Total cache'),
                      style: TextStyle(color: t.text3, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      st == null ? '…' : _formatBytes(total),
                      style: TextStyle(color: t.text1, fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ScaleOnPress(
                enabled: hasClearable && !_clearingStorage,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.text1,
                    foregroundColor: t.canvas,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: hasClearable && !_clearingStorage ? clearAll : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_clearingStorage) ...[
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2, color: t.canvas),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        s.t('全部清除', 'Clear All'),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        _StorageRow(
          strings: s,
          icon: LucideIcons.fileText,
          title: s.t('知识库文档缓存', 'Doc Cache'),
          desc: dirtyDocs > 0
              ? s.t(
                  '已缓存 ${st?.docsCount ?? 0} 篇，其中 $dirtyDocs 篇有未推送的本地编辑将被保留；清除后再次打开会从远端重新读取。',
                  '${st?.docsCount ?? 0} docs cached, $dirtyDocs unsynced kept; re-read from remote on next open.',
                )
              : s.t(
                  '已缓存 ${st?.docsCount ?? 0} 篇 Markdown / HTML 正文；清除后不影响正常使用。',
                  '${st?.docsCount ?? 0} Markdown / HTML docs cached; re-read on next open.',
                ),
          size: _formatBytes(st?.docsBytes ?? 0),
          disabled: !(st != null && st.docsCount - st.dirtyDocs > 0) || _clearingStorage,
          onClear: () async {
            final n = await storage.clearCleanDocCache();
            await _loadStats();
            notifier.showToast(
              dirtyDocs > 0
                  ? s.t('已清理 $n 篇文档缓存（保留 $dirtyDocs 篇未推送编辑）', 'Cleared $n docs ($dirtyDocs unsynced kept)')
                  : s.t('已清理 $n 篇文档缓存', 'Cleared $n doc caches'),
            );
          },
        ),
        _StorageRow(
          strings: s,
          icon: LucideIcons.image,
          title: s.t('PDF 文档缓存', 'PDF Cache'),
          desc: s.t(
            '已浏览 PDF 的本地二进制缓存，通常是占用大头；清除后下次打开 PDF 时需重新下载。',
            '${st?.pdfCount ?? 0} PDF files cached; re-downloaded on next open.',
          ),
          size: _formatBytes(st?.pdfBytes ?? 0),
          disabled: !(st != null && st.pdfCount > 0) || _clearingStorage,
          onClear: () async {
            final r = await storage.clearPdfCache();
            await _loadStats();
            notifier.showToast(
              r.removed > 0
                  ? s.t('已清除 ${r.removed} 个 PDF 缓存（释放 ${_formatBytes(r.bytes)}）', 'Cleared ${r.removed} PDF caches (${_formatBytes(r.bytes)})')
                  : s.t('没有可清除的 PDF 缓存', 'No PDF cache'),
            );
          },
        ),
        _StorageRow(
          strings: s,
          icon: LucideIcons.image,
          title: s.t('图片附件缓存', 'Image & Attachment Cache'),
          desc: s.t(
            '知识库图片与附件缓存；清除后再次查看图片时按需重新下载，不影响远端文件。',
            '${st?.assetCount ?? 0} images / attachments cached; re-downloaded on next view.',
          ),
          size: _formatBytes(st?.assetBytes ?? 0),
          disabled: !(st != null && st.assetCount > 0) || _clearingStorage,
          onClear: () async {
            final r = await storage.clearAssetCache();
            await _loadStats();
            notifier.showToast(
              r.removed > 0
                  ? s.t('已清除 ${r.removed} 个附件缓存（释放 ${_formatBytes(r.bytes)}）', 'Cleared ${r.removed} attachment caches (${_formatBytes(r.bytes)})')
                  : s.t('没有可清除的附件缓存', 'No attachment cache'),
            );
          },
        ),
        _StorageRow(
          strings: s,
          icon: LucideIcons.trash2,
          title: s.t('离线资源缓存', 'Runtime Cache'),
          desc: s.t(
            '更新安装包与 PDF 渲染等运行时资源缓存；清除后下次打开文件时按需重新生成。',
            'Update package and PDF render runtime caches; regenerated on next open.',
          ),
          size: _formatBytes(st?.runtimeBytes ?? 0),
          disabled: !(st != null && st.runtimeCount > 0) || _clearingStorage,
          onClear: () async {
            final r = await storage.clearRuntimeCache();
            await _loadStats();
            notifier.showToast(
              r.removed > 0
                  ? s.t('已清除离线资源缓存（释放 ${_formatBytes(r.bytes)}）', 'Cleared runtime cache (${_formatBytes(r.bytes)})')
                  : s.t('没有可清除的离线资源缓存', 'No runtime cache'),
            );
          },
        ),
      ]),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(LucideIcons.check, size: 13, color: t.accent),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                s.t(
                  '清除缓存不影响远端仓库与 PC 端数据，也不会删除待办、随手记与同步配置。',
                  'Clearing cache does not touch the remote repo, PC data, tasks, notes or sync config.',
                ),
                style: TextStyle(color: t.text3, fontSize: 11, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// 占比转千分比弹性系数（至少 1，避免 Expanded flex 为 0 触发断言）
  int _pct(int part, int total) {
    if (total <= 0) return 1;
    final v = (part * 1000 / total).round();
    return v < 1 ? 1 : v;
  }

  /// 检查更新（v1.9.4）：只检测并点亮「检测新版本」红点 / 展开更新卡；
  /// **不自动下载**，是否下载由用户在更新卡里自行选择（「下载并安装」/「暂不更新」）。
  Future<void> _onCheckUpdate(AnchorStrings s) async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
    });
    try {
      final res = await AppUpdater().checkForUpdate();
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _checkedOnce = true;
        _latestUpdate = res;
        if (res.available) {
          _updateCardExpanded = true;
          _updateMessage = s.t('发现新版本 v${res.latestVersion}', 'New version v${res.latestVersion} available');
        } else {
          _updateMessage = s.t('当前已是最新版本 v$kAppVersion', 'Already up to date (v$kAppVersion)');
        }
      });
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

  /// 关于锚点页（v1.9.4 改版）：
  /// - 检测新版本行：点击即检测，有新版本时右侧点亮红点；不自动下载；
  /// - 更新卡（检测到新版本时展开）：更新说明 + 「暂不更新」（只折叠，不写忽略版本）/「下载并安装」；
  /// - 当前版本卡：版本号 + 本版本介绍（标题 + 逐条变更），不再展示历史版本。
  List<Widget> _buildAboutPage(BuildContext context, AnchorStrings s) {
    final t = context.tokens;
    final lang = ref.watch(workbenchProvider.select((st) => st.uiPrefs.lang));
    final current = getCurrentChangelog(kAppVersion);
    final hasNew = _latestUpdate?.available ?? false;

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

      // 检测新版本：点击检测，有新版本时右侧点亮红点（不自动下载）
      _SectionLabel(s.t('版本与更新', 'Version & Updates')),
      _GroupCard(children: [
        _NavRow(
          icon: LucideIcons.refreshCw,
          tint: const Color(0xFFD2AA6B),
          title: s.t('检测新版本', 'Check for Updates'),
          value: _checkingUpdate
              ? s.t('检测中…', 'Checking…')
              : hasNew
                  ? s.t('发现 v${_latestUpdate!.latestVersion}', 'v${_latestUpdate!.latestVersion} found')
                  : _checkedOnce
                      ? s.t('已是最新', 'Up to date')
                      : Platform.isAndroid
                          ? s.t('点击检测', 'Tap to check')
                          : s.t('自动更新', 'Auto')
              ,
          dot: hasNew,
          loading: _checkingUpdate,
          onTap: _checkingUpdate ? () {} : () => _onCheckUpdate(s),
        ),
      ]),
      if (hasNew && _updateCardExpanded) ...[
        const SizedBox(height: 10),
        _buildUpdateCard(context, s),
      ],
      if (_updateMessage != null && !hasNew) ...[
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            _updateMessage!,
            style: TextStyle(color: t.text3, fontSize: 12),
          ),
        ),
      ],

      const SizedBox(height: 16),

      // 当前版本：版本号 + 本版本介绍（不展示历史版本）
      _SectionLabel(s.t('当前版本', 'Current Version')),
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                'v$kAppVersion',
                style: TextStyle(color: t.text1, fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Text(
                current?.date ?? s.t('与 PC 端数据互通', 'Data compatible with PC'),
                style: TextStyle(color: t.text3, fontSize: 12),
              ),
            ],
          ),
        ),
        if (current != null) ...[
          Divider(height: 1, color: t.hairlineSoft),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.titleFor(lang),
                  style: TextStyle(color: t.text1, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                ...current.items.map((it) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 2),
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
                              changelogTypeLabel(it.type, lang),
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
                              it.textFor(lang),
                              style: TextStyle(color: t.text2, fontSize: 12, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ],
      ]),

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
    // v1.9.5：更新说明不再直接贴 Release 正文（workflow 写入的是 APK 下载链接与 SHA-256），
    // 改为优先取内置 changelog 的逐条变更，缺失时回退到过滤掉链接噪音后的正文条目
    final highlights = updateHighlights(upd.latestVersion, upd.releaseNotes);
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
          if (highlights.isNotEmpty) ...[
            const SizedBox(height: 8),
            // 逐条渲染版本变更（对齐「当前版本卡」的类型标签样式）；远端正文没有类别时
            // type 为空串，不显示标签只显示正文
            ...highlights.map((it) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (it.type.isNotEmpty) ...[
                        Container(
                          margin: const EdgeInsets.only(top: 2),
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
                            changelogTypeLabel(it.type, s.lang),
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
                      ],
                      Expanded(
                        child: Text(
                          it.textFor(s.lang),
                          style: TextStyle(color: t.text2, fontSize: 12, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                )),
          ],
          if (_updateMessage != null && _downloadProgress == null) ...[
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
                // 暂不更新：只折叠更新卡，不写 ignoredUpdateVersion，下次启动/检测仍会提示
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: t.text1,
                      side: BorderSide(color: t.line),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: () => setState(() {
                      _updateCardExpanded = false;
                      _updateMessage = null;
                    }),
                    icon: const Icon(LucideIcons.chevronUp, size: 13),
                    label: Text(
                      s.t('暂不更新', 'Later'),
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
    this.loading = false,
    this.divider = false,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final Color? tint;

  /// 右侧新版本红点（仅「关于锚点」使用）
  final bool dot;

  /// 右侧加载中圈（「检测新版本」检测期间替代箭头）
  final bool loading;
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
                  if (loading)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: t.text3),
                    )
                  else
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
    required this.strings,
    this.disabled = false,
    required this.onClear,
  });

  final IconData icon;
  final String title;
  final String desc;
  final String size;

  /// 双语字典：清空按钮文案随界面语言切换
  final AnchorStrings strings;

  /// 无缓存可清 / 批量清理进行中时禁用「清除」按钮
  final bool disabled;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: t.hairlineSoft, width: 0.6))),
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
              foregroundColor: disabled ? t.text4 : t.text1,
              side: BorderSide(color: t.hairline),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const StadiumBorder(),
            ),
            onPressed: disabled ? null : onClear,
            child: Text(strings.t('清除', 'Clear'), style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

/// 存储占用分布图例行：色点 + 名称 + 右侧大小（v1.9.4 存储空间页分布卡）
class _StorageLegendRow extends StatelessWidget {
  const _StorageLegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(label, style: TextStyle(color: t.text2, fontSize: 12.5)),
        ),
        Text(
          value,
          style: TextStyle(color: t.text1, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
