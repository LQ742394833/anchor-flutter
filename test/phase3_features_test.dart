import 'package:anchor_mobile/domain/doc_move.dart';
import 'package:anchor_mobile/domain/search.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/services/reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('searchAll', () {
    test('matches tasks, projects, notes, and docs while skipping soft-deleted items', () {
      final ws = WorkspaceData(
        meta: const Meta(lastOpenDate: '2026-12-25'),
        tasks: [
          Task(id: 't1', title: 'Anchor Flutter Release', createdAt: 1, updatedAt: 2),
          Task(id: 't2', title: 'Anchor Deleted', createdAt: 1, updatedAt: 2, deletedAt: 3),
        ],
        projects: [
          Project(id: 'p1', name: 'Anchor Mobile', color: 'green', createdAt: 1, updatedAt: 1),
        ],
        notes: [
          Note(id: 'n1', text: 'Flutter sync test', tags: ['anchor'], createdAt: 1, updatedAt: 1),
        ],
      );
      final docs = const [
        DocEntry(relPath: 'work/anchor-spec.md', name: 'anchor-spec.md', isDir: false),
        DocEntry(relPath: 'work', name: 'work', isDir: true),
      ];

      final res = searchAll(query: 'anchor', workspace: ws, docsTree: docs);
      expect(res.tasks.map((t) => t.id), ['t1']);
      expect(res.projects.map((p) => p.id), ['p1']);
      expect(res.notes.map((n) => n.id), ['n1']);
      expect(res.docs.map((d) => d.relPath), ['work/anchor-spec.md']);
    });
  });

  group('doc_move', () {
    test('rewrites relative attachment and doc links across directory depths', () {
      const md = '''
![img](../attachments/pic.png)
[ref](other.md#sec1)
[ext](https://example.com)
''';
      final rewritten = rewriteLinksInsideMovedDoc(
        markdown: md,
        oldDocRelPath: 'note.md',
        newDocRelPath: 'work/2026/note.md',
      );
      expect(rewritten, contains('![img](../../../attachments/pic.png)'));
      expect(rewritten, contains('[ref](../../other.md#sec1)'));
      expect(rewritten, contains('[ext](https://example.com)'));
    });

    test('buildDuplicateDocRelPath avoids collisions', () {
      final existing = {'work/a.md', 'work/a-copy.md', 'work/a-copy-2.md'};
      expect(buildDuplicateDocRelPath('work/a.md', existing), 'work/a-copy-3.md');
    });
  });

  group('planTaskReminders', () {
    test('schedules upcoming tasks within 30d window with default 09:00 or explicit startTime', () {
      final now = DateTime(2026, 12, 25, 8, 0);
      final tasks = [
        Task(id: 't1', title: 'Default 9am', due: '2026-12-25', createdAt: 1, updatedAt: 1),
        Task(id: 't2', title: 'Explicit time', due: '2026-12-26', startTime: '14:30', createdAt: 1, updatedAt: 1),
        Task(id: 't3', title: 'Done task', due: '2026-12-26', done: true, createdAt: 1, updatedAt: 1),
        Task(id: 't4', title: 'Far future', due: '2027-06-01', createdAt: 1, updatedAt: 1),
      ];
      final plans = planTaskReminders(tasks, now: now);
      expect(plans.length, 2);
      expect(plans[0].taskId, 't1');
      expect(plans[0].fireAt, DateTime(2026, 12, 25, 9, 0));
      expect(plans[1].taskId, 't2');
      expect(plans[1].fireAt, DateTime(2026, 12, 26, 14, 30));
    });
  });
}
