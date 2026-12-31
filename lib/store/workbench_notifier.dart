import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/doc_move.dart';
import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';
import 'package:anchor_mobile/domain/knowledge_graph.dart';
import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/l10n/app_lang.dart';
import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/reminder_service.dart';
import 'package:anchor_mobile/services/zip_extract.dart';
import 'package:anchor_mobile/storage/local_storage.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_state.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const int kAutoPullIntervalMs = 5 * 60 * 1000;
const Duration kAutoPushDebounce = Duration(milliseconds: 2500);

final localStorageProvider = Provider<LocalFileStorageAdapter>(
  (_) => LocalFileStorageAdapter(),
);

final prefsStoreProvider = Provider<PrefsStore>((_) => PrefsStore());

/// 远端客户端工厂（默认按同步配置创建）。测试用 override 注入假客户端，避免真实网络请求。
final remoteClientProvider = Provider<RemoteClient Function(SyncConfig)>(
  (_) => createRemoteClient,
);

final workbenchProvider =
    NotifierProvider<WorkbenchNotifier, WorkbenchState>(WorkbenchNotifier.new);

class WorkbenchNotifier extends Notifier<WorkbenchState> {
  Timer? _pushDebounceTimer;
  Timer? _toastTimer;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  int _toastSeq = 0;
  int _lastAutoPullAt = 0;

  LocalFileStorageAdapter get _storage => ref.read(localStorageProvider);
  PrefsStore get _prefs => ref.read(prefsStoreProvider);
  RemoteClient Function(SyncConfig) get _createClient => ref.read(remoteClientProvider);
  AnchorStrings get _s => AnchorStrings(state.uiPrefs.lang);

  @override
  WorkbenchState build() {
    ref.onDispose(() {
      _pushDebounceTimer?.cancel();
      _toastTimer?.cancel();
      _connSub?.cancel();
    });
    return WorkbenchState.initial();
  }

  Future<void> init() async {
    if (state.initialized) return;
    final uiPrefs = await _prefs.loadUiPrefs();
    final syncConfig = await _prefs.loadSyncConfig();
    final workspace = await _storage.loadWorkspace();
    final syncState = await _storage.loadSyncState();
    final docsTree = await _storage.loadDocsTree();
    final pinnedDocs = await _storage.loadPinnedDocs();

    // 同步全局语言上下文：服务层的同步错误 / 通知标题等无 BuildContext 代码读它
    AppLang.code = uiPrefs.lang;

    state = state.copyWith(
      initialized: true,
      today: todayStr(),
      uiPrefs: uiPrefs,
      syncConfig: syncConfig,
      workspace: workspace,
      syncState: syncState,
      docsTree: docsTree,
      pinnedDocs: pinnedDocs,
    );

    _listenConnectivity();

    if (syncConfig.isConfigured && syncConfig.autoPull) {
      unawaited(maybeAutoPull());
    }
  }

  /// 预热后台服务（v1.9.5）：把通知插件的时区数据解析与初始化移出
  /// 首次点击「本地待办提醒」开关的交互路径，避免第一次点开关时在主 isolate
  /// 同步解析整包时区数据而明显卡顿。仅在应用启动完成后的空闲帧调用一次。
  static bool _warmedUp = false;
  void warmUpServices() {
    if (_warmedUp) return;
    _warmedUp = true;
    unawaited(ReminderService.instance.ensureInitialized());
  }

  void _listenConnectivity() {
    try {
      _connSub?.cancel();
      _connSub = Connectivity().onConnectivityChanged.listen((results) {
        final online = results.any((r) => r != ConnectivityResult.none);
        if (online && state.syncConfig.isConfigured) {
          if (state.syncState.dirty && state.syncConfig.autoPush) {
            _scheduleAutoPush();
          } else if (state.syncConfig.autoPull) {
            unawaited(maybeAutoPull());
          }
        }
      });
    } catch (_) {
      // Headless / test environment without platform channel.
    }
  }

  void refreshToday() {
    final nowDay = todayStr();
    if (nowDay != state.today) {
      state = state.copyWith(today: nowDay);
    }
  }

  Future<void> onAppResumed() async {
    refreshToday();
    if (state.syncConfig.isConfigured && state.syncConfig.autoPull) {
      await maybeAutoPull();
    }
  }

  Future<void> maybeAutoPull() async {
    if (state.syncing || !state.syncConfig.isConfigured) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastAutoPullAt < kAutoPullIntervalMs) return;
    _lastAutoPullAt = now;
    await syncNow(silent: true);
  }

  void _scheduleAutoPush() {
    if (!state.syncConfig.isConfigured || !state.syncConfig.autoPush) return;
    _pushDebounceTimer?.cancel();
    _pushDebounceTimer = Timer(kAutoPushDebounce, () {
      if (!state.syncing) {
        unawaited(syncNow(silent: true));
      }
    });
  }

  // ── Toast ──────────────────────────────────────────────────────────────────

  void showToast(
    String text, {
    bool isError = false,
    String? actionLabel,
    void Function()? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    _toastTimer?.cancel();
    final id = ++_toastSeq;
    state = state.copyWith(
      toast: ToastMessage(
        id: id,
        text: text,
        isError: isError,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    );
    _toastTimer = Timer(duration, () {
      if (state.toast?.id == id) {
        state = state.copyWith(toast: null);
      }
    });
  }

  void dismissToast() {
    _toastTimer?.cancel();
    state = state.copyWith(toast: null);
  }

  // ── UI Preferences ─────────────────────────────────────────────────────────

  /// 更新 UI 偏好：先同步更新内存状态（界面立即响应），再异步落盘。
  ///
  /// v1.9.4：落盘改为 `Future.wait` 并行；全局触感开关 [HapticTap] 在这里同步，
  /// 不再依赖 `AnchorApp.build` 每次重建时兜底（避免 watch 整份 uiPrefs 造成整树重建卡顿）。
  Future<void> updateUiPrefs(UiPrefs Function(UiPrefs) updater) async {
    final next = updater(state.uiPrefs);
    if (next.hapticsEnabled != state.uiPrefs.hapticsEnabled) {
      HapticTap.setEnabled(next.hapticsEnabled);
    }
    AppLang.code = next.lang;
    state = state.copyWith(uiPrefs: next);
    await _prefs.saveUiPrefs(next);
  }

  /// 切换当前页签（v1.9.1 卡顿修复）。
  ///
  /// 为什么单独开方法：切页签不写 `uiPrefs`，避免 `ref.watch(workbenchProvider)`
  /// 的壳层与 `AnchorApp` 的 `select(uiPrefs)` 被触发（换主题、重建 MaterialApp、
  /// 重算 5 个页签）。这里只落盘页签名并标记 `activeTab` 已由 `AnchorShell` 局部状态处理，
  /// 下次冷启动由 `PrefsStore.loadUiPrefs` 读回上次页签。
  Future<void> saveActiveTab(AnchorTab tab) async {
    await _prefs.saveActiveTab(tab);
  }

  // ── Sync Config & Operations ───────────────────────────────────────────────

  Future<void> saveSyncConfig(SyncConfig config) async {
    state = state.copyWith(syncConfig: config, lastSyncError: null);
    await _prefs.saveSyncConfig(config);
  }

  Future<String> testConnection(SyncConfig config) async {
    final client = createRemoteClient(config);
    final branch = config.branch.trim().isEmpty ? 'main' : config.branch.trim();
    final info = await client.getBranch(branch);
    final entries = await client.getTree(info.sha);
    final docCount = entries.where((e) => e.path.startsWith('docs/')).length;
    final shortSha = info.sha.substring(0, info.sha.length >= 7 ? 7 : info.sha.length);
    return _s.t(
      '连接成功 · HEAD $shortSha · 仓库文件 ${entries.length}（文档 $docCount）',
      'Connected · HEAD $shortSha · ${entries.length} files ($docCount docs)',
    );
  }

  Future<bool> syncNow({bool silent = false}) async {
    if (state.syncing) return false;
    if (!state.syncConfig.isConfigured) {
      if (!silent) {
        showToast(_s.t('请先配置 Git 同步仓库与令牌', 'Please configure Git sync first'), isError: true);
      }
      return false;
    }

    state = state.copyWith(syncing: true, lastSyncError: null);
    try {
      final result = await runSync(
        config: state.syncConfig,
        storage: _storage,
      );
      _lastAutoPullAt = DateTime.now().millisecondsSinceEpoch;
      state = state.copyWith(
        syncing: false,
        workspace: result.workspace,
        syncState: result.syncState,
        docsTree: result.docsTree,
        lastSyncError: null,
      );
      if (!silent) {
        final conflictHint = result.conflicts.isNotEmpty
            ? _s.t('（冲突副本 ${result.conflicts.length}）', ' (${result.conflicts.length} conflicts)')
            : '';
        showToast(
          _s.t(
            '同步完成 · 拉取 ${result.pulled.length} · 推送 ${result.pushed.length}$conflictHint',
            'Synced · pulled ${result.pulled.length} · pushed ${result.pushed.length}$conflictHint',
          ),
        );
      }
      return true;
    } catch (e) {
      final msg = e is SyncError ? e.message : redactTokenInUrl(e.toString());
      state = state.copyWith(syncing: false, lastSyncError: msg);
      if (!silent) {
        showToast(msg, isError: true);
      }
      return false;
    }
  }

  Future<void> clearLocalData() async {
    _pushDebounceTimer?.cancel();
    await _storage.clearAllData();
    state = state.copyWith(
      workspace: createEmptyWorkspace(),
      syncState: const SyncState(),
      docsTree: const <DocEntry>[],
      pinnedDocs: const <String>[],
      lastSyncError: null,
    );
    showToast(_s.t('已清空本地缓存与工作区', 'Local cache and workspace cleared'));
  }

  // ── Internal Persistence Helpers ───────────────────────────────────────────

  Future<void> _commitWorkspace(WorkspaceData next, {required String shard}) async {
    final dirtyShards = <String>{...state.syncState.dirtyShards, shard}.toList();
    final nextSync = SyncState(
      lastSyncAt: state.syncState.lastSyncAt,
      lastSyncedShas: state.syncState.lastSyncedShas,
      docsBaseShas: state.syncState.docsBaseShas,
      assetShas: state.syncState.assetShas,
      docUpdatedAt: state.syncState.docUpdatedAt,
      dirty: true,
      dirtyShards: dirtyShards,
      dirtyDocs: state.syncState.dirtyDocs,
      pendingDeletes: state.syncState.pendingDeletes,
      linkIndex: state.syncState.linkIndex,
      pendingLinkCheck: state.syncState.pendingLinkCheck,
      lastHeadSha: state.syncState.lastHeadSha,
    );
    state = state.copyWith(workspace: next, syncState: nextSync);
    await _storage.saveWorkspace(next);
    await _storage.saveSyncState(nextSync);
    if (shard == 'tasks.json' && state.uiPrefs.remindersEnabled) {
      unawaited(ReminderService.instance.rescheduleAll(next.tasks, enabled: true));
    }
    _scheduleAutoPush();
  }

  // ── Task CRUD ──────────────────────────────────────────────────────────────

  Future<void> saveTask({
    String? id,
    required String title,
    String note = '',
    int prio = 2,
    String status = 'todo',
    String due = '',
    String projectId = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final done = status == 'done';
    final tasks = List<Task>.from(state.workspace.tasks);
    final idx = id == null ? -1 : tasks.indexWhere((t) => t.id == id);

    if (idx >= 0) {
      final old = tasks[idx];
      tasks[idx] = normalizeTask(
        Task(
          id: old.id,
          title: title.trim(),
          note: note,
          prio: prio,
          status: status,
          due: due,
          startDate: old.startDate,
          startTime: old.startTime,
          endTime: old.endTime,
          order: old.order,
          done: done,
          doneAt: done ? (old.doneAt ?? now) : null,
          projectId: projectId,
          rolls: old.rolls,
          carriedDate: old.carriedDate,
          attachments: old.attachments,
          createdAt: old.createdAt,
          updatedAt: now,
          deletedAt: null,
        ),
      );
    } else {
      tasks.insert(
        0,
        normalizeTask(
          Task(
            id: createId(),
            title: title.trim(),
            note: note,
            prio: prio,
            status: status,
            due: due,
            done: done,
            doneAt: done ? now : null,
            projectId: projectId,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      );
    }

    final next = WorkspaceData(
      meta: state.workspace.meta,
      tasks: tasks,
      projects: state.workspace.projects,
      notes: state.workspace.notes,
      stickies: state.workspace.stickies,
    );
    await _commitWorkspace(next, shard: 'tasks.json');
  }

  Future<void> toggleTaskDone(String taskId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = state.workspace.tasks.map((t) {
      if (t.id != taskId) return t;
      final nextDone = !t.done;
      return normalizeTask(
        Task(
          id: t.id,
          title: t.title,
          note: t.note,
          prio: t.prio,
          status: nextDone ? 'done' : 'todo',
          due: t.due,
          startDate: t.startDate,
          startTime: t.startTime,
          endTime: t.endTime,
          order: t.order,
          done: nextDone,
          doneAt: nextDone ? now : null,
          projectId: t.projectId,
          rolls: t.rolls,
          carriedDate: t.carriedDate,
          attachments: t.attachments,
          createdAt: t.createdAt,
          updatedAt: now,
          deletedAt: t.deletedAt,
        ),
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
  }

  Future<void> updateTaskDue(String taskId, String due) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = state.workspace.tasks.map((t) {
      if (t.id != taskId) return t;
      return Task(
        id: t.id,
        title: t.title,
        note: t.note,
        prio: t.prio,
        status: t.status,
        due: due,
        startDate: t.startDate,
        startTime: t.startTime,
        endTime: t.endTime,
        order: t.order,
        done: t.done,
        doneAt: t.doneAt,
        projectId: t.projectId,
        rolls: t.rolls,
        carriedDate: t.carriedDate,
        attachments: t.attachments,
        createdAt: t.createdAt,
        updatedAt: now,
        deletedAt: t.deletedAt,
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
  }

  Future<void> softDeleteTask(String taskId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = state.workspace.tasks.map((t) {
      if (t.id != taskId) return t;
      return Task(
        id: t.id,
        title: t.title,
        note: t.note,
        prio: t.prio,
        status: t.status,
        due: t.due,
        startDate: t.startDate,
        startTime: t.startTime,
        endTime: t.endTime,
        order: t.order,
        done: t.done,
        doneAt: t.doneAt,
        projectId: t.projectId,
        rolls: t.rolls,
        carriedDate: t.carriedDate,
        attachments: t.attachments,
        createdAt: t.createdAt,
        updatedAt: now,
        deletedAt: now,
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );

    showToast(
      _s.t('已删除待办', 'Task deleted'),
      actionLabel: _s.undo,
      onAction: () => unawaited(restoreTask(taskId)),
    );
  }

  Future<void> restoreTask(String taskId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = state.workspace.tasks.map((t) {
      if (t.id != taskId) return t;
      return Task(
        id: t.id,
        title: t.title,
        note: t.note,
        prio: t.prio,
        status: t.status,
        due: t.due,
        startDate: t.startDate,
        startTime: t.startTime,
        endTime: t.endTime,
        order: t.order,
        done: t.done,
        doneAt: t.doneAt,
        projectId: t.projectId,
        rolls: t.rolls,
        carriedDate: t.carriedDate,
        attachments: t.attachments,
        createdAt: t.createdAt,
        updatedAt: now,
        deletedAt: null,
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
  }

  Future<int> postponeOverdueTasks() async {
    final today = state.today;
    final now = DateTime.now().millisecondsSinceEpoch;
    var count = 0;
    final tasks = state.workspace.tasks.map((t) {
      if (t.isActive && !t.done && t.due.isNotEmpty && t.due.compareTo(today) < 0) {
        count++;
        return Task(
          id: t.id,
          title: t.title,
          note: t.note,
          prio: t.prio,
          status: t.status,
          due: today,
          startDate: t.startDate,
          startTime: t.startTime,
          endTime: t.endTime,
          order: t.order,
          done: t.done,
          doneAt: t.doneAt,
          projectId: t.projectId,
          rolls: t.rolls + 1,
          carriedDate: today,
          attachments: t.attachments,
          createdAt: t.createdAt,
          updatedAt: now,
          deletedAt: t.deletedAt,
        );
      }
      return t;
    }).toList();

    if (count > 0) {
      await _commitWorkspace(
        WorkspaceData(
          meta: state.workspace.meta,
          tasks: tasks,
          projects: state.workspace.projects,
          notes: state.workspace.notes,
          stickies: state.workspace.stickies,
        ),
        shard: 'tasks.json',
      );
      showToast(_s.t('已顺延 $count 条逾期任务到今天', 'Moved $count overdue tasks to today'));
    }
    return count;
  }

  // ── Project CRUD ───────────────────────────────────────────────────────────

  Future<Project> addProject(String name, String color) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final project = Project(
      id: createId(),
      name: name.trim(),
      color: color,
      createdAt: now,
      updatedAt: now,
    );
    final projects = <Project>[...state.workspace.projects, project];
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: state.workspace.tasks,
        projects: projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'projects.json',
    );
    return project;
  }

  // ── Note CRUD ──────────────────────────────────────────────────────────────

  Future<void> saveNote({
    String? id,
    required String text,
    List<String> tags = const <String>[],
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanTags = tags
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .take(6)
        .toList();
    final notes = List<Note>.from(state.workspace.notes);
    final idx = id == null ? -1 : notes.indexWhere((n) => n.id == id);
    if (idx >= 0) {
      final old = notes[idx];
      notes[idx] = Note(
        id: old.id,
        text: text,
        tags: cleanTags,
        attachments: old.attachments,
        createdAt: old.createdAt,
        updatedAt: now,
        deletedAt: null,
      );
    } else {
      notes.insert(
        0,
        Note(
          id: createId(),
          text: text,
          tags: cleanTags,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: state.workspace.tasks,
        projects: state.workspace.projects,
        notes: notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'notes.json',
    );
  }

  Future<void> softDeleteNote(String noteId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final notes = state.workspace.notes.map((n) {
      if (n.id != noteId) return n;
      return Note(
        id: n.id,
        text: n.text,
        tags: n.tags,
        attachments: n.attachments,
        createdAt: n.createdAt,
        updatedAt: now,
        deletedAt: now,
      );
    }).toList();
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: state.workspace.tasks,
        projects: state.workspace.projects,
        notes: notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'notes.json',
    );
    showToast(
      _s.t('已删除随手记', 'Note deleted'),
      actionLabel: _s.undo,
      onAction: () => unawaited(restoreNote(noteId)),
    );
  }

  Future<void> restoreNote(String noteId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final notes = state.workspace.notes.map((n) {
      if (n.id != noteId) return n;
      return Note(
        id: n.id,
        text: n.text,
        tags: n.tags,
        attachments: n.attachments,
        createdAt: n.createdAt,
        updatedAt: now,
        deletedAt: null,
      );
    }).toList();
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: state.workspace.tasks,
        projects: state.workspace.projects,
        notes: notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'notes.json',
    );
  }

  Future<void> convertNoteToTask(Note note) async {
    final firstLine = note.text
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^[#>\-\*\s]+'), '').trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (firstLine.isEmpty) {
      showToast(_s.t('随手记内容为空，无法转换', 'Empty note cannot be converted'), isError: true);
      return;
    }
    final title = firstLine.length > 140 ? firstLine.substring(0, 140) : firstLine;
    await saveTask(
      title: title,
      note: note.text,
      due: state.today,
    );
    showToast(_s.t('已转为今日待办', 'Converted to today task'));
  }

  // ── Knowledge Docs ─────────────────────────────────────────────────────────

  Future<void> togglePinDoc(String relPath) async {
    final norm = normalizeDocRelPath(relPath);
    final list = List<String>.from(state.pinnedDocs);
    if (list.contains(norm)) {
      list.remove(norm);
    } else {
      list.insert(0, norm);
    }
    state = state.copyWith(pinnedDocs: list);
    await _storage.savePinnedDocs(list);
  }

  Future<CachedDoc?> loadDocContent(String relPath) async {
    final norm = normalizeDocRelPath(relPath);
    final cached = await _storage.loadCachedDoc(norm);
    if (cached != null && cached.dirty) return cached;
    if (!state.syncConfig.isConfigured) return cached;

    try {
      final client = createRemoteClient(state.syncConfig);
      final branch = state.syncConfig.branch.trim().isEmpty
          ? 'main'
          : state.syncConfig.branch.trim();
      final remote = await client.getFileContent('docs/$norm', branch);
      final doc = CachedDoc(
        relPath: norm,
        content: remote.text,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        sha: remote.sha,
        baseSha: remote.sha,
        dirty: false,
      );
      await _storage.saveCachedDoc(doc);
      return doc;
    } catch (_) {
      // Fallback to cached copy when offline
    }
    return cached;
  }

  Future<Uint8List?> loadDocBinary(String relPath) async {
    final norm = normalizeDocRelPath(relPath);
    final cached = await _storage.loadCachedBlob(norm);
    if (cached != null) return cached;
    if (!state.syncConfig.isConfigured) return null;

    final client = createRemoteClient(state.syncConfig);
    final branch = state.syncConfig.branch.trim().isEmpty
        ? 'main'
        : state.syncConfig.branch.trim();
    final sha = state.syncState.docsBaseShas[norm];
    if (sha != null && sha.isNotEmpty) {
      final bytes = await client.getBlobBytes(sha);
      await _storage.saveCachedBlob(norm, bytes);
      return bytes;
    }
    final info = await client.getBranch(branch);
    final tree = await client.getTree(info.sha);
    final match = tree.where((e) => e.path == 'docs/$norm').firstOrNull;
    if (match == null) return null;
    final bytes = await client.getBlobBytes(match.sha);
    await _storage.saveCachedBlob(norm, bytes);
    return bytes;
  }

  /// 读取文档正文引用的图片/附件二进制（对齐 PC 附件资源加载链路）。
  ///
  /// 入参 [assetRelPath] 为 `resolveDocAssetRelPath` 的产物：
  /// - `attachments/<id>.<ext>`：仓库根下附件，同步树中已登记在 `assetShas['attachments/...']`；
  /// - 其余视为 `docs/` 下的随文资源，同步树中登记在 `assetShas['docs/...']`。
  ///
  /// 命中顺序：本地 blob 缓存 → `assetShas` 中的 git blob sha 直取 → 拉取 branch tree 定位。
  /// 返回 `null` 表示远端未找到该资源，由调用方展示降级卡片。
  Future<Uint8List?> loadAttachmentBytes(String assetRelPath) async {
    final norm = normalizeDocRelPath(assetRelPath);
    if (norm.isEmpty) return null;
    final cached = await _storage.loadCachedBlob(norm);
    if (cached != null) return cached;
    if (!state.syncConfig.isConfigured) return null;

    final repoPath = norm.startsWith('attachments/') || norm.startsWith('docs/') ? norm : 'docs/$norm';
    final client = createRemoteClient(state.syncConfig);
    final sha = state.syncState.assetShas[repoPath];
    if (sha != null && sha.isNotEmpty) {
      final bytes = await client.getBlobBytes(sha);
      await _storage.saveCachedBlob(norm, bytes);
      return bytes;
    }
    final branch = state.syncConfig.branch.trim().isEmpty ? 'main' : state.syncConfig.branch.trim();
    final info = await client.getBranch(branch);
    final tree = await client.getTree(info.sha);
    final match = tree.where((e) => e.path == repoPath).firstOrNull;
    if (match == null) return null;
    final bytes = await client.getBlobBytes(match.sha);
    await _storage.saveCachedBlob(norm, bytes);
    return bytes;
  }

  /// Reads all locally cached Markdown documents for instant initial Knowledge Planet rendering.
  Future<Map<String, String>> loadAllCachedDocContents() async {
    final contents = <String, String>{};
    for (final entry in state.docsTree) {
      if (entry.isDir) continue;
      final norm = normalizeDocRelPath(entry.relPath);
      if (!isMarkdownDocPath(norm)) continue;
      final cached = await _storage.loadCachedDoc(norm);
      if (cached != null) {
        contents[norm] = cached.content;
      }
    }
    return contents;
  }

  /// Scans all Markdown documents in `docsTree` for Knowledge Planet graph indexing:
  /// - When uncached Markdown docs `>= 8`, prefers 1 single HTTP request via
  ///   `downloadArchiveZip(branch)` + in-memory `extractDocsMarkdownFromZip` to completely
  ///   avoid Gitee per-file rate limits;
  /// - Automatically falls back to the gentle throttled per-file scanner (2-way concurrency
  ///   + 120ms delay + 1800ms rate-limit backoff + 5-fail circuit breaker) if archive
  ///   download/extraction fails or yields no entries.
  Future<Map<String, String>> indexAllDocsForGraph({
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
    void Function(int fetchedCount)? onArchiveComplete,
    void Function({
      required int fetchedCount,
      required int failedCount,
      required int remainingCount,
      required bool rateLimited,
      required bool cancelled,
    })? onSummary,
  }) async {
    final mdPaths = <String>[];
    for (final entry in state.docsTree) {
      if (entry.isDir) continue;
      final norm = normalizeDocRelPath(entry.relPath);
      if (isMarkdownDocPath(norm)) {
        mdPaths.add(norm);
      }
    }

    final total = mdPaths.length;
    final contents = <String, String>{};
    final uncached = <String>[];
    var done = 0;

    for (final norm in mdPaths) {
      final cached = await _storage.loadCachedDoc(norm);
      if (cached != null) {
        contents[norm] = cached.content;
        done++;
      } else {
        uncached.add(norm);
      }
    }
    onProgress?.call(done, total);

    if (uncached.isEmpty || !state.syncConfig.isConfigured) {
      onSummary?.call(
        fetchedCount: 0,
        failedCount: 0,
        remainingCount: uncached.length,
        rateLimited: false,
        cancelled: false,
      );
      return contents;
    }

    final client = _createClient(state.syncConfig);
    final branch = state.syncConfig.branch.trim().isEmpty
        ? 'main'
        : state.syncConfig.branch.trim();

    Future<void> persistLinkIndexUpdates(Map<String, String> newlyLoaded) async {
      if (newlyLoaded.isEmpty) return;
      final cur = state.syncState;
      final nextLinkIndex = Map<String, List<String>>.from(cur.linkIndex);
      for (final entry in newlyLoaded.entries) {
        nextLinkIndex[entry.key] = extractMarkdownDocTargets(entry.value, entry.key);
      }
      final nextSyncState = SyncState(
        lastSyncAt: cur.lastSyncAt,
        lastSyncedShas: cur.lastSyncedShas,
        docsBaseShas: cur.docsBaseShas,
        assetShas: cur.assetShas,
        docUpdatedAt: cur.docUpdatedAt,
        dirty: cur.dirty,
        dirtyShards: cur.dirtyShards,
        dirtyDocs: cur.dirtyDocs,
        pendingDeletes: cur.pendingDeletes,
        linkIndex: nextLinkIndex,
        pendingLinkCheck: cur.pendingLinkCheck,
        lastHeadSha: cur.lastHeadSha,
      );
      await _storage.saveSyncState(nextSyncState);
      state = state.copyWith(syncState: nextSyncState);
    }

    // 优先策略：未缓存 Markdown >= 8 篇时，1 次 HTTP 下载仓库 ZIP 归档包内存解压，彻底规避限流
    const kArchiveThreshold = 8;
    if (uncached.length >= kArchiveThreshold && !(isCancelled?.call() ?? false)) {
      try {
        final zipBytes = await client.downloadArchiveZip(branch);
        if (isCancelled?.call() ?? false) {
          onSummary?.call(
            fetchedCount: 0,
            failedCount: 0,
            remainingCount: uncached.length,
            rateLimited: false,
            cancelled: true,
          );
          return contents;
        }
        if (zipBytes.isNotEmpty) {
          final wantedSet = uncached.toSet();
          final extracted = extractDocsMarkdownFromZip(zipBytes, wantedSet);
          if (extracted.isNotEmpty) {
            final now = DateTime.now().millisecondsSinceEpoch;
            final baseShas = state.syncState.docsBaseShas;
            for (final entry in extracted.entries) {
              if (isCancelled?.call() ?? false) break;
              final norm = entry.key;
              final sha = baseShas[norm];
              final doc = CachedDoc(
                relPath: norm,
                content: entry.value,
                updatedAt: now,
                sha: sha,
                baseSha: sha,
                dirty: false,
              );
              await _storage.saveCachedDoc(doc);
              contents[norm] = doc.content;
              done++;
              onProgress?.call(done, total);
            }
            await persistLinkIndexUpdates(extracted);
            final fetched = extracted.length;
            final remaining = (uncached.length - fetched).clamp(0, uncached.length);
            final cancelled = isCancelled?.call() ?? false;
            if (!cancelled) {
              onArchiveComplete?.call(fetched);
              showToast(
                _s.t(
                  '归档极速建图完成，本次补全 $fetched 篇文档航线',
                  'Archive fast-index complete: $fetched docs synced',
                ),
              );
            }
            onSummary?.call(
              fetchedCount: fetched,
              failedCount: 0,
              remainingCount: remaining,
              rateLimited: false,
              cancelled: cancelled,
            );
            return contents;
          }
        }
      } catch (_) {
        // 归档接口不可用、超时或包损坏时无缝回退至温和节流逐篇扫描
      }
    }

    const maxConcurrency = 2;
    const maxConsecutiveFail = 5;
    final rateLimitRe = RegExp(
      r'429|403|rate|limit|too many|频繁|限流|超限',
      caseSensitive: false,
    );

    bool isRateLimitError(Object err) => rateLimitRe.hasMatch(err.toString());

    var cursor = 0;
    var fetchedCount = 0;
    var failedCount = 0;
    var consecutiveFailed = 0;
    var rateLimited = false;
    final newlyFetched = <String, String>{};

    Future<void> worker() async {
      while (!rateLimited && !(isCancelled?.call() ?? false)) {
        final idx = cursor++;
        if (idx >= uncached.length) break;
        final norm = uncached[idx];

        Future<bool> fetchOnce() async {
          final remote = await client.getFileContent('docs/$norm', branch);
          final doc = CachedDoc(
            relPath: norm,
            content: remote.text,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            sha: remote.sha,
            baseSha: remote.sha,
            dirty: false,
          );
          await _storage.saveCachedDoc(doc);
          contents[norm] = doc.content;
          newlyFetched[norm] = doc.content;
          return true;
        }

        var succeeded = false;
        try {
          succeeded = await fetchOnce();
        } catch (err) {
          // 命中 403/429/限流时退避 1800ms 重试一次
          if (!rateLimited && !(isCancelled?.call() ?? false) && isRateLimitError(err)) {
            await Future<void>.delayed(const Duration(milliseconds: 1800));
            if (!rateLimited && !(isCancelled?.call() ?? false)) {
              try {
                succeeded = await fetchOnce();
              } catch (_) {
                succeeded = false;
              }
            }
          }
        }

        if (succeeded) {
          fetchedCount++;
          consecutiveFailed = 0;
        } else {
          failedCount++;
          consecutiveFailed++;
          if (consecutiveFailed >= maxConsecutiveFail) {
            rateLimited = true;
          }
        }
        done++;
        onProgress?.call(done, total);

        // 120ms 温和节流，降低触发 Gitee 瞬时频率限制的概率
        if (!rateLimited && !(isCancelled?.call() ?? false) && cursor < uncached.length) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
      }
    }

    final workerCount = uncached.length < maxConcurrency ? uncached.length : maxConcurrency;
    await Future.wait(List<Future<void>>.generate(workerCount, (_) => worker()));
    await persistLinkIndexUpdates(newlyFetched);

    final remainingCount = (uncached.length - fetchedCount).clamp(0, uncached.length);
    onSummary?.call(
      fetchedCount: fetchedCount,
      failedCount: failedCount,
      remainingCount: remainingCount,
      rateLimited: rateLimited,
      cancelled: isCancelled?.call() ?? false,
    );
    return contents;
  }

  Future<void> saveDocContent(String relPath, String content) async {
    final norm = normalizeDocRelPath(relPath);
    if (!isMarkdownDocPath(norm)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final prev = await _storage.loadCachedDoc(norm);
    final baseSha = prev?.baseSha ?? state.syncState.docsBaseShas[norm];
    final doc = CachedDoc(
      relPath: norm,
      content: content,
      updatedAt: now,
      sha: prev?.sha,
      baseSha: baseSha,
      dirty: true,
    );
    await _storage.saveCachedDoc(doc);

    // Ensure entry exists in local docsTree
    final tree = List<DocEntry>.from(state.docsTree);
    var parent = getParentRelPath(norm);
    while (parent.isNotEmpty) {
      if (!tree.any((e) => e.relPath == parent)) {
        tree.add(DocEntry(relPath: parent, name: getBaseName(parent), isDir: true));
      }
      parent = getParentRelPath(parent);
    }
    final existingIdx = tree.indexWhere((e) => e.relPath == norm);
    final updatedEntry = DocEntry(
      relPath: norm,
      name: getBaseName(norm),
      isDir: false,
      updatedAt: now,
      size: content.length,
    );
    if (existingIdx >= 0) {
      tree[existingIdx] = updatedEntry;
    } else {
      tree.add(updatedEntry);
    }

    final dirtyDocs = <String>{...state.syncState.dirtyDocs, norm}.toList();
    final docUpdatedAt = Map<String, int>.from(state.syncState.docUpdatedAt)
      ..[norm] = now;
    final nextSync = SyncState(
      lastSyncAt: state.syncState.lastSyncAt,
      lastSyncedShas: state.syncState.lastSyncedShas,
      docsBaseShas: state.syncState.docsBaseShas,
      assetShas: state.syncState.assetShas,
      docUpdatedAt: docUpdatedAt,
      dirty: true,
      dirtyShards: state.syncState.dirtyShards,
      dirtyDocs: dirtyDocs,
      pendingDeletes: state.syncState.pendingDeletes,
      linkIndex: state.syncState.linkIndex,
      pendingLinkCheck: state.syncState.pendingLinkCheck,
      lastHeadSha: state.syncState.lastHeadSha,
    );

    state = state.copyWith(docsTree: tree, syncState: nextSync);
    await _storage.saveDocsTree(tree);
    await _storage.saveSyncState(nextSync);
    showToast(_s.t('已保存到本地队列', 'Saved to local sync queue'));
    _scheduleAutoPush();
  }

  // ── Phase 3: Task Status, Project Delete, Trash, Search, Reminders, Backup ─

  Future<void> setTaskStatus(String taskId, String status) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final done = status == 'done';
    final tasks = state.workspace.tasks.map((t) {
      if (t.id != taskId) return t;
      return normalizeTask(
        Task(
          id: t.id,
          title: t.title,
          note: t.note,
          prio: t.prio,
          status: status,
          due: t.due,
          startDate: t.startDate,
          startTime: t.startTime,
          endTime: t.endTime,
          order: t.order,
          done: done,
          doneAt: done ? (t.doneAt ?? now) : null,
          projectId: t.projectId,
          rolls: t.rolls,
          carriedDate: t.carriedDate,
          attachments: t.attachments,
          createdAt: t.createdAt,
          updatedAt: now,
          deletedAt: t.deletedAt,
        ),
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
  }

  /// Soft-deletes a project while keeping its tasks unbound (`projectId = ''`).
  Future<void> softDeleteProject(String projectId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final projects = state.workspace.projects.map((p) {
      if (p.id != projectId) return p;
      return Project(
        id: p.id,
        name: p.name,
        color: p.color,
        createdAt: p.createdAt,
        updatedAt: now,
        deletedAt: now,
      );
    }).toList();
    final tasks = state.workspace.tasks.map((t) {
      if (t.projectId != projectId) return t;
      return Task(
        id: t.id,
        title: t.title,
        note: t.note,
        prio: t.prio,
        status: t.status,
        due: t.due,
        startDate: t.startDate,
        startTime: t.startTime,
        endTime: t.endTime,
        order: t.order,
        done: t.done,
        doneAt: t.doneAt,
        projectId: '',
        rolls: t.rolls,
        carriedDate: t.carriedDate,
        attachments: t.attachments,
        createdAt: t.createdAt,
        updatedAt: now,
        deletedAt: t.deletedAt,
      );
    }).toList();

    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'projects.json',
    );
    showToast(_s.t('已删除项目（任务已保留）', 'Project deleted (tasks kept)'));
  }

  Future<void> purgeDeletedTask(String taskId) async {
    final tasks = state.workspace.tasks.where((t) => t.id != taskId).toList();
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
  }

  Future<void> purgeDeletedNote(String noteId) async {
    final notes = state.workspace.notes.where((n) => n.id != noteId).toList();
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: state.workspace.tasks,
        projects: state.workspace.projects,
        notes: notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'notes.json',
    );
  }

  Future<void> emptyTrash() async {
    final tasks = state.workspace.tasks.where((t) => t.isActive).toList();
    final notes = state.workspace.notes.where((n) => n.isActive).toList();
    await _commitWorkspace(
      WorkspaceData(
        meta: state.workspace.meta,
        tasks: tasks,
        projects: state.workspace.projects,
        notes: notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'tasks.json',
    );
    showToast(_s.t('已清空回收站', 'Trash emptied'));
  }

  Future<void> addRecentSearch(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final next = <String>[
      clean,
      ...state.uiPrefs.recentSearches.where((e) => e != clean),
    ].take(8).toList();
    await updateUiPrefs((p) => p.copyWith(recentSearches: next));
  }

  Future<void> clearRecentSearches() async {
    await updateUiPrefs((p) => p.copyWith(recentSearches: const <String>[]));
  }

  /// 提醒开关防竞态序号：快速连点开关时仅执行最后一次原生通知重排。
  int _reminderOpSeq = 0;

  /// 切换「本地待办提醒」开关（v1.9.4 / v1.9.5 / v1.11.0 彻底消除卡顿）。
  ///
  /// - 仅落盘 `remindersEnabled` 单键（不再重写全部 13 个偏好项）；
  /// - 延迟 260ms 再调原生通知通道，让开关滑块动画先 60/120fps 播完再执行 `cancelAll`/`zonedSchedule`；
  /// - 配合 `AnchorApp` 将 `toast` 下沉至局部 `Consumer`，弹 Toast 不再重建 `MaterialApp`。
  Future<void> toggleReminders(bool enabled) async {
    final prev = state.uiPrefs;
    final opSeq = ++_reminderOpSeq;
    state = state.copyWith(
      uiPrefs: state.uiPrefs.copyWith(remindersEnabled: enabled),
    );
    unawaited(_prefs.saveRemindersEnabled(enabled));
    showToast(
      enabled
          ? _s.t('已开启提醒', 'Reminders on')
          : _s.t('已关闭本地提醒', 'Local reminders off'),
    );
    unawaited(_applyReminders(enabled, prev.remindersEnabled, opSeq));
  }

  /// 提醒开关的副作用：错开开关动画窗口 → 申请权限（仅开启）→ 重排全部提醒；权限被拒回滚开关并提示。
  Future<void> _applyReminders(
    bool enabled,
    bool prevEnabled,
    int opSeq,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (!ref.mounted || opSeq != _reminderOpSeq) return;

    if (enabled) {
      final granted = await ReminderService.instance.requestPermission();
      if (!ref.mounted || opSeq != _reminderOpSeq) return;
      if (!granted) {
        // 权限被拒：回滚开关，避免显示已开启但实际不会提醒
        state = state.copyWith(
          uiPrefs: state.uiPrefs.copyWith(remindersEnabled: prevEnabled),
        );
        unawaited(_prefs.saveRemindersEnabled(prevEnabled));
        showToast(
          _s.t('未授予通知权限，无法开启本地待办提醒', 'Notification permission denied'),
          isError: true,
        );
        return;
      }
    }
    // 全量重排（cancelAll + 分批让帧 zonedSchedule）在后台跑完即可，不再二次弹 toast 打扰
    await ReminderService.instance.rescheduleAll(
      state.workspace.tasks,
      enabled: enabled,
    );
  }

  // ── Phase 3: Knowledge Doc Management ──────────────────────────────────────

  Future<void> createFolder(String relPath) async {
    final norm = normalizeDocRelPath(relPath);
    if (norm.isEmpty) return;
    // 已存在的同名目录直接提示，避免重复写入占位文件
    if (state.docsTree.any((e) => e.isDir && e.relPath == norm)) {
      showToast(_s.t('目录已存在：$norm', 'Folder already exists: $norm'), isError: true);
      return;
    }

    // 缺逐级补建的目录节点（含父级），仅补齐尚未存在于本地的那些
    final missingDirs = <String>[];
    var cur = norm;
    while (cur.isNotEmpty) {
      if (!state.docsTree.any((e) => e.isDir && e.relPath == cur)) {
        missingDirs.add(cur);
      }
      cur = getParentRelPath(cur);
    }

    // 空目录在 Git 仓库里无法直接创建：必须向远端写入 `.keep` 占位文件，
    // 否则下一次同步用远端树重建目录索引时，该目录会直接消失。
    // v1.9.8：占位内容用换行符，Gitee 拒绝空 content（400 content is empty）。
    final placeholderPaths = buildFolderPlaceholderPaths(missingDirs);
    if (state.syncConfig.isConfigured) {
      try {
        final client = _createClient(state.syncConfig);
        final branch = state.syncConfig.branch.trim().isEmpty
            ? 'main'
            : state.syncConfig.branch.trim();
        for (var i = 0; i < placeholderPaths.length; i++) {
          final repoPath = placeholderPaths[i];
          // 仅最末级（用户新建的那个目录）用新目录名，父级补建沿用各自名称
          final dirName = repoPath.substring('docs/'.length, repoPath.length - '/$kDocDirPlaceholderName'.length);
          await client.putFile(
            repoPath,
            kDocDirPlaceholderContent,
            RemoteWriteOptions(
              branch: branch,
              message: 'sync(anchor-mobile): create dir $dirName',
              sha: null,
            ),
          );
        }
      } catch (err) {
        showToast(
          _s.t(
            '新建目录失败：${err is SyncError ? err.message : err}',
            'Create folder failed: ${err is SyncError ? err.message : err}',
          ),
          isError: true,
        );
        return;
      }
    } else {
      // 未配置同步时不允许建空目录：否则目录只存在于本地，无法出现在远端仓库
      showToast(
        _s.t('请先配置同步后再新建目录', 'Configure sync before creating folders'),
        isError: true,
      );
      return;
    }

    final tree = List<DocEntry>.from(state.docsTree);
    for (final dir in missingDirs) {
      tree.add(DocEntry(relPath: dir, name: getBaseName(dir), isDir: true));
    }
    state = state.copyWith(docsTree: tree);
    await _storage.saveDocsTree(tree);
    showToast(_s.t('已新建目录：$norm', 'Folder created: $norm'));
  }

  Future<void> duplicateDoc(String relPath) async {
    final norm = normalizeDocRelPath(relPath);
    if (!isMarkdownDocPath(norm)) return;
    final doc = await loadDocContent(norm);
    final existing = state.docsTree.map((e) => e.relPath).toSet();
    final copyPath = buildDuplicateDocRelPath(norm, existing);
    await saveDocContent(copyPath, doc?.content ?? '');
    showToast(_s.t('已创建副本：${getBaseName(copyPath)}', 'Duplicated: ${getBaseName(copyPath)}'));
  }

  Future<void> moveDoc(String oldRelPath, String targetDir) async {
    final oldNorm = normalizeDocRelPath(oldRelPath);
    final dirNorm = normalizeDocRelPath(targetDir);
    final newNorm = joinDocRelPath(dirNorm, getBaseName(oldNorm));
    if (oldNorm.isEmpty || newNorm == oldNorm) return;

    if (!isMarkdownDocPath(oldNorm)) {
      showToast(_s.t('当前仅支持移动 Markdown 文档', 'Only Markdown docs can be moved'), isError: true);
      return;
    }

    final doc = await loadDocContent(oldNorm);
    final rewritten = rewriteLinksInsideMovedDoc(
      markdown: doc?.content ?? '',
      oldDocRelPath: oldNorm,
      newDocRelPath: newNorm,
    );
    await saveDocContent(newNorm, rewritten);
    await deleteDoc(oldNorm, silent: true);
    showToast(_s.t('已移动到：$newNorm', 'Moved to: $newNorm'));
  }

  /// Reorders [srcRelPath] before or after [targetRelPath] in `meta.docOrder`,
  /// moving [srcRelPath] into [targetRelPath]'s parent directory first if needed.
  Future<void> reorderDocEntry({
    required String srcRelPath,
    required String targetRelPath,
    required bool placeAfter,
  }) async {
    final srcNorm = normalizeDocRelPath(srcRelPath);
    final tgtNorm = normalizeDocRelPath(targetRelPath);
    if (srcNorm.isEmpty || tgtNorm.isEmpty || srcNorm == tgtNorm) return;

    final srcParent = getParentRelPath(srcNorm);
    final tgtParent = getParentRelPath(tgtNorm);
    final srcName = getBaseName(srcNorm);
    final tgtName = getBaseName(tgtNorm);

    if (srcParent != tgtParent) {
      if (!isMarkdownDocPath(srcNorm)) {
        showToast(_s.t('跨目录拖拽仅支持 Markdown 文档', 'Cross-folder drag supports Markdown docs'), isError: true);
        return;
      }
      await moveDoc(srcNorm, tgtParent);
    }

    // Build current sibling order for tgtParent
    final siblings = state.docsTree
        .where((e) => getParentRelPath(e.relPath) == tgtParent)
        .toList();
    final existingOrder = state.workspace.meta.docOrder?[tgtParent] ?? const <String>[];
    final orderedNames = <String>[
      ...existingOrder.where((name) => siblings.any((s) => s.name == name)),
      ...siblings.map((s) => s.name).where((name) => !existingOrder.contains(name)),
    ];

    orderedNames.remove(srcName);
    final tgtIdx = orderedNames.indexOf(tgtName);
    if (tgtIdx < 0) {
      orderedNames.add(srcName);
    } else {
      orderedNames.insert(placeAfter ? tgtIdx + 1 : tgtIdx, srcName);
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final nextDocOrder = <String, List<String>>{
      ...?state.workspace.meta.docOrder,
      tgtParent: orderedNames,
    };
    final nextMeta = Meta(
      schemaVersion: state.workspace.meta.schemaVersion,
      lastOpenDate: state.workspace.meta.lastOpenDate,
      hasSample: state.workspace.meta.hasSample,
      lastExportAt: state.workspace.meta.lastExportAt,
      docOrder: nextDocOrder,
      docOrderUpdatedAt: now,
    );
    await _commitWorkspace(
      WorkspaceData(
        meta: nextMeta,
        tasks: state.workspace.tasks,
        projects: state.workspace.projects,
        notes: state.workspace.notes,
        stickies: state.workspace.stickies,
      ),
      shard: 'meta.json',
    );
    showToast(_s.t('已更新文档排序', 'Document order updated'));
  }

  Future<void> renameDoc(String oldRelPath, String newName) async {
    final oldNorm = normalizeDocRelPath(oldRelPath);
    final parent = getParentRelPath(oldNorm);
    var cleanName = newName.trim().replaceAll('/', '');
    if (cleanName.isEmpty) return;
    if (isMarkdownDocPath(oldNorm) && !isMarkdownDocPath(cleanName)) {
      cleanName = '$cleanName.md';
    }
    final newNorm = joinDocRelPath(parent, cleanName);
    if (newNorm == oldNorm) return;

    if (!isMarkdownDocPath(oldNorm)) {
      showToast(_s.t('当前仅支持重命名 Markdown 文档', 'Only Markdown docs can be renamed'), isError: true);
      return;
    }
    final doc = await loadDocContent(oldNorm);
    await saveDocContent(newNorm, doc?.content ?? '');
    await deleteDoc(oldNorm, silent: true);
    showToast(_s.t('已重命名为：$cleanName', 'Renamed to: $cleanName'));
  }

  Future<void> deleteDoc(String relPath, {bool silent = false}) async {
    final norm = normalizeDocRelPath(relPath);
    if (norm.isEmpty) return;

    final toRemove = state.docsTree
        .where((e) => e.relPath == norm || e.relPath.startsWith('$norm/'))
        .toList();
    final fileDeletes = toRemove
        .where((e) => !e.isDir)
        .map((e) => 'docs/${e.relPath}')
        .toList();

    final tree = state.docsTree
        .where((e) => e.relPath != norm && !e.relPath.startsWith('$norm/'))
        .toList();
    final pinned = state.pinnedDocs
        .where((p) => p != norm && !p.startsWith('$norm/'))
        .toList();
    final dirtyDocs = state.syncState.dirtyDocs
        .where((d) => d != norm && !d.startsWith('$norm/'))
        .toList();
    final pendingDeletes = <String>{
      ...state.syncState.pendingDeletes,
      ...fileDeletes,
    }.toList();

    final nextSync = SyncState(
      lastSyncAt: state.syncState.lastSyncAt,
      lastSyncedShas: state.syncState.lastSyncedShas,
      docsBaseShas: state.syncState.docsBaseShas,
      assetShas: state.syncState.assetShas,
      docUpdatedAt: state.syncState.docUpdatedAt,
      dirty: true,
      dirtyShards: state.syncState.dirtyShards,
      dirtyDocs: dirtyDocs,
      pendingDeletes: pendingDeletes,
      linkIndex: state.syncState.linkIndex,
      pendingLinkCheck: state.syncState.pendingLinkCheck,
      lastHeadSha: state.syncState.lastHeadSha,
    );

    state = state.copyWith(
      docsTree: tree,
      pinnedDocs: pinned,
      syncState: nextSync,
    );
    await _storage.saveDocsTree(tree);
    await _storage.savePinnedDocs(pinned);
    await _storage.saveSyncState(nextSync);
    if (!silent) {
      showToast(_s.t('已加入远端删除队列', 'Queued for remote deletion'));
    }
    _scheduleAutoPush();
  }

  // ── Phase 3: Backup Export & Import (Strictly Token-Free) ──────────────────

  String exportBackupJson() {
    final payload = <String, dynamic>{
      'exportedAt': DateTime.now().toIso8601String(),
      'app': 'anchor-mobile-flutter',
      'workspace': state.workspace.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<bool> importBackupJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        showToast(_s.t('备份 JSON 格式无效', 'Invalid backup JSON'), isError: true);
        return false;
      }
      final wsRaw = decoded['workspace'] is Map<String, dynamic>
          ? decoded['workspace'] as Map<String, dynamic>
          : decoded;
      final incoming = normalizeWorkspace(WorkspaceData.fromJson(wsRaw));
      final merged = mergeWorkspaces(state.workspace, incoming);
      await _commitWorkspace(merged, shard: 'tasks.json');
      await _commitWorkspace(merged, shard: 'projects.json');
      await _commitWorkspace(merged, shard: 'notes.json');
      showToast(_s.t('已通过 LWW 合并导入备份', 'Backup merged via LWW'));
      return true;
    } catch (_) {
      showToast(_s.t('解析备份 JSON 失败', 'Failed to parse backup JSON'), isError: true);
      return false;
    }
  }
}
