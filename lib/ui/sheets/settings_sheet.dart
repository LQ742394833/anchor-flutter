import 'dart:io';

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/sheets/sync_sheet.dart';
import 'package:anchor_mobile/ui/sheets/trash_sheet.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

enum _SettingsPage { main, theme, font, storage, about, changelog }

class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key});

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

  @override
  void initState() {
    super.initState();
    _loadStats();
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
      _SettingsPage.changelog => s.t('更新日志', 'Changelog'),
    };

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        children: [
          // Sheet Header with back navigation on sub-pages (matches PWA SheetHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Row(
              children: [
                if (_page == _SettingsPage.main)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(s.close, style: TextStyle(color: t.text3, fontSize: 14)),
                  )
                else
                  TextButton.icon(
                    onPressed: () => setState(() => _page = _SettingsPage.main),
                    icon: Icon(LucideIcons.chevronLeft, size: 17, color: t.text2),
                    label: Text(s.t('返回', 'Back'), style: TextStyle(color: t.text2, fontSize: 14)),
                  ),
                Expanded(
                  child: Text(
                    pageTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.text1, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 64),
              ],
            ),
          ),
          Divider(height: 1, color: t.hairlineSoft),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: switch (_page) {
                _SettingsPage.main => _buildMainList(context, state, notifier, s),
                _SettingsPage.theme => _buildThemePage(context, state, notifier, s),
                _SettingsPage.font => _buildFontPage(context, state, notifier, s),
                _SettingsPage.storage => _buildStoragePage(context, notifier, s),
                _SettingsPage.about => _buildAboutPage(context, s),
                _SettingsPage.changelog => _buildChangelogPage(context, s),
              },
            ),
          ),
        ],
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
      // Group 1: 外观与偏好
      _SectionLabel(s.t('外观与偏好', 'Appearance & Preferences')),
      _GroupCard(children: [
        _NavRow(
          divider: false,
          icon: LucideIcons.palette,
          title: s.t('主题设置', 'Theme Settings'),
          value: '$modeLabel · ${prefs.lang == 'en' ? skinMeta.enName : skinMeta.zhName}',
          onTap: () => setState(() => _page = _SettingsPage.theme),
        ),
        _NavRow(
          icon: LucideIcons.type,
          title: s.t('字体设置', 'Font Settings'),
          value: fontLabel,
          onTap: () => setState(() => _page = _SettingsPage.font),
        ),
        _NavRow(
          icon: LucideIcons.languages,
          title: s.setLanguage,
          value: prefs.lang == 'en' ? 'English' : '简体中文',
          onTap: () => notifier.updateUiPrefs(
            (p) => p.copyWith(lang: p.lang == 'en' ? 'zh' : 'en'),
          ),
        ),
        _NavRow(
          icon: LucideIcons.bell,
          title: s.t('本地待办提醒', 'Local Reminders'),
          value: prefs.remindersEnabled ? s.t('已开启', 'On') : s.t('已关闭', 'Off'),
          onTap: () => notifier.toggleReminders(!prefs.remindersEnabled),
        ),
        _NavRow(
          icon: LucideIcons.vibrate,
          title: s.t('触感反馈', 'Haptic Feedback'),
          value: prefs.hapticsEnabled ? s.t('已开启', 'On') : s.t('已关闭', 'Off'),
          onTap: () {
            final next = !prefs.hapticsEnabled;
            // 关闭前先给一次反馈，让用户感知到「刚才那一下就是将要关掉的效果」；
            // 开启时由 HapticTap 内部读最新开关状态，直接触发即可
            if (next) HapticTap.tap();
            HapticTap.setEnabled(next);
            notifier.updateUiPrefs((p) => p.copyWith(hapticsEnabled: next));
          },
        ),
      ]),
      const SizedBox(height: 18),

      // Group 2: 数据与存储
      _SectionLabel(s.t('数据与存储', 'Data & Storage')),
      _GroupCard(children: [
        _NavRow(
          divider: false,
          icon: LucideIcons.cloud,
          title: '${syncProviderLabel(syncCfg.provider)} ${s.t('同步设置', 'Sync')}',
          value: syncCfg.isConfigured ? '${syncCfg.repo} · ${syncCfg.branch}' : s.t('尚未配置', 'Not set'),
          onTap: () {
            Navigator.of(context).pop();
            showAnchorSheet<void>(
              context: context,
              builder: (_) => const SyncSheet(),
            );
          },
        ),
        _NavRow(
          icon: LucideIcons.database,
          title: s.t('存储空间', 'Storage'),
          value: totalCache,
          onTap: () {
            _loadStats();
            setState(() => _page = _SettingsPage.storage);
          },
        ),
        _NavRow(
          icon: LucideIcons.rotateCcw,
          title: s.t('回收站', 'Trash'),
          value: trashCount > 0 ? s.t('$trashCount 条', '$trashCount items') : s.t('空', 'Empty'),
          onTap: () {
            Navigator.of(context).pop();
            showAnchorSheet<void>(
              context: context,
              builder: (_) => const TrashSheet(),
            );
          },
        ),
        _NavRow(
          icon: LucideIcons.download,
          title: s.t('导出备份', 'Export Backup'),
          value: s.t('JSON · 不含令牌', 'JSON · No token'),
          onTap: () async {
            final json = notifier.exportBackupJson();
            await Clipboard.setData(ClipboardData(text: json));
            notifier.showToast(s.t('已复制工作区 JSON 备份（不含令牌）', 'Copied JSON backup (no token)'));
          },
        ),
        _NavRow(
          icon: LucideIcons.upload,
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

      // Group 3: 关于
      _SectionLabel(s.t('关于', 'About')),
      _GroupCard(children: [
        _NavRow(
          divider: false,
          icon: LucideIcons.info,
          title: s.setAbout,
          value: s.t('Flutter 原生端', 'Flutter Native'),
          onTap: () => setState(() => _page = _SettingsPage.about),
        ),
        _NavRow(
          icon: LucideIcons.history,
          title: s.t('当前版本', 'Version'),
          value: 'v$kAppVersion',
          onTap: () => setState(() => _page = _SettingsPage.changelog),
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
          padding: const EdgeInsets.symmetric(vertical: 12),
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
          padding: const EdgeInsets.symmetric(vertical: 12),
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
          padding: const EdgeInsets.symmetric(vertical: 12),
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
          padding: const EdgeInsets.symmetric(vertical: 12),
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
          padding: const EdgeInsets.symmetric(vertical: 14),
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
    return [
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.appName} Mobile (Flutter)',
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
                ],
              ),
              const SizedBox(height: 12),
              Text(
                s.t(
                  '与 Anchor PC v1.8.0 严格共享 Git 数据契约（Gitee / GitHub / GitLab 直连），移动端零触碰 PC 专有文件（stickies.json / members.json / daily/* 等）。',
                  'Strict Git data contract with Anchor PC v1.8.0 (Gitee / GitHub / GitLab direct sync). Zero-touch guarantee for PC-only files.',
                ),
                style: TextStyle(color: t.text2, fontSize: 13.5, height: 1.6),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ScaleOnPress(
                      enabled: !_checkingUpdate,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.accent,
                          foregroundColor: t.accentInk,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        onPressed: _checkingUpdate ? null : () => _onCheckUpdate(s),
                        icon: _checkingUpdate
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: t.accentInk),
                              )
                            : const Icon(LucideIcons.refreshCw, size: 15),
                        label: Text(s.t('检查在线更新', 'Check for Updates')),
                      ),
                    ),
                  ),
                ],
              ),
              if (_updateMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _updateMessage!,
                  style: TextStyle(
                    color: (_latestUpdate?.available ?? false) ? t.accent : t.text2,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_latestUpdate != null &&
                  _latestUpdate!.available &&
                  Platform.isAndroid &&
                  _latestUpdate!.downloadUrl.isNotEmpty) ...[
                const SizedBox(height: 10),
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
                  ScaleOnPress(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: t.accent,
                        side: BorderSide(color: t.accent),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: () => _onDownloadAndInstall(s),
                      icon: const Icon(LucideIcons.download, size: 15),
                      label: Text(s.t('下载并覆盖安装 v${_latestUpdate!.latestVersion}', 'Download & Install v${_latestUpdate!.latestVersion}')),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ]),
    ];
  }

  List<Widget> _buildChangelogPage(BuildContext context, AnchorStrings s) {
    final t = context.tokens;
    return [
      _GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('v$kAppVersion · Flutter 原生版', style: TextStyle(color: t.accent, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                '• 5 大核心页签：待办（列表/状态看板/项目看板）、日程（农历/周月切换）、知识库（目录树/Markdown/PDF）、随手记、复盘\n'
                '• Gitee / GitHub / GitLab 直连双向同步，与 PC 端严格互通\n'
                '• 11 套诗境皮肤 × 5 档强调色 × 4 档字号\n'
                '• 全局搜索、回收站、JSON 备份恢复、30 天本地提醒\n'
                '• 知识星球关系图谱：文档引用自动成图，支持单指平移、双指缩放与搜索飞跃定位\n'
                '• 支持 .bmp / .avif 图片附件，原生解码不支持的格式自动降级为优雅卡片\n'
                '• iOS 全套品牌应用图标 + 关于页品牌图展示\n'
                '• 交互动效：知识库文件夹展开/收起过渡、按钮按压回弹、页签切换淡入、底部导航滑动指示器\n'
                '• 点击震动反馈：设置中可开关（部分机型需系统开启「触感反馈」）\n'
                '• 在线更新改用国内镜像自动择优 + 候选并发探测，修复超时卡死与失效镜像问题\n'
                '• 诗境纸色升级：11 套皮肤纸面底色、正文对比度与主按钮强调色精修，暖纸系玻璃高光更细腻\n'
                '• Markdown 排版语义升级：提示块专属配色、行内代码中性墨底、四级及以下标题阶梯、中文着重号、纯印零底色\n'
                '• 图片路径含圆括号 / 空格或说明含嵌套方括号时不再加载失败并残留原文；新增安全居中排版块与 HTML 标题入目录',
                style: TextStyle(color: t.text2, fontSize: 13, height: 1.65),
              ),
            ],
          ),
        ),
      ]),
    ];
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: Text(
        text,
        style: TextStyle(color: t.text3, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: t.bgCardSolid,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.hairlineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    this.value,
    this.divider = true,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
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
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: divider
            ? BoxDecoration(border: Border(top: BorderSide(color: t.hairlineSoft, width: 0.6)))
            : null,
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: t.accentSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: t.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(color: t.text1, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.text3, fontSize: 12),
                ),
              ),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronRight, size: 15, color: t.text4),
          ],
        ),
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
      padding: const EdgeInsets.symmetric(vertical: 12),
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
