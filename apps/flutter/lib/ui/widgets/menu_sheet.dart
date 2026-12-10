// N-3b: the phone's Menu tab, after atlas-todo's MenuSheet: an 85%-height bottom sheet with large
// rows in groups. A long press on a project or filter opens its actions.

import 'sync_badge.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../shell.dart' show AppTitle;
import '../screens/filters.dart';
import '../theme.dart';
import 'common.dart';
import 'pickers.dart';
import '../icons.dart';
import '../../core/strings.dart';
import '../screens/sharing.dart' show showShareDialog;
import 'sheet.dart';

Future<void> showMenuSheet(BuildContext context) =>
    openOnce(context, 'menu', () {
      final nav = Nav.of(context);
      Haptics.impact(light: true);
      return showSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => Nav(
          current: nav.current,
          go: nav.go,
          openTask: nav.openTask,
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.85,
            child: const _MenuSheet(),
          ),
        ),
      );
    });

class _MenuSheet extends StatelessWidget {
  const _MenuSheet();

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final nav = Nav.of(context);
    final c = context.c;
    final hidden = store.prefs.hiddenNav;

    void go(Destination d) {
      Navigator.pop(context);
      nav.go(d);
    }

    Widget head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Caps(t, color: c.faint),
    );
    Widget row(
      IconData icon,
      String label,
      Destination d, {
      Color? color,
      int? count,
      VoidCallback? onLongPress,
    }) => ListTile(
      minTileHeight: 54,
      leading: Icon(icon, color: color ?? c.muted),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: nav.current.sameEntry(d) ? FontWeight.w600 : null,
        ),
      ),
      trailing: count != null && count > 0
          ? Text('$count', style: TextStyle(color: c.faint))
          : null,
      selected: nav.current.sameEntry(d),
      selectedColor: c.accentText,
      onTap: () => go(d),
      onLongPress: onLongPress == null
          ? null
          : () {
              Haptics.impact();
              onLongPress();
            },
    );
    int openIn(Project p) => store.liveTasks
        .where(
          (t) => t.projectId == p.id && !t.isCompleted && t.parentId == null,
        )
        .length;

    final favProjects = store.activeProjects
        .where(store.isFavoriteProject)
        .toList();
    final favFilters = store.filters.where(store.isFavoriteFilter).toList();

    return ListView(
      key: const ValueKey('menu-sheet'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // HI-7: Undo and Redo, here as in the sidebar.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
          child: Row(
            children: [
              const Expanded(child: AppTitle()),
              IconBtn(
                icon: Icons.undo,
                tooltip: tr('Undo'),
                color: store.canUndo ? null : c.faint.withValues(alpha: 0.5),
                onTap: store.canUndo ? () => undoWithToast(context) : null,
              ),
              IconBtn(
                icon: Icons.redo,
                tooltip: tr('Redo'),
                color: store.canRedo ? null : c.faint.withValues(alpha: 0.5),
                onTap: store.canRedo ? () => redoWithToast(context) : null,
              ),
            ],
          ),
        ),
        // SY-U-1: the sync badge, under the title.
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 0, 12, 4),
          child: Align(alignment: Alignment.centerLeft, child: SyncBadge()),
        ),
        head(tr('Smart lists')),
        row(Icons.search, tr('Search'), const Destination(DestKind.search)),
        if (!hidden.contains('today'))
          row(
            Icons.wb_sunny_outlined,
            tr('Today'),
            const Destination(DestKind.today),
          ),
        if (!hidden.contains('upcoming'))
          row(
            Icons.event_outlined,
            tr('Upcoming'),
            const Destination(DestKind.upcoming),
          ),
        if (!hidden.contains('inbox'))
          row(
            Icons.inbox_outlined,
            tr('Inbox'),
            const Destination(DestKind.inbox),
            count: store.inbox.length,
          ),
        if (!hidden.contains('all'))
          row(
            Icons.checklist,
            tr('All tasks'),
            const Destination(DestKind.all),
          ),
        if (favProjects.isNotEmpty || favFilters.isNotEmpty) ...[
          head(tr('Favorites')),
          for (final p in favProjects)
            row(
              iconFor(p.icon),
              p.name,
              Destination(DestKind.project, p.id),
              color: hex(p.color),
              count: openIn(p),
              onLongPress: () => _projectActions(context, p),
            ),
          for (final f in favFilters)
            row(
              iconFor(f.icon, fallback: Icons.filter_list),
              f.name,
              Destination(DestKind.filter, f.id),
              color: hex(f.color),
              onLongPress: () => _filterActions(context, f),
            ),
        ],
        head(tr('Views & tools')),
        row(
          Icons.calendar_month_outlined,
          tr('Calendar'),
          const Destination(DestKind.calendar),
        ),
        if (store.prefs.habitsEnabled)
          row(
            Icons.local_fire_department_outlined,
            tr('Habits'),
            const Destination(DestKind.habits),
          ),
        if (store.prefs.statsEnabled)
          row(Icons.bar_chart, tr('Stats'), const Destination(DestKind.stats)),
        if (store.prefs.focusEnabled)
          row(
            Icons.timer_outlined,
            tr('Focus'),
            const Destination(DestKind.focus),
          ),
        if (store.prefs.countdownsEnabled)
          row(
            Icons.hourglass_bottom,
            tr('Countdowns'),
            const Destination(DestKind.countdowns),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
          child: Row(
            children: [
              Expanded(child: Caps(tr('Projects'), color: c.faint)),
              IconBtn(
                icon: Icons.add,
                size: 20,
                tooltip: tr('New project'),
                onTap: () => editProjectDialog(context),
              ),
            ],
          ),
        ),
        for (final r in store.menuProjectRows())
          Padding(
            padding: EdgeInsets.only(left: 16.0 * r.depth),
            child: r.project.isFolder
                ? ListTile(
                    key: ValueKey('menu-folder-${r.project.id}'),
                    minTileHeight: 54,
                    leading: Icon(
                      store.prefs.folderCollapsed.containsKey(r.project.id)
                          ? Icons.folder_outlined
                          : Icons.folder_open_outlined,
                      color: hex(r.project.color),
                    ),
                    title: Text(
                      r.project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                    ),
                    trailing: Icon(
                      store.prefs.folderCollapsed.containsKey(r.project.id)
                          ? Icons.expand_more
                          : Icons.expand_less,
                      color: c.faint,
                    ),
                    onTap: () => store.toggleFolder(r.project),
                    onLongPress: () {
                      Haptics.impact();
                      _actions(
                        context,
                        r.project.name,
                        folderActions(context, r.project),
                      );
                    },
                  )
                : row(
                    iconFor(r.project.icon),
                    r.project.name,
                    Destination(DestKind.project, r.project.id),
                    color: hex(r.project.color),
                    count: openIn(r.project),
                    onLongPress: () => _projectActions(context, r.project),
                  ),
          ),
        row(
          Icons.folder_open_outlined,
          tr('Projects'),
          const Destination(DestKind.projects),
        ),
        head(tr('Filters')),
        for (final f in store.filters)
          row(
            iconFor(f.icon, fallback: Icons.filter_list),
            f.name,
            Destination(DestKind.filter, f.id),
            color: hex(f.color),
            onLongPress: () => _filterActions(context, f),
          ),
        row(Icons.tune, tr('Filters'), const Destination(DestKind.filters)),
        if (store.hasSharedProjects)
          row(
            Icons.person_outline,
            tr('Assigned to me'),
            const Destination(DestKind.assigned),
          ),
        if (store.actorId != null)
          row(
            Icons.notifications_none,
            tr('Notifications'),
            const Destination(DestKind.notifications),
          ),
        head(tr('History & trash')),
        row(
          Icons.history,
          tr('Activity'),
          const Destination(DestKind.activity),
        ),
        if (!hidden.contains('completed'))
          row(
            Icons.check_circle_outline,
            tr('Completed'),
            const Destination(DestKind.completed),
          ),
        row(
          Icons.archive_outlined,
          tr('Archive'),
          const Destination(DestKind.archive),
        ),
        row(
          Icons.delete_outline,
          tr('Recently deleted'),
          const Destination(DestKind.trash),
        ),
        head(tr('Settings')),
        row(
          Icons.settings_outlined,
          tr('Settings'),
          const Destination(DestKind.settings),
        ),
      ],
    );
  }
}

Future<void> _actions(
  BuildContext context,
  String title,
  List<(IconData, String, VoidCallback, bool)> items,
) {
  final c = context.c;
  return showSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        key: const ValueKey('menu-item-actions'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          for (final (icon, label, run, danger) in items)
            ListTile(
              minTileHeight: 54,
              leading: Icon(icon, color: danger ? c.danger : c.muted),
              title: Text(
                label,
                style: TextStyle(fontSize: 16, color: danger ? c.danger : null),
              ),
              onTap: () {
                Navigator.pop(ctx);
                run();
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

void _projectActions(BuildContext context, Project p) {
  final store = context.readStore;
  _actions(context, p.name, [
    (
      Icons.edit_outlined,
      tr('Edit project'),
      () => editProjectDialog(context, projectId: p.id),
      false,
    ),
    (
      Icons.group_add_outlined,
      tr('Share'),
      () => showShareDialog(context, p),
      false,
    ),
    (
      store.isFavoriteProject(p) ? Icons.star : Icons.star_border,
      store.isFavoriteProject(p)
          ? tr('Remove from favourites')
          : tr('Add to favourites'),
      () => store.toggleFavoriteProject(p),
      false,
    ),
    (
      Icons.drive_file_move_outline,
      tr('Move to folder…'),
      () => moveToFolder(context, p),
      false,
    ),
    (
      Icons.archive_outlined,
      tr('Archive'),
      () => store.updateProject(p, (x) => x.archivedAt = store.now),
      false,
    ),
    (
      Icons.delete_outline,
      tr('Delete'),
      () async {
        if (await confirm(
          context,
          title: tr('Delete project?'),
          message: tr('“{{name}}” and all its tasks will be deleted.', {
            'name': p.name,
          }),
        )) {
          store.deleteProject(p);
        }
      },
      true,
    ),
  ]);
}

void _filterActions(BuildContext context, SavedFilter f) {
  final store = context.readStore;
  _actions(context, f.name, [
    (
      Icons.edit_outlined,
      tr('Edit filter'),
      () => showFilterEditor(context, filter: f),
      false,
    ),
    (
      store.isFavoriteFilter(f) ? Icons.star : Icons.star_border,
      store.isFavoriteFilter(f)
          ? tr('Remove from favourites')
          : tr('Add to favourites'),
      () => store.toggleFavoriteFilter(f),
      false,
    ),
    (
      Icons.delete_outline,
      tr('Delete filter'),
      () {
        store.deleteFilter(f);
        toast(
          context,
          tr('Deleted “{{name}}”', {'name': f.name}),
          action: tr('Undo'),
          onAction: () => store.restoreItem(TrashKind.filter, f.id),
        );
      },
      true,
    ),
  ]);
}
