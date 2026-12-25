import 'dart:math';

/// Unified soft-delete tombstone retention (3 days in ms), matching PC & PWA.
const int kTombstoneTtlMs = 3 * 24 * 60 * 60 * 1000;

const List<String> kTaskStatusOrder = <String>['todo', 'doing', 'confirm', 'done'];
const List<String> kProjectColors = <String>[
  'blue',
  'indigo',
  'purple',
  'pink',
  'orange',
  'green',
  'teal',
  'slate',
];

final Random _idRand = Random.secure();

/// Generates a UUIDv4-like identifier compatible with PC/PWA `createId()`.
String createId() {
  final bytes = List<int>.generate(16, (_) => _idRand.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final s = bytes.map(hex).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20, 32)}';
}

abstract class BaseEntity {
  String get id;
  int get createdAt;
  int get updatedAt;
  int? get deletedAt;
  bool? get sample;

  bool get isActive => deletedAt == null;
}

class Attachment {
  const Attachment({
    required this.id,
    required this.kind,
    required this.name,
    this.url,
    this.relPath,
    this.mimeType,
    this.size,
    this.dataUrl,
    required this.createdAt,
  });

  final String id;
  final String kind; // 'link' | 'image' | 'file'
  final String name;
  final String? url;
  final String? relPath;
  final String? mimeType;
  final int? size;
  final String? dataUrl;
  final int createdAt;

  static Attachment? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || name is! String) return null;
    final rawKind = raw['kind'];
    final kind = (rawKind == 'link' || rawKind == 'image' || rawKind == 'file') ? rawKind as String : 'file';
    final rawSize = raw['size'];
    final rawCreated = raw['createdAt'];
    return Attachment(
      id: id,
      kind: kind,
      name: name.trim().isEmpty ? 'Untitled' : name.trim(),
      url: raw['url'] is String ? raw['url'] as String : null,
      relPath: raw['relPath'] is String ? raw['relPath'] as String : null,
      mimeType: raw['mimeType'] is String ? raw['mimeType'] as String : null,
      size: rawSize is num && rawSize.isFinite ? rawSize.toInt() : null,
      dataUrl: raw['dataUrl'] is String ? raw['dataUrl'] as String : null,
      createdAt: rawCreated is num && rawCreated.isFinite ? rawCreated.toInt() : DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'kind': kind,
      'name': name,
    };
    if (url != null) map['url'] = url;
    if (relPath != null) map['relPath'] = relPath;
    if (mimeType != null) map['mimeType'] = mimeType;
    if (size != null) map['size'] = size;
    if (dataUrl != null) map['dataUrl'] = dataUrl;
    map['createdAt'] = createdAt;
    return map;
  }
}

class Meta {
  const Meta({
    this.schemaVersion = 1,
    required this.lastOpenDate,
    this.hasSample = false,
    this.lastExportAt,
    this.docOrder,
    this.docOrderUpdatedAt,
  });

  final int schemaVersion;
  final String lastOpenDate;
  final bool hasSample;
  final int? lastExportAt;
  final Map<String, List<String>>? docOrder;
  final int? docOrderUpdatedAt;

  factory Meta.fromJson(Map<String, dynamic> json, {String fallbackDate = '1970-01-01'}) {
    Map<String, List<String>>? docOrder;
    final rawOrder = json['docOrder'];
    if (rawOrder is Map) {
      final parsed = <String, List<String>>{};
      for (final entry in rawOrder.entries) {
        if (entry.value is List) {
          final seen = <String>{};
          final clean = <String>[];
          for (final item in entry.value as List) {
            if (item is String && item.trim().isNotEmpty && seen.add(item)) {
              clean.add(item);
            }
          }
          if (clean.isNotEmpty) parsed[entry.key.toString()] = clean;
        }
      }
      if (parsed.isNotEmpty) docOrder = parsed;
    }
    final rawExport = json['lastExportAt'];
    final rawOrderTs = json['docOrderUpdatedAt'];
    return Meta(
      schemaVersion: 1,
      lastOpenDate: json['lastOpenDate'] is String && (json['lastOpenDate'] as String).isNotEmpty
          ? json['lastOpenDate'] as String
          : fallbackDate,
      hasSample: json['hasSample'] == true,
      lastExportAt: rawExport is num && rawExport.isFinite && rawExport.toInt() > 0 ? rawExport.toInt() : null,
      docOrder: docOrder,
      docOrderUpdatedAt: rawOrderTs is num && rawOrderTs.isFinite ? rawOrderTs.toInt() : null,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'lastOpenDate': lastOpenDate,
      'hasSample': hasSample,
      'lastExportAt': lastExportAt,
    };
    if (docOrder != null && docOrder!.isNotEmpty) {
      map['docOrder'] = docOrder;
    }
    if (docOrderUpdatedAt != null && docOrderUpdatedAt! > 0) {
      map['docOrderUpdatedAt'] = docOrderUpdatedAt;
    }
    return map;
  }
}

class Task extends BaseEntity {
  Task({
    required this.id,
    required this.title,
    this.note = '',
    this.prio = 2,
    this.status = 'todo',
    this.due = '',
    this.startDate,
    this.startTime,
    this.endTime,
    this.order,
    this.done = false,
    this.doneAt,
    this.projectId = '',
    this.rolls = 0,
    this.carriedDate,
    this.attachments = const <Attachment>[],
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.sample,
  });

  @override
  final String id;
  final String title;
  final String note;
  final int prio;
  final String status;
  final String due;
  final String? startDate;
  final String? startTime;
  final String? endTime;
  final int? order;
  final bool done;
  final int? doneAt;
  final String projectId;
  final int rolls;
  final String? carriedDate;
  final List<Attachment> attachments;
  @override
  final int createdAt;
  @override
  final int updatedAt;
  @override
  final int? deletedAt;
  @override
  final bool? sample;

  static int? _optInt(dynamic v) => v is num && v.isFinite ? v.toInt() : null;

  factory Task.fromJson(Map<String, dynamic> json) {
    final rawAtt = json['attachments'];
    final attachments = <Attachment>[];
    if (rawAtt is List) {
      for (final a in rawAtt) {
        final parsed = Attachment.fromJson(a);
        if (parsed != null) attachments.add(parsed);
      }
    }
    return Task(
      id: json['id']?.toString() ?? '',
      title: json['title'] is String ? json['title'] as String : '',
      note: json['note'] is String ? json['note'] as String : '',
      prio: _optInt(json['prio']) ?? 2,
      status: json['status'] is String ? json['status'] as String : '',
      due: json['due'] is String ? json['due'] as String : '',
      startDate: json['startDate'] is String ? json['startDate'] as String : null,
      startTime: json['startTime'] is String ? json['startTime'] as String : null,
      endTime: json['endTime'] is String ? json['endTime'] as String : null,
      order: _optInt(json['order']),
      done: json['done'] == true,
      doneAt: _optInt(json['doneAt']),
      projectId: json['projectId'] is String ? json['projectId'] as String : '',
      rolls: _optInt(json['rolls']) ?? 0,
      carriedDate: json['carriedDate'] is String ? json['carriedDate'] as String : null,
      attachments: attachments,
      createdAt: _optInt(json['createdAt']) ?? 0,
      updatedAt: _optInt(json['updatedAt']) ?? 0,
      deletedAt: _optInt(json['deletedAt']),
      sample: json['_sample'] is bool ? json['_sample'] as bool : null,
    );
  }

  /// Strict PC-compatible JSON serialization:
  /// Only `doneAt` and `carriedDate` emit explicit `null`; all other optional null keys are omitted.
  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'title': title,
      'note': note,
      'prio': prio,
      'status': status,
      'due': due,
    };
    if (startDate != null && startDate!.isNotEmpty) map['startDate'] = startDate;
    if (startTime != null && startTime!.isNotEmpty) map['startTime'] = startTime;
    if (endTime != null && endTime!.isNotEmpty) map['endTime'] = endTime;
    if (order != null) map['order'] = order;
    map['done'] = done;
    map['doneAt'] = doneAt;
    map['projectId'] = projectId;
    map['rolls'] = rolls;
    map['carriedDate'] = carriedDate;
    map['attachments'] = attachments.map((a) => a.toJson()).toList();
    map['createdAt'] = createdAt;
    map['updatedAt'] = updatedAt;
    if (deletedAt != null) map['deletedAt'] = deletedAt;
    if (sample != null) map['_sample'] = sample;
    return map;
  }
}

class Project extends BaseEntity {
  Project({
    required this.id,
    required this.name,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.sample,
  });

  @override
  final String id;
  final String name;
  final String color;
  @override
  final int createdAt;
  @override
  final int updatedAt;
  @override
  final int? deletedAt;
  @override
  final bool? sample;

  factory Project.fromJson(Map<String, dynamic> json) {
    return Project(
      id: json['id']?.toString() ?? '',
      name: json['name'] is String ? json['name'] as String : '',
      color: json['color'] is String ? json['color'] as String : '',
      createdAt: json['createdAt'] is num ? (json['createdAt'] as num).toInt() : 0,
      updatedAt: json['updatedAt'] is num ? (json['updatedAt'] as num).toInt() : 0,
      deletedAt: json['deletedAt'] is num ? (json['deletedAt'] as num).toInt() : null,
      sample: json['_sample'] is bool ? json['_sample'] as bool : null,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'color': color,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
    if (deletedAt != null) map['deletedAt'] = deletedAt;
    if (sample != null) map['_sample'] = sample;
    return map;
  }
}

class Note extends BaseEntity {
  Note({
    required this.id,
    required this.text,
    this.tags = const <String>[],
    this.attachments = const <Attachment>[],
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.sample,
  });

  @override
  final String id;
  final String text;
  final List<String> tags;
  final List<Attachment> attachments;
  @override
  final int createdAt;
  @override
  final int updatedAt;
  @override
  final int? deletedAt;
  @override
  final bool? sample;

  factory Note.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.whereType<String>().where((t) => t.isNotEmpty).toList()
        : <String>[];
    final rawAtt = json['attachments'];
    final attachments = <Attachment>[];
    if (rawAtt is List) {
      for (final a in rawAtt) {
        final parsed = Attachment.fromJson(a);
        if (parsed != null) attachments.add(parsed);
      }
    }
    return Note(
      id: json['id']?.toString() ?? '',
      text: json['text'] is String ? json['text'] as String : '',
      tags: tags,
      attachments: attachments,
      createdAt: json['createdAt'] is num ? (json['createdAt'] as num).toInt() : 0,
      updatedAt: json['updatedAt'] is num ? (json['updatedAt'] as num).toInt() : 0,
      deletedAt: json['deletedAt'] is num ? (json['deletedAt'] as num).toInt() : null,
      sample: json['_sample'] is bool ? json['_sample'] as bool : null,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'text': text,
      'tags': tags,
      'attachments': attachments.map((a) => a.toJson()).toList(),
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
    if (deletedAt != null) map['deletedAt'] = deletedAt;
    if (sample != null) map['_sample'] = sample;
    return map;
  }
}

class StickyNote extends BaseEntity {
  StickyNote({
    required this.id,
    this.title = '',
    this.content = '',
    this.color = 'yellow',
    this.pinned = false,
    this.autoOpen = false,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.sample,
  });

  @override
  final String id;
  final String title;
  final String content;
  final String color;
  final bool pinned;
  final bool autoOpen;
  @override
  final int createdAt;
  @override
  final int updatedAt;
  @override
  final int? deletedAt;
  @override
  final bool? sample;

  factory StickyNote.fromJson(Map<String, dynamic> json) {
    return StickyNote(
      id: json['id']?.toString() ?? '',
      title: json['title'] is String ? json['title'] as String : '',
      content: json['content'] is String ? json['content'] as String : '',
      color: json['color'] is String ? json['color'] as String : 'yellow',
      pinned: json['pinned'] == true,
      autoOpen: json['autoOpen'] == true,
      createdAt: json['createdAt'] is num ? (json['createdAt'] as num).toInt() : 0,
      updatedAt: json['updatedAt'] is num ? (json['updatedAt'] as num).toInt() : 0,
      deletedAt: json['deletedAt'] is num ? (json['deletedAt'] as num).toInt() : null,
      sample: json['_sample'] is bool ? json['_sample'] as bool : null,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'title': title,
      'content': content,
      'color': color,
      'pinned': pinned,
      'autoOpen': autoOpen,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
    if (deletedAt != null) map['deletedAt'] = deletedAt;
    if (sample != null) map['_sample'] = sample;
    return map;
  }
}

class WorkspaceData {
  const WorkspaceData({
    required this.meta,
    required this.tasks,
    required this.projects,
    required this.notes,
    this.stickies = const <StickyNote>[],
  });

  final Meta meta;
  final List<Task> tasks;
  final List<Project> projects;
  final List<Note> notes;
  final List<StickyNote> stickies;

  factory WorkspaceData.fromJson(Map<String, dynamic> json) {
    return WorkspaceData(
      meta: json['meta'] is Map<String, dynamic>
          ? Meta.fromJson(json['meta'] as Map<String, dynamic>)
          : const Meta(lastOpenDate: '1970-01-01'),
      tasks: (json['tasks'] is List)
          ? (json['tasks'] as List).whereType<Map<String, dynamic>>().map(Task.fromJson).toList()
          : <Task>[],
      projects: (json['projects'] is List)
          ? (json['projects'] as List).whereType<Map<String, dynamic>>().map(Project.fromJson).toList()
          : <Project>[],
      notes: (json['notes'] is List)
          ? (json['notes'] as List).whereType<Map<String, dynamic>>().map(Note.fromJson).toList()
          : <Note>[],
      stickies: (json['stickies'] is List)
          ? (json['stickies'] as List).whereType<Map<String, dynamic>>().map(StickyNote.fromJson).toList()
          : <StickyNote>[],
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'meta': meta.toJson(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'projects': projects.map((p) => p.toJson()).toList(),
        'notes': notes.map((n) => n.toJson()).toList(),
        'stickies': stickies.map((s) => s.toJson()).toList(),
      };
}

class DocEntry {
  const DocEntry({
    required this.relPath,
    required this.name,
    required this.isDir,
    this.updatedAt = 0,
    this.size = 0,
  });

  final String relPath;
  final String name;
  final bool isDir;
  final int updatedAt;
  final int size;

  factory DocEntry.fromJson(Map<String, dynamic> json) => DocEntry(
        relPath: json['relPath']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        isDir: json['isDir'] == true,
        updatedAt: json['updatedAt'] is num ? (json['updatedAt'] as num).toInt() : 0,
        size: json['size'] is num ? (json['size'] as num).toInt() : 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'relPath': relPath,
        'name': name,
        'isDir': isDir,
        'updatedAt': updatedAt,
        'size': size,
      };
}
