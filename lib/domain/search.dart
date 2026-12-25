import 'package:anchor_mobile/domain/types.dart';

class SearchResults {
  const SearchResults({
    this.tasks = const <Task>[],
    this.projects = const <Project>[],
    this.notes = const <Note>[],
    this.docs = const <DocEntry>[],
  });

  final List<Task> tasks;
  final List<Project> projects;
  final List<Note> notes;
  final List<DocEntry> docs;

  bool get isEmpty =>
      tasks.isEmpty && projects.isEmpty && notes.isEmpty && docs.isEmpty;

  int get totalCount =>
      tasks.length + projects.length + notes.length + docs.length;
}

/// Searches active tasks, projects, notes, and docs by case-insensitive tokens.
SearchResults searchAll({
  required String query,
  required WorkspaceData workspace,
  required List<DocEntry> docsTree,
}) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return const SearchResults();

  bool matchesAll(String haystack) {
    final lower = haystack.toLowerCase();
    for (final tok in tokens) {
      if (!lower.contains(tok)) return false;
    }
    return true;
  }

  final tasks = workspace.tasks
      .where((t) => t.isActive && matchesAll('${t.title}\n${t.note}'))
      .toList()
    ..sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      return b.updatedAt.compareTo(a.updatedAt);
    });

  final projects = workspace.projects
      .where((p) => p.isActive && matchesAll(p.name))
      .toList();

  final notes = workspace.notes
      .where((n) => n.isActive && matchesAll('${n.text}\n${n.tags.join(' ')}'))
      .toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  final docs = docsTree
      .where((d) => !d.isDir && matchesAll(d.relPath))
      .toList()
    ..sort((a, b) => a.relPath.compareTo(b.relPath));

  return SearchResults(
    tasks: tasks,
    projects: projects,
    notes: notes,
    docs: docs,
  );
}
