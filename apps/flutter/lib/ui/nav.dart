import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

enum DestKind {
  today,
  upcoming,
  inbox,
  all,
  completed,
  trash,
  archive,
  projects,
  project,
  calendar,
  filters,
  filter,
  label,
  habits,
  stats,
  countdowns,
  focus,
  activity,
  settings,
  search,
  assigned,
  notifications,
}

@immutable
class Destination {
  const Destination(this.kind, [this.id]);
  final DestKind kind;
  final String? id;

  @override
  bool operator ==(Object other) =>
      other is Destination && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);

  /// The same sidebar entry: Settings is one entry whatever section it shows (N-20).
  bool sameEntry(Destination other) =>
      kind == other.kind && (kind == DestKind.settings || id == other.id);
}

class Nav extends InheritedWidget {
  const Nav({
    super.key,
    required this.current,
    required this.go,
    required this.openTask,
    this.sidebarHidden = false,
    required super.child,
  });
  final Destination current;
  final void Function(Destination) go;
  final void Function(Task) openTask;

  /// N-2: true on desktop/web when the inline sidebar is closed and the top-left toggle overlays
  /// the header area.
  final bool sidebarHidden;

  static Nav of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Nav>()!;
  static Nav? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Nav>();

  @override
  bool updateShouldNotify(Nav old) =>
      old.current != current || old.sidebarHidden != sidebarHidden;
}
