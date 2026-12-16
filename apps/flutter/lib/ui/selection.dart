// Multi-select for task lists (spec/lists.md L-S-*). One controller per shell; navigating clears it.

import 'package:flutter/widgets.dart';

class SelectionController extends ChangeNotifier {
  final Set<String> _ids = {};

  /// The task ids the current list shows, set by the list as it builds (for Select all).
  List<String> visible = const [];
  bool _active = false;

  /// In select mode a tap toggles a row and swipe is off (T-SW-9).
  bool get active => _active;
  Set<String> get ids => Set.unmodifiable(_ids);
  int get count => _ids.length;
  bool contains(String id) => _ids.contains(id);

  /// The keyboard cursor (j/k, spec N-5): a task id in [visible], or null before the first j.
  String? cursor;

  /// Moves the cursor [delta] rows through [visible], starting at the top.
  void moveCursor(int delta) {
    if (visible.isEmpty) return;
    final at = cursor == null ? -1 : visible.indexOf(cursor!);
    final next = at < 0
        ? (delta > 0 ? 0 : visible.length - 1)
        : (at + delta).clamp(0, visible.length - 1);
    cursor = visible[next];
    notifyListeners();
  }

  void start([String? id]) {
    _active = true;
    if (id != null) _ids.add(id);
    notifyListeners();
  }

  void toggle(String id) {
    if (_ids.remove(id)) {
      // L-S-8: clearing one of a selected section's tasks takes the section out.
      _sections.removeWhere((_, tasks) => tasks.contains(id));
    } else {
      _ids.add(id);
    }
    _active = true;
    notifyListeners();
  }

  // ─── Sections (L-S-8) ───────────────────────────────────────────────────────────────────
  /// Selected sections, each with the task ids it selected along with it.
  final Map<String, Set<String>> _sections = {};
  Set<String> get sectionIds => Set.unmodifiable(_sections.keys);
  bool containsSection(String id) => _sections.containsKey(id);

  /// The tasks selected along with a section.
  Set<String> get sectionTaskIds => {for (final s in _sections.values) ...s};

  /// Marks or clears a section; marking selects [taskIds] too, clearing drops them.
  void toggleSection(String id, Iterable<String> taskIds) {
    final had = _sections.remove(id);
    if (had != null) {
      _ids.removeAll(had);
    } else {
      final tasks = taskIds.toSet();
      _sections[id] = tasks;
      _ids.addAll(tasks);
    }
    _active = true;
    notifyListeners();
  }

  void selectAll(Iterable<String> ids) {
    _active = true;
    _ids.addAll(ids);
    notifyListeners();
  }

  // ─── Paint selection (L-S-6) ────────────────────────────────────────────────────────────
  // Press a row in select mode and drag across others: the range from the anchor to the row under
  // the pointer is selected (or deselected, when the anchor was selected). Shrinking the range
  // puts rows back the way they were, as in the original's SelectionProvider.

  String? _anchor;
  bool _paintSelect = true;
  bool _painted = false;
  Set<String> _base = const {};

  bool get painting => _anchor != null;

  void paintBegin(String id) {
    _anchor = id;
    _painted = false;
    _base = Set.of(_ids);
    _paintSelect = !_ids.contains(id);
  }

  void paintOver(String id) {
    final anchor = _anchor;
    if (anchor == null) return;
    // Wobbling on the anchor itself is a tap, which the row handles.
    if (!_painted && id == anchor) return;
    final a = visible.indexOf(anchor), b = visible.indexOf(id);
    if (a < 0 || b < 0) return;
    _painted = true;
    _active = true;
    _ids
      ..clear()
      ..addAll(_base);
    for (final x in visible.sublist(a < b ? a : b, (a < b ? b : a) + 1)) {
      _paintSelect ? _ids.add(x) : _ids.remove(x);
    }
    notifyListeners();
  }

  /// Ends a paint; true when it changed the selection (so the release is not also a tap).
  bool paintEnd() {
    final painted = _painted;
    _anchor = null;
    _painted = false;
    _base = const {};
    return painted;
  }

  void clear() {
    if (!_active && _ids.isEmpty && _sections.isEmpty && cursor == null) {
      return;
    }
    cursor = null;
    _ids.clear();
    _sections.clear();
    _active = false;
    notifyListeners();
  }
}

class SelectionScope extends InheritedNotifier<SelectionController> {
  const SelectionScope({
    super.key,
    required SelectionController controller,
    required super.child,
  }) : super(notifier: controller);

  static SelectionController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SelectionScope>()?.notifier;
  static SelectionController? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SelectionScope>()?.notifier;
}
