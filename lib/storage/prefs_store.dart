import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AnchorTab { tasks, schedule, knowledge, notes, review }

class UiPrefs {
  static const String navStyleWave = 'wave';
  static const String navStyleCapsule = 'capsule';
  static const String navStyleAssistive = 'assistive';

  static String normalizeNavStyle(String? raw) => switch (raw) {
        navStyleCapsule => navStyleCapsule,
        navStyleAssistive => navStyleAssistive,
        _ => navStyleWave,
      };

  const UiPrefs({
    this.themeMode = 'dark', // 'system' | 'light' | 'dark'
    this.skinId = 'frost-night',
    this.accentId = 'green',
    this.fontScale = 'md', // 'sm' | 'md' | 'lg' | 'xl'
    this.lang = 'zh', // 'zh' | 'en'
    // v1.9.5：首次启动默认落在第一个页签「待办」（过去默认 knowledge，
    // 首帧按默认值建好底部指示器后再滑到上次页签，肉眼可见从日程跳到知识库）
    this.activeTab = AnchorTab.tasks,
    this.compactWeek = true,
    this.tasksViewMode = 'list', // 'list' | 'status' | 'project'
    this.remindersEnabled = false,
    this.hapticsEnabled = true,
    this.recentSearches = const <String>[],
    this.ignoredUpdateVersion = '',
    this.navStyle = navStyleWave, // 'wave' | 'capsule' | 'assistive'
  });

  final String themeMode;
  final String skinId;
  final String accentId;
  final String fontScale;
  final String lang;
  final AnchorTab activeTab;
  final bool compactWeek;
  final String tasksViewMode;
  final bool remindersEnabled;

  /// 点击震动反馈开关，默认开启（对齐 PWA 的 navigator.vibrate(8)）。
  final bool hapticsEnabled;
  final List<String> recentSearches;
  final String ignoredUpdateVersion;

  /// 本地导航样式偏好（`'wave'` 水波底栏 | `'capsule'` 液态胶囊 | `'assistive'` 悬浮球）。
  /// 仅保存在本机设备偏好中，绝不写入 PC 同步数据。
  final String navStyle;

  double get textScaleFactor => switch (fontScale) {
        'sm' => 0.92,
        'lg' => 1.08,
        'xl' => 1.18,
        _ => 1.0,
      };

  UiPrefs copyWith({
    String? themeMode,
    String? skinId,
    String? accentId,
    String? fontScale,
    String? lang,
    AnchorTab? activeTab,
    bool? compactWeek,
    String? tasksViewMode,
    bool? remindersEnabled,
    bool? hapticsEnabled,
    List<String>? recentSearches,
    String? ignoredUpdateVersion,
    String? navStyle,
  }) {
    return UiPrefs(
      themeMode: themeMode ?? this.themeMode,
      skinId: skinId ?? this.skinId,
      accentId: accentId ?? this.accentId,
      fontScale: fontScale ?? this.fontScale,
      lang: lang ?? this.lang,
      activeTab: activeTab ?? this.activeTab,
      compactWeek: compactWeek ?? this.compactWeek,
      tasksViewMode: tasksViewMode ?? this.tasksViewMode,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      recentSearches: recentSearches ?? this.recentSearches,
      ignoredUpdateVersion: ignoredUpdateVersion ?? this.ignoredUpdateVersion,
      navStyle: navStyle != null ? normalizeNavStyle(navStyle) : this.navStyle,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'themeMode': themeMode,
        'skinId': skinId,
        'accentId': accentId,
        'fontScale': fontScale,
        'lang': lang,
        'activeTab': activeTab.name,
        'compactWeek': compactWeek,
        'tasksViewMode': tasksViewMode,
        'remindersEnabled': remindersEnabled,
        'hapticsEnabled': hapticsEnabled,
        'recentSearches': recentSearches,
        'ignoredUpdateVersion': ignoredUpdateVersion,
        'navStyle': normalizeNavStyle(navStyle),
      };

  factory UiPrefs.fromJson(Map<String, dynamic> json) {
    final tabName = json['activeTab'] as String?;
    final activeTab = AnchorTab.values.firstWhere(
      (t) => t.name == tabName,
      orElse: () => AnchorTab.tasks,
    );
    final rawSearches = json['recentSearches'];
    final searches = rawSearches is List
        ? rawSearches.whereType<String>().toList(growable: false)
        : const <String>[];
    return UiPrefs(
      themeMode: (json['themeMode'] as String?) ?? 'dark',
      skinId: (json['skinId'] as String?) ?? 'frost-night',
      accentId: (json['accentId'] as String?) ?? 'green',
      fontScale: (json['fontScale'] as String?) ?? 'md',
      lang: (json['lang'] as String?) ?? 'zh',
      activeTab: activeTab,
      compactWeek: (json['compactWeek'] as bool?) ?? true,
      tasksViewMode: (json['tasksViewMode'] as String?) ?? 'list',
      remindersEnabled: (json['remindersEnabled'] as bool?) ?? false,
      hapticsEnabled: (json['hapticsEnabled'] as bool?) ?? true,
      recentSearches: searches,
      ignoredUpdateVersion: (json['ignoredUpdateVersion'] as String?) ?? '',
      navStyle: normalizeNavStyle(json['navStyle'] as String?),
    );
  }
}

/// Persists UI preferences in SharedPreferences and stores `SyncConfig.token`
/// exclusively in [FlutterSecureStorage] (never plaintext SharedPreferences).
class PrefsStore {
  PrefsStore({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secureStorage;

  static const _kThemeMode = 'anchor_ui_theme_mode';
  static const _kSkinId = 'anchor_ui_skin_id';
  static const _kAccentId = 'anchor_ui_accent_id';
  static const _kFontScale = 'anchor_ui_font_scale';
  static const _kLang = 'anchor_ui_lang';
  static const _kActiveTab = 'anchor_ui_active_tab';
  static const _kCompactWeek = 'anchor_ui_compact_week';
  static const _kTasksViewMode = 'anchor_ui_tasks_view_mode';
  static const _kRemindersEnabled = 'anchor_ui_reminders_enabled';
  static const _kHapticsEnabled = 'anchor_ui_haptics_enabled';
  static const _kRecentSearches = 'anchor_ui_recent_searches';
  static const _kIgnoredUpdateVersion = 'anchor_ui_ignored_update_v1';
  static const _kNavStyle = 'anchor_ui_nav_style';

  static const _kSyncProvider = 'anchor_sync_provider';
  static const _kSyncRepo = 'anchor_sync_repo';
  static const _kSyncBranch = 'anchor_sync_branch';
  static const _kSyncAutoPull = 'anchor_sync_auto_pull';
  static const _kSyncAutoPush = 'anchor_sync_auto_push';
  static const _kSyncTokenSecure = 'anchor_sync_token_v1';

  Future<UiPrefs> loadUiPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final tabName = prefs.getString(_kActiveTab);
    final activeTab = AnchorTab.values.firstWhere(
      (t) => t.name == tabName,
      orElse: () => AnchorTab.tasks,
    );
    return UiPrefs(
      themeMode: prefs.getString(_kThemeMode) ?? 'dark',
      skinId: prefs.getString(_kSkinId) ?? 'frost-night',
      accentId: prefs.getString(_kAccentId) ?? 'green',
      fontScale: prefs.getString(_kFontScale) ?? 'md',
      lang: prefs.getString(_kLang) ?? 'zh',
      activeTab: activeTab,
      compactWeek: prefs.getBool(_kCompactWeek) ?? true,
      tasksViewMode: prefs.getString(_kTasksViewMode) ?? 'list',
      remindersEnabled: prefs.getBool(_kRemindersEnabled) ?? false,
      hapticsEnabled: prefs.getBool(_kHapticsEnabled) ?? true,
      recentSearches: prefs.getStringList(_kRecentSearches) ?? const <String>[],
      ignoredUpdateVersion: prefs.getString(_kIgnoredUpdateVersion) ?? '',
      navStyle: UiPrefs.normalizeNavStyle(prefs.getString(_kNavStyle)),
    );
  }

  /// 仅持久化当前页签（不重写其余偏好）。
  ///
  /// 供 `WorkbenchNotifier.setActiveTab` 使用：切换页签属于纯导航动作，
  /// 不应触发 `uiPrefs` 变化进而重建主题与全部页签。
  Future<void> saveActiveTab(AnchorTab tab) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveTab, tab.name);
  }

  /// 仅持久化「本地待办提醒」开关单键，避免切换开关时并发重写全部 13 个偏好键。
  Future<void> saveRemindersEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kRemindersEnabled, enabled);
  }

  /// 并行写入全部 UI 偏好（v1.9.4：原实现串行 await 12 次平台通道，
  /// 点开关时落盘耗时叠加导致肉眼可见的卡顿，改为 Future.wait 一次并发提交）。
  Future<void> saveUiPrefs(UiPrefs ui) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait<void>([
      prefs.setString(_kThemeMode, ui.themeMode),
      prefs.setString(_kSkinId, ui.skinId),
      prefs.setString(_kAccentId, ui.accentId),
      prefs.setString(_kFontScale, ui.fontScale),
      prefs.setString(_kLang, ui.lang),
      prefs.setString(_kActiveTab, ui.activeTab.name),
      prefs.setBool(_kCompactWeek, ui.compactWeek),
      prefs.setString(_kTasksViewMode, ui.tasksViewMode),
      prefs.setBool(_kRemindersEnabled, ui.remindersEnabled),
      prefs.setBool(_kHapticsEnabled, ui.hapticsEnabled),
      prefs.setStringList(_kRecentSearches, ui.recentSearches.take(8).toList()),
      prefs.setString(_kIgnoredUpdateVersion, ui.ignoredUpdateVersion),
      prefs.setString(_kNavStyle, UiPrefs.normalizeNavStyle(ui.navStyle)),
    ]);
  }

  Future<SyncConfig> loadSyncConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final providerRaw = prefs.getString(_kSyncProvider) ?? 'gitee';
    final provider = SyncProvider.values.firstWhere(
      (p) => p.name == providerRaw,
      orElse: () => SyncProvider.gitee,
    );
    String token = '';
    try {
      token = await _secureStorage.read(key: _kSyncTokenSecure) ?? '';
    } catch (_) {
      token = '';
    }
    return SyncConfig(
      provider: provider,
      repo: prefs.getString(_kSyncRepo) ?? '',
      branch: prefs.getString(_kSyncBranch) ?? 'main',
      token: token,
      autoPull: prefs.getBool(_kSyncAutoPull) ?? true,
      autoPush: prefs.getBool(_kSyncAutoPush) ?? false,
    );
  }

  Future<void> saveSyncConfig(SyncConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSyncProvider, config.provider.name);
    await prefs.setString(_kSyncRepo, config.repo.trim());
    await prefs.setString(
      _kSyncBranch,
      config.branch.trim().isEmpty ? 'main' : config.branch.trim(),
    );
    await prefs.setBool(_kSyncAutoPull, config.autoPull);
    await prefs.setBool(_kSyncAutoPush, config.autoPush);
    try {
      if (config.token.trim().isEmpty) {
        await _secureStorage.delete(key: _kSyncTokenSecure);
      } else {
        await _secureStorage.write(
          key: _kSyncTokenSecure,
          value: config.token.trim(),
        );
      }
    } catch (_) {
      // Ignore secure storage error in headless test environments.
    }
  }

  Future<void> clearSyncConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSyncProvider);
    await prefs.remove(_kSyncRepo);
    await prefs.remove(_kSyncBranch);
    await prefs.remove(_kSyncAutoPull);
    await prefs.remove(_kSyncAutoPush);
    try {
      await _secureStorage.delete(key: _kSyncTokenSecure);
    } catch (_) {}
  }
}
