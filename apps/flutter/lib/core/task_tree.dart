// The subtask tree and indent/outdent, ported from packages/todo-core/src/taskTree.ts.
// Spec: spec/tasks.md, "Subtasks". Tests: test/task_tree_test.dart.
//
// Orphans (parent missing from the set) render at depth 0 instead of vanishing.

import '../data/models.dart';
import 'rank.dart';

int bySortOrder(Task a, Task b) {
  final c = a.sortOrder.compareTo(b.sortOrder);
  return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
}

({String id, double sortOrder}) _r(Task t) =>
    (id: t.id, sortOrder: t.sortOrder);

class TaskTreeNode {
  TaskTreeNode(this.task, this.depth);
  final Task task;
  final int depth;
  List<TaskTreeNode> children = [];
}

List<TaskTreeNode> buildTaskTree(
  List<Task> tasks, {
  int Function(Task, Task)? compareSiblings,
  int Function(Task, Task)? compareRoots,
}) {
  final sib = compareSiblings ?? bySortOrder;
  final root = compareRoots ?? sib;
  final present = {for (final t in tasks) t.id};
  final childrenOf = <String, List<Task>>{};
  final roots = <Task>[];
  for (final t in tasks) {
    if (t.parentId != null && present.contains(t.parentId)) {
      childrenOf.putIfAbsent(t.parentId!, () => []).add(t);
    } else {
      roots.add(t);
    }
  }
  final out = [for (final t in roots..sort(root)) TaskTreeNode(t, 0)];
  final visited = <String>{for (final n in out) n.task.id};
  void walk(TaskTreeNode start) {
    final stack = [start];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final kids = childrenOf[node.task.id];
      if (kids == null) continue;
      final next = [
        for (final t in [...kids]..sort(sib))
          if (visited.add(t.id)) TaskTreeNode(t, node.depth + 1),
      ];
      node.children = next;
      stack.addAll(next);
    }
  }

  for (final n in out) {
    walk(n);
  }
  // T-ST-4: concurrent offline edits can form a parent cycle; promote unvisited nodes
  // deterministically to depth 0 instead of dropping them and their subtrees.
  if (visited.length < tasks.length) {
    final cyclic =
        [
          for (final t in tasks)
            if (!visited.contains(t.id)) t,
        ]..sort((a, b) {
          final c = root(a, b);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
    for (final t in cyclic) {
      if (!visited.add(t.id)) continue;
      final n = TaskTreeNode(t, 0);
      out.add(n);
      walk(n);
    }
  }
  return out;
}

typedef FlatTaskRow = ({
  Task task,
  int depth,
  bool hasChildren,
  int childCount,
  int completedChildCount,
});

/// Pre-order. A collapsed task emits its own row but none of its descendants.
List<FlatTaskRow> flattenTree(
  List<Task> tasks, {
  Set<String> collapsed = const {},
}) {
  final rows = <FlatTaskRow>[];
  final stack = buildTaskTree(tasks).reversed.toList();
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    final kids = node.children.map((c) => c.task).toList();
    rows.add((
      task: node.task,
      depth: node.depth,
      hasChildren: kids.isNotEmpty,
      childCount: kids.where((c) => !c.isCompleted).length,
      completedChildCount: kids.where((c) => c.isCompleted).length,
    ));
    if (kids.isNotEmpty && !collapsed.contains(node.task.id)) {
      stack.addAll(node.children.reversed);
    }
  }
  return rows;
}

({int done, int total}) subtreeProgress(TaskTreeNode node) {
  var done = 0, total = 0;
  final stack = [...node.children];
  while (stack.isNotEmpty) {
    final c = stack.removeLast();
    total++;
    if (c.task.isCompleted) done++;
    stack.addAll(c.children);
  }
  return (done: done, total: total);
}

/// A cycle: the candidate parent is the task or its descendant.
bool wouldCycle(List<Task> tasks, String movingId, String? candidateParentId) {
  if (candidateParentId == null) return false;
  if (candidateParentId == movingId) return true;
  final byId = {for (final t in tasks) t.id: t};
  String? cursor = candidateParentId;
  final seen = <String>{};
  while (cursor != null) {
    if (cursor == movingId) return true;
    if (!seen.add(cursor)) break; // a pre-existing cycle in the data
    cursor = byId[cursor]?.parentId;
  }
  return false;
}

/// After the parent's current last child (or 0), never tying. [movedId] is left out if already a child.
double rankAfterChildren(
  List<Task> tasks,
  String parentId, [
  String movedId = '',
]) {
  final kids = tasks.where((t) => t.parentId == parentId).toList()
    ..sort(bySortOrder);
  return rankMoveWrites(
    kids.map(_r).toList(),
    movedId,
    kids.length,
  ).first.sortOrder;
}

typedef ReparentTarget = ({
  String? parentId,
  double sortOrder,
  List<RankWrite> writes,
});

/// Indent: under the preceding sibling (same project and section) as its last child; null without one.
ReparentTarget? indentTarget(
  List<Task> tasks,
  String id, [
  List<Task>? allTasks,
]) {
  final task = tasks.where((t) => t.id == id).firstOrNull;
  if (task == null) return null;
  final ids = {for (final t in tasks) t.id};
  String? parentOf(Task t) =>
      t.parentId != null && ids.contains(t.parentId) ? t.parentId : null;
  final mine = parentOf(task);
  final siblings =
      tasks
          .where(
            (t) =>
                parentOf(t) == mine &&
                t.projectId == task.projectId &&
                t.sectionId == task.sectionId,
          )
          .toList()
        ..sort(bySortOrder);
  final idx = siblings.indexWhere((s) => s.id == id);
  if (idx <= 0) return null;
  final newParent = siblings[idx - 1];
  final rank = rankAfterChildren(allTasks ?? tasks, newParent.id, id);
  return (
    parentId: newParent.id,
    sortOrder: rank,
    writes: [(id: id, sortOrder: rank)],
  );
}

/// Outdent: to the grandparent (or root), right after the former parent.
ReparentTarget? outdentTarget(List<Task> tasks, String id) {
  final task = tasks.where((t) => t.id == id).firstOrNull;
  if (task == null || task.parentId == null) return null;
  final parent = tasks.where((t) => t.id == task.parentId).firstOrNull;
  if (parent == null) return null;
  final ids = {for (final t in tasks) t.id};
  String? parentOf(Task t) =>
      t.parentId != null && ids.contains(t.parentId) ? t.parentId : null;
  final grandparent = parentOf(parent);
  final uncles =
      tasks
          .where(
            (t) =>
                parentOf(t) == grandparent &&
                t.projectId == parent.projectId &&
                t.sectionId == parent.sectionId,
          )
          .toList()
        ..sort(bySortOrder);
  final pIdx = uncles.indexWhere((u) => u.id == parent.id);
  final writes = rankMoveWrites(uncles.map(_r).toList(), id, pIdx + 1);
  return (
    parentId: grandparent,
    sortOrder: writes.firstWhere((w) => w.id == id).sortOrder,
    writes: writes,
  );
}
