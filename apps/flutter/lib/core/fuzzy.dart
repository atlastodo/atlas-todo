// The command palette's fuzzy matcher, after todo-core's fuzzy.ts: a query matches when its
// characters appear in order in the text; contiguous and early matches score higher.

/// The score of [query] as a subsequence of [text], or null when it is not one.
double? scoreMatch(String text, String query) {
  if (query.isEmpty) return 0;
  final t = text.toLowerCase();
  final q = query.toLowerCase();
  var ti = 0;
  var score = 0.0;
  var streak = 0;
  var first = -1;
  for (final ch in q.split('')) {
    final idx = t.indexOf(ch, ti);
    if (idx == -1) return null;
    if (first < 0) first = idx;
    if (idx == ti) {
      streak++;
      score += 2 + streak; // contiguous runs
    } else {
      streak = 0;
      score += 1;
    }
    ti = idx + 1;
  }
  return score - first * 0.1; // earlier first matches
}

/// [items] that match [query], best first; stable for equal scores. An empty query keeps all, in
/// order. A match on [keywords] alone scores one less than the same match on the label.
List<T> filterActions<T>(
  String query,
  List<T> items, {
  required String Function(T) label,
  String? Function(T)? keywords,
}) {
  final q = query.trim();
  if (q.isEmpty) return items;
  final scored = <(T, int, double)>[];
  for (var i = 0; i < items.length; i++) {
    final l = scoreMatch(label(items[i]), q);
    final kw = keywords?.call(items[i]);
    final k = kw == null ? null : scoreMatch(kw, q);
    final best = l == null
        ? (k == null ? null : k - 1)
        : (k == null ? l : (l > k - 1 ? l : k - 1));
    if (best != null) scored.add((items[i], i, best));
  }
  scored.sort((a, b) {
    final c = b.$3.compareTo(a.$3);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final s in scored) s.$1];
}
