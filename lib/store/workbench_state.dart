import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';

enum SyncIndicatorKind {
  syncing,
  unconfigured,
  error,
  pending,
  unsynced,
  stale,
  synced,
}

class SyncIndicator {
  const SyncIndicator({
    required this.kind,
    this.pendingCount = 0,
    this.errorMessage,
  });

  final SyncIndicatorKind kind;
  final int pendingCount;
  final String? errorMessage;
}

class ToastMessage {
  const ToastMessage({
    required this.id,
    required this.text,
    this.isError = false,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String text;
  final bool isError;
  final String? actionLabel;
  final void Function()? onAction;
}

class WorkbenchState {
  const WorkbenchState({
    required this.initialized,
    required this.today,
    required this.uiPrefs,
    required this.syncConfig,
    required this.workspace,
    required this.syncState,
    required this.docsTree,
    required this.pinnedDocs,
    this.syncing = false,
    this.lastSyncError,
    this.toast,
  });

  factory WorkbenchState.initial() => WorkbenchState(
        initialized: false,
        today: todayStr(),
        uiPrefs: const UiPrefs(),
        syncConfig: const SyncConfig(),
        workspace: createEmptyWorkspace(),
        syncState: const SyncState(),
        docsTree: const <DocEntry>[],
        pinnedDocs: const <String>[],
      );

  final bool initialized;
  final String today;
  final UiPrefs uiPrefs;
  final SyncConfig syncConfig;
  final WorkspaceData workspace;
  final SyncState syncState;
  final List<DocEntry> docsTree;
  final List<String> pinnedDocs;
  final bool syncing;
  final String? lastSyncError;
  final ToastMessage? toast;

  SyncIndicator get syncIndicator {
    if (syncing) {
      return const SyncIndicator(kind: SyncIndicatorKind.syncing);
    }
    if (!syncConfig.isConfigured) {
      return const SyncIndicator(kind: SyncIndicatorKind.unconfigured);
    }
    if (lastSyncError != null && lastSyncError!.isNotEmpty) {
      return SyncIndicator(
        kind: SyncIndicatorKind.error,
        errorMessage: lastSyncError,
      );
    }
    final pendingCount = syncState.dirtyShards.length +
        syncState.dirtyDocs.length +
        syncState.pendingDeletes.length;
    if (pendingCount > 0 || syncState.dirty) {
      return SyncIndicator(
        kind: SyncIndicatorKind.pending,
        pendingCount: pendingCount > 0 ? pendingCount : 1,
      );
    }
    final last = syncState.lastSyncAt;
    if (last == null || last <= 0) {
      return const SyncIndicator(kind: SyncIndicatorKind.unsynced);
    }
    final elapsedMs = DateTime.now().millisecondsSinceEpoch - last;
    if (elapsedMs > 48 * 60 * 60 * 1000) {
      return const SyncIndicator(kind: SyncIndicatorKind.stale);
    }
    return const SyncIndicator(kind: SyncIndicatorKind.synced);
  }

  WorkbenchState copyWith({
    bool? initialized,
    String? today,
    UiPrefs? uiPrefs,
    SyncConfig? syncConfig,
    WorkspaceData? workspace,
    SyncState? syncState,
    List<DocEntry>? docsTree,
    List<String>? pinnedDocs,
    bool? syncing,
    Object? lastSyncError = _sentinel,
    Object? toast = _sentinel,
  }) {
    return WorkbenchState(
      initialized: initialized ?? this.initialized,
      today: today ?? this.today,
      uiPrefs: uiPrefs ?? this.uiPrefs,
      syncConfig: syncConfig ?? this.syncConfig,
      workspace: workspace ?? this.workspace,
      syncState: syncState ?? this.syncState,
      docsTree: docsTree ?? this.docsTree,
      pinnedDocs: pinnedDocs ?? this.pinnedDocs,
      syncing: syncing ?? this.syncing,
      lastSyncError: lastSyncError == _sentinel
          ? this.lastSyncError
          : lastSyncError as String?,
      toast: toast == _sentinel ? this.toast : toast as ToastMessage?,
    );
  }
}

const Object _sentinel = Object();
