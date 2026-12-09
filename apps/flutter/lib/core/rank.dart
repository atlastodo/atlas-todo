// Fractional ranking for sort_order, ported from packages/todo-core/src/rank.ts and reorder.ts.
// Tests: test/task_tree_test.dart.

typedef RankWrite = ({String id, double sortOrder});

/// The midpoint of the neighbours' ranks; null where there is no neighbour.
double rankBetween(double? before, double? after) {
  if (before == null && after == null) return 0;
  if (before == null) return after! - 1;
  if (after == null) return before + 1;
  return (before + after) / 2;
}

/// The writes that place [movedId] at [toIndex] among [siblings]. A single fractional write is kept
/// only when strictly between the neighbours, else the siblings are renumbered.
List<RankWrite> rankMoveWrites(
  List<({String id, double sortOrder})> siblings,
  String movedId,
  int toIndex,
) {
  final others = siblings.where((s) => s.id != movedId).toList();
  final at = toIndex.clamp(0, others.length);
  final before = at > 0 ? others[at - 1].sortOrder : null;
  final after = at < others.length ? others[at].sortOrder : null;
  final rank = rankBetween(before, after);
  if ((before == null || rank > before) && (after == null || rank < after)) {
    return [(id: movedId, sortOrder: rank)];
  }
  final ordered = [...others.sublist(0, at), null, ...others.sublist(at)];
  final writes = <RankWrite>[];
  for (var i = 0; i < ordered.length; i++) {
    final item = ordered[i];
    if (item == null) {
      writes.add((id: movedId, sortOrder: i.toDouble()));
    } else if (item.sortOrder != i) {
      writes.add((id: item.id, sortOrder: i.toDouble()));
    }
  }
  return writes;
}

/// Moves the item at [from] to [to]; null for a no-op. `writes` holds every rank to apply.
({String id, double sortOrder, List<RankWrite> writes})? reorderRank(
  List<({String id, double sortOrder})> items,
  int from,
  int to,
) {
  if (from == to ||
      from < 0 ||
      from >= items.length ||
      to < 0 ||
      to >= items.length) {
    return null;
  }
  final moved = items[from];
  final writes = rankMoveWrites(items, moved.id, to);
  return (
    id: moved.id,
    sortOrder: writes.firstWhere((w) => w.id == moved.id).sortOrder,
    writes: writes,
  );
}
