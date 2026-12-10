// Port of todo-core's projectTree.ts (Atlas Todo, AGPL-3.0-only): the project forest. A folder is a
// project with kind 'folder' that holds no tasks and groups others through `parent_id`. Orphans are
// roots; cycles (possible in synced data) are guarded on every walk.

import '../data/models.dart';
import 'collate.dart';
import 'strings.dart';

class ProjectTreeNode {
  ProjectTreeNode(this.project, this.depth);
  final Project project;
  final int depth;
  List<ProjectTreeNode> children = const [];
}

class FlatProjectRow {
  const FlatProjectRow(this.project, this.depth, this.childCount);
  final Project project;
  final int depth;
  final int childCount;
  bool get hasChildren => childCount > 0;
}

int _bySortOrder(Project a, Project b) => a.sortOrder != b.sortOrder
    ? a.sortOrder.compareTo(b.sortOrder)
    : compareText(a.name, b.name, Strings.language); // L10N-4

List<ProjectTreeNode> buildProjectTree(List<Project> projects) {
  final present = {for (final p in projects) p.id};
  final childrenOf = <String, List<Project>>{};
  final roots = <Project>[];
  for (final p in projects) {
    final parent = p.parentId != null && present.contains(p.parentId)
        ? p.parentId
        : null;
    if (parent == null) {
      roots.add(p);
    } else {
      (childrenOf[parent] ??= []).add(p);
    }
  }
  final out = [
    for (final p in roots..sort(_bySortOrder)) ProjectTreeNode(p, 0),
  ];
  // Each id is consumed once; a cycle has no root and is never visited.
  final stack = [...out];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    final kids = childrenOf[node.project.id];
    if (kids == null) continue;
    node.children = [
      for (final k in kids..sort(_bySortOrder))
        ProjectTreeNode(k, node.depth + 1),
    ];
    stack.addAll(node.children);
  }
  return out;
}

/// Pre-order; a [collapsed] folder emits its own row but none of its descendants.
List<FlatProjectRow> flattenProjectTree(
  List<Project> projects, [
  Set<String> collapsed = const {},
]) {
  final rows = <FlatProjectRow>[];
  final stack = buildProjectTree(projects).reversed.toList();
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    rows.add(FlatProjectRow(node.project, node.depth, node.children.length));
    if (node.children.isNotEmpty && !collapsed.contains(node.project.id)) {
      stack.addAll(node.children.reversed);
    }
  }
  return rows;
}

/// Nearest first.
List<Project> projectAncestors(List<Project> projects, String id) {
  final byId = {for (final p in projects) p.id: p};
  final out = <Project>[];
  final seen = {id};
  var cursor = byId[id]?.parentId;
  while (cursor != null && seen.add(cursor)) {
    final parent = byId[cursor];
    if (parent == null) break;
    out.add(parent);
    cursor = parent.parentId;
  }
  return out;
}

Set<String> projectDescendantIds(List<Project> projects, String id) {
  final childrenOf = <String, List<String>>{};
  for (final p in projects) {
    if (p.parentId != null) (childrenOf[p.parentId!] ??= []).add(p.id);
  }
  final out = <String>{};
  final queue = [...?childrenOf[id]];
  while (queue.isNotEmpty) {
    final next = queue.removeLast();
    if (next == id || !out.add(next)) continue;
    queue.addAll(childrenOf[next] ?? const []);
  }
  return out;
}

bool wouldCycleProject(
  List<Project> projects,
  String movingId,
  String? candidateParentId,
) {
  if (candidateParentId == null) return false;
  if (candidateParentId == movingId) return true;
  final byId = {for (final p in projects) p.id: p};
  String? cursor = candidateParentId;
  final seen = <String>{};
  while (cursor != null) {
    if (cursor == movingId) return true;
    if (!seen.add(cursor)) break;
    cursor = byId[cursor]?.parentId;
  }
  return false;
}

/// Projects hidden by being archived or under an archived folder, resolved at read time so
/// unarchiving a folder brings its subtree back.
Set<String> hiddenProjectIds(List<Project> projects) {
  final byId = {for (final p in projects) p.id: p};
  final verdict = <String, bool>{};
  bool resolve(String id) {
    final known = verdict[id];
    if (known != null) return known;
    final path = <String>[];
    final onPath = <String>{};
    String? cursor = id;
    var hidden = false;
    while (cursor != null) {
      final cached = verdict[cursor];
      if (cached != null) {
        hidden = cached;
        break;
      }
      if (!onPath.add(cursor)) break;
      final node = byId[cursor];
      if (node == null) break;
      path.add(cursor);
      if (node.archivedAt != null) {
        hidden = true;
        break;
      }
      cursor = node.parentId;
    }
    for (final step in path) {
      verdict[step] = hidden;
    }
    return hidden;
  }

  return {
    for (final p in projects)
      if (resolve(p.id)) p.id,
  };
}
