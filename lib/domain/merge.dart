import 'dart:convert';

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/project_color.dart';
import 'package:anchor_mobile/domain/types.dart';

final RegExp _timeRe = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

WorkspaceData createEmptyWorkspace([String? today]) {
  return WorkspaceData(
    meta: Meta(
      schemaVersion: 1,
      lastOpenDate: today ?? todayStr(),
      hasSample: false,
      lastExportAt: null,
    ),
    tasks: const <Task>[],
    projects: const <Project>[],
    notes: const <Note>[],
    stickies: const <StickyNote>[],
  );
}

List<T> pruneExpiredTombstones<T extends BaseEntity>(List<T> items, {int? nowTs}) {
  final now = nowTs ?? DateTime.now().millisecondsSinceEpoch;
  return items.where((item) {
    final del = item.deletedAt;
    if (del == null) return true;
    return (now - del) < kTombstoneTtlMs;
  }).toList();
}

/// Record-level Last-Write-Wins merge by `id` + `updatedAt`.
/// Ties (`local.updatedAt == remote.updatedAt`) prefer local, matching TS `mergeEntityArrays`.
List<T> mergeEntityArrays<T extends BaseEntity>(
  List<T> localItems,
  List<T> remoteItems, {
  int? nowTs,
}) {
  final byId = <String, T>{};
  for (final item in remoteItems) {
    if (item.id.isNotEmpty) {
      byId[item.id] = item;
    }
  }
  for (final item in localItems) {
    if (item.id.isEmpty) continue;
    final existing = byId[item.id];
    if (existing == null || item.updatedAt >= existing.updatedAt) {
      byId[item.id] = item;
    }
  }
  return pruneExpiredTombstones(byId.values.toList(), nowTs: nowTs);
}

Map<String, List<String>>? _normalizeDocOrder(Map<String, List<String>>? raw) {
  if (raw == null || raw.isEmpty) return null;
  final out = <String, List<String>>{};
  for (final entry in raw.entries) {
    final seen = <String>{};
    final clean = <String>[];
    for (final item in entry.value) {
      if (item.trim().isNotEmpty && seen.add(item)) {
        clean.add(item);
      }
    }
    if (clean.isNotEmpty) {
      out[entry.key] = clean;
    }
  }
  return out.isEmpty ? null : out;
}

Meta mergeMeta(Meta local, Meta remote) {
  final lastOpenDate =
      local.lastOpenDate.compareTo(remote.lastOpenDate) >= 0 ? local.lastOpenDate : remote.lastOpenDate;
  final aExp = local.lastExportAt ?? 0;
  final bExp = remote.lastExportAt ?? 0;
  final maxExp = aExp >= bExp ? aExp : bExp;
  final lastExportAt = maxExp > 0 ? maxExp : null;

  final localOrder = _normalizeDocOrder(local.docOrder);
  final remoteOrder = _normalizeDocOrder(remote.docOrder);
  final localTs = local.docOrderUpdatedAt ?? 0;
  final remoteTs = remote.docOrderUpdatedAt ?? 0;
  final mergedTs = localTs >= remoteTs ? localTs : remoteTs;

  Map<String, List<String>>? docOrder;
  if (localOrder != null || remoteOrder != null) {
    final primary = localTs >= remoteTs ? localOrder : remoteOrder;
    final secondary = localTs >= remoteTs ? remoteOrder : localOrder;
    docOrder = <String, List<String>>{
      ...?secondary,
      ...?primary,
    };
  }

  return Meta(
    schemaVersion: 1,
    lastOpenDate: lastOpenDate,
    hasSample: local.hasSample && remote.hasSample,
    lastExportAt: lastExportAt,
    docOrder: docOrder,
    docOrderUpdatedAt: mergedTs > 0 ? mergedTs : null,
  );
}

Task normalizeTask(Task t, {Set<String>? activeProjIds}) {
  final status = kTaskStatusOrder.contains(t.status) ? t.status : (t.done ? 'done' : 'todo');
  final done = status == 'done';

  var startDate = (t.startDate ?? '').trim();
  var due = t.due.trim();
  if (startDate.isNotEmpty && due.isNotEmpty && startDate.compareTo(due) > 0) {
    final tmp = startDate;
    startDate = due;
    due = tmp;
  } else if (startDate.isNotEmpty && due.isEmpty) {
    due = startDate;
    startDate = '';
  } else if (startDate.isNotEmpty && due.isNotEmpty && startDate == due) {
    startDate = '';
  }

  final rawStartTime = (t.startTime ?? '').trim();
  final startTime = _timeRe.hasMatch(rawStartTime) ? rawStartTime : null;
  final rawEndTime = (t.endTime ?? '').trim();
  final endTime = (startTime != null && _timeRe.hasMatch(rawEndTime) && rawEndTime.compareTo(startTime) > 0)
      ? rawEndTime
      : null;

  final projectId =
      (t.projectId.isNotEmpty && (activeProjIds == null || activeProjIds.contains(t.projectId)))
          ? t.projectId
          : '';

  final prio = (t.prio >= 1 && t.prio <= 4) ? t.prio : 2;
  final doneAt = done ? (t.doneAt ?? (t.updatedAt > 0 ? t.updatedAt : t.createdAt)) : null;

  return Task(
    id: t.id,
    title: t.title,
    note: t.note,
    prio: prio,
    status: status,
    due: due,
    startDate: startDate.isEmpty ? null : startDate,
    startTime: startTime,
    endTime: endTime,
    order: t.order,
    done: done,
    doneAt: doneAt,
    projectId: projectId,
    rolls: t.rolls,
    carriedDate: t.carriedDate,
    attachments: t.attachments,
    createdAt: t.createdAt,
    updatedAt: t.updatedAt,
    deletedAt: t.deletedAt,
    sample: t.sample,
  );
}

WorkspaceData normalizeWorkspace(WorkspaceData data) {
  final rawProjects = data.projects.where((p) => p.id.isNotEmpty).toList();
  final rawTasks = data.tasks.where((t) => t.id.isNotEmpty).toList();
  final rawNotes = data.notes.where((n) => n.id.isNotEmpty).toList();

  final activeProjIds = rawProjects.where((p) => p.isActive).map((p) => p.id).toSet();

  final tasks = rawTasks.map((t) => normalizeTask(t, activeProjIds: activeProjIds)).toList();
  final projects = rawProjects
      .map(
        (p) => Project(
          id: p.id,
          name: p.name,
          color: resolveProjectColor(p.color, p.id),
          createdAt: p.createdAt,
          updatedAt: p.updatedAt,
          deletedAt: p.deletedAt,
          sample: p.sample,
        ),
      )
      .toList();

  final notes = rawNotes
      .map(
        (n) => Note(
          id: n.id,
          text: n.text,
          tags: n.tags.where((tag) => tag.isNotEmpty).take(6).toList(),
          attachments: n.attachments,
          createdAt: n.createdAt,
          updatedAt: n.updatedAt,
          deletedAt: n.deletedAt,
          sample: n.sample,
        ),
      )
      .toList();

  final hasSample = tasks.any((x) => x.isActive && x.sample == true) ||
      projects.any((x) => x.isActive && x.sample == true) ||
      notes.any((x) => x.isActive && x.sample == true);

  final normalizedDocOrder = _normalizeDocOrder(data.meta.docOrder);

  return WorkspaceData(
    meta: Meta(
      schemaVersion: 1,
      lastOpenDate: data.meta.lastOpenDate,
      hasSample: hasSample,
      lastExportAt: data.meta.lastExportAt,
      docOrder: normalizedDocOrder,
      docOrderUpdatedAt: data.meta.docOrderUpdatedAt,
    ),
    tasks: tasks,
    projects: projects,
    notes: notes,
    stickies: data.stickies,
  );
}

WorkspaceData mergeWorkspaces(WorkspaceData local, WorkspaceData remote, {int? nowTs}) {
  final merged = WorkspaceData(
    meta: mergeMeta(local.meta, remote.meta),
    tasks: mergeEntityArrays(local.tasks, remote.tasks, nowTs: nowTs),
    projects: mergeEntityArrays(local.projects, remote.projects, nowTs: nowTs),
    notes: mergeEntityArrays(local.notes, remote.notes, nowTs: nowTs),
    stickies: mergeEntityArrays(local.stickies, remote.stickies, nowTs: nowTs),
  );
  return normalizeWorkspace(merged);
}

/// Deterministic JSON serialization with sorted map keys for semantic shard comparison.
String stableStringify(dynamic value) {
  dynamic sortNode(dynamic v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return <String, dynamic>{for (final k in keys) k: sortNode(v[k])};
    }
    if (v is List) {
      return v.map(sortNode).toList();
    }
    return v;
  }

  return jsonEncode(sortNode(value));
}

/// Pretty-prints a shard to UTF-8 LF JSON matching PC `atomic_write_text` (`2-space + trailing \n`).
String serializeShard(dynamic value) {
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert(value)}\n';
}
