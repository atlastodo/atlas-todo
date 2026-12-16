import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/filter_query.dart';
import '../../core/format.dart';
import '../../core/grouping.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../selection.dart';
import '../theme.dart';
import '../widgets/plan_day_sheet.dart';
import '../widgets/common.dart';
import 'filters.dart' show showFilterEditor;
import '../widgets/quick_add_field.dart';
import '../widgets/task_row.dart';
import '../icons.dart';
import '../../core/strings.dart';
import '../widgets/sheet.dart';

/// Group / sort / show-completed menu (the sliders button in the original's header).
/// L-G-3: Group by / Sort by as a bottom sheet with large rows; picking one applies it and closes.
Future<void> showViewOptionsSheet(
  BuildContext context,
  String viewKey, {
  ViewOptions fallback = const ViewOptions(),
  bool allowGroup = true,
  bool allowCompleted = true,
}) => openOnce(context, 'view-options', () {
  final store = context.readStore;
  final c = context.c;
  final o = store.viewOptions(viewKey, fallback);
  return showSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      Widget head(String t) => Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Caps(t, color: c.faint),
      );
      Widget opt(String label, bool selected, void Function() apply) =>
          ListTile(
            minTileHeight: 52,
            title: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                color: selected ? c.accentText : c.text,
              ),
            ),
            trailing: selected ? Icon(Icons.check, color: c.accent) : null,
            onTap: () {
              apply();
              Navigator.pop(ctx);
            },
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            key: ValueKey('view-options-sheet'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (allowGroup) ...[
                head(tr('Group by')),
                for (final g in GroupBy.values)
                  opt(
                    ViewOptionsButton._groupLabel(g),
                    o.groupBy == g,
                    () => store.setViewOptions(viewKey, o.copyWith(groupBy: g)),
                  ),
                const Divider(),
              ],
              head(tr('Sort by')),
              for (final s in SortBy.values)
                opt(
                  ViewOptionsButton._sortLabel(s),
                  o.sortBy == s,
                  () => store.setViewOptions(viewKey, o.copyWith(sortBy: s)),
                ),
              // L-G-2: a switch, not a pick, so it toggles and closes like the rest.
              if (allowCompleted) ...[
                const Divider(),
                SwitchListTile(
                  key: const ValueKey('show-completed'),
                  title: Text(
                    tr('Show completed'),
                    style: TextStyle(fontSize: 16, color: c.text),
                  ),
                  value: o.showCompleted,
                  onChanged: (v) {
                    store.setViewOptions(viewKey, o.copyWith(showCompleted: v));
                    Navigator.pop(ctx);
                  },
                ),
              ],
              SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
});

class ViewOptionsButton extends StatelessWidget {
  const ViewOptionsButton({
    super.key,
    required this.viewKey,
    this.fallback = const ViewOptions(),
    this.allowGroup = true,
    this.allowCompleted = true,
  });
  final String viewKey;
  final ViewOptions fallback;
  final bool allowGroup;

  /// L-G-2: offers Show completed (projects have their own, filters say it in the query).
  final bool allowCompleted;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final o = store.viewOptions(viewKey, fallback);
    PopupMenuItem<void Function()> radio(
      String label,
      bool selected,
      void Function() apply,
    ) => PopupMenuItem(
      height: 36,
      value: apply,
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: selected
                ? Icon(Icons.check, size: 17, color: c.accent)
                : null,
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: selected ? c.accentText : c.text,
            ),
          ),
        ],
      ),
    );
    PopupMenuItem<void Function()> heading(String label) => PopupMenuItem(
      enabled: false,
      height: 30,
      child: Caps(label, color: c.faint),
    );
    // L-G-3: phones get a bottom sheet with large rows instead of the dropdown.
    if (isPhone(context)) {
      return IconButton(
        tooltip: tr('View options'),
        icon: Icon(Icons.tune, size: 20, color: c.muted),
        onPressed: () => showViewOptionsSheet(
          context,
          viewKey,
          fallback: fallback,
          allowGroup: allowGroup,
          allowCompleted: allowCompleted,
        ),
      );
    }
    return MenuBtn<void Function()>(
      tooltip: tr('View options'),
      icon: Icons.tune,
      onSelected: (f) => f(),
      itemBuilder: (_) => [
        if (allowGroup) ...[
          heading(tr('Group by')),
          for (final g in GroupBy.values)
            radio(
              _groupLabel(g),
              o.groupBy == g,
              () => store.setViewOptions(viewKey, o.copyWith(groupBy: g)),
            ),
          PopupMenuDivider(),
        ],
        heading(tr('Sort by')),
        for (final s in SortBy.values)
          radio(
            _sortLabel(s),
            o.sortBy == s,
            () => store.setViewOptions(viewKey, o.copyWith(sortBy: s)),
          ),
        if (allowCompleted) ...[
          PopupMenuDivider(),
          radio(
            tr('Show completed'),
            o.showCompleted,
            () => store.setViewOptions(
              viewKey,
              o.copyWith(showCompleted: !o.showCompleted),
            ),
          ),
        ],
      ],
    );
  }

  static String _groupLabel(GroupBy g) => switch (g) {
    GroupBy.none => tr('None'),
    GroupBy.date => tr('Due date'),
    GroupBy.priority => tr('Priority'),
    GroupBy.label => tr('Label'),
    GroupBy.project => tr('Project'),
  };
  static String _sortLabel(SortBy s) => switch (s) {
    SortBy.manual => tr('Manual'),
    SortBy.due => tr('Due date'),
    SortBy.priority => tr('Priority'),
    SortBy.alpha => tr('Name'),
    SortBy.created => tr('Date added'),
    SortBy.modified => tr('Last modified'),
  };
}

/// Scaffold shared by the list screens: header, quick add, then [body].
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.title,
    required this.body,
    this.leading,
    this.actions = const [],
    this.subtitle,
    this.quickAdd,
    this.selectable,
    this.toolbarLeading,
  });
  final Widget? toolbarLeading;
  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final String? subtitle;

  /// A quick-add field shown above the list on wide screens; phones use the + button (QA-6).
  final Widget? quickAdd;

  /// The tasks this list shows, when they can be selected (L-S-1). Adds the Select button.
  final List<Task>? selectable;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final wide = !isPhone(context);
    final sel = SelectionScope.of(context);
    if (sel != null && selectable != null) {
      sel.visible = [for (final t in selectable!) t.id];
    }
    final selectButton =
        sel != null &&
            selectable != null &&
            selectable!.isNotEmpty &&
            !sel.active
        ? TextButton.icon(
            onPressed: () => sel.start(),
            icon: Icon(Icons.checklist, size: 19),
            label: Text(tr('Select')),
            style: TextButton.styleFrom(foregroundColor: context.c.muted),
          )
        : null;
    final showField = quickAdd != null && (wide || quickAdd is! QuickAddField);
    return Column(
      children: [
        PageHeader(
          title: title,
          leading: leading,
          toolbarLeading: toolbarLeading,
          actions: [?selectButton, ...actions],
          subtitle: subtitle,
        ),
        Expanded(
          // PERF-1: a task list builds only the rows in view.
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 24 : 12,
                  8,
                  wide ? 24 : 12,
                  96,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    if (showField)
                      SliverToBoxAdapter(
                        child: ContentWidth(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 8),
                            child: quickAdd!,
                          ),
                        ),
                      ),
                    switch (body) {
                      final GroupedTaskList list => list.asSliver(),
                      final LazyRows rows => SliverList.list(
                        children: [
                          for (final w in rows.children)
                            ContentRow(key: w.key, child: w),
                        ],
                      ),
                      _ => SliverToBoxAdapter(child: ContentWidth(child: body)),
                    },
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// L-G-2: with Show completed on, the list's completed tasks (those [inList] takes) as a last
/// Completed group, newest first.
List<TaskGroup> withCompleted(
  List<TaskGroup> groups,
  ViewOptions o,
  AppStore store,
  bool Function(Task t) inList,
) {
  if (!o.showCompleted) return groups;
  final done = store.completed.where(inList).toList();
  if (done.isEmpty) return groups;
  return [...groups, TaskGroup('completed', tr('Completed'), done)];
}

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final now = store.now;
    final key = 'today';
    final o = store.viewOptions(key, ViewOptions(sortBy: SortBy.due));
    final tasks = store.today;
    List<TaskGroup> groups;
    if (o.groupBy == GroupBy.none) {
      final overdue = tasks.where(store.isOverdue).toList();
      final today = tasks.where((t) => !store.isOverdue(t)).toList();
      groups = [
        if (overdue.isNotEmpty)
          TaskGroup(
            'overdue',
            tr('Overdue'),
            sortTasks(overdue, o.sortBy),
            danger: true,
          ),
        if (today.isNotEmpty)
          TaskGroup('today', tr('Today'), sortTasks(today, o.sortBy)),
      ];
    } else {
      groups = groupTasks(tasks, o.groupBy, o.sortBy, store);
    }
    // L-G-2: what was done today.
    groups = withCompleted(
      groups,
      o,
      store,
      (t) => t.completedAt != null && dayOffset(t.completedAt!, now) == 0,
    );
    final p = zonedParts(now);
    return ListPage(
      title: tr('Today'),
      subtitle: capFirst(
        '${weekdaysLongSun0[p.weekday]}, ${p.day} ${monthsLong[p.month]}',
      ),
      selectable: tasks,
      toolbarLeading: TextButton.icon(
        onPressed: () => showPlanDay(context),
        icon: Icon(Icons.edit_calendar_outlined, size: 19),
        label: Text(tr('Plan day')),
      ),
      actions: [
        ViewOptionsButton(
          viewKey: key,
          fallback: ViewOptions(sortBy: SortBy.due),
        ),
      ],
      quickAdd: QuickAddField(defaultDue: endOfDay(now)),
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.wb_sunny_outlined,
              title: tr('All clear for today'),
              message: tr(
                'Enjoy the calm, or plan something with the field above.',
              ),
            )
          : GroupedTaskList(
              groups: groups,
              reorderable: o.sortBy == SortBy.manual,
            ),
    );
  }
}

/// Upcoming (spec/lists.md L-3): by day for the coming week, then by month; the group and sort
/// options are changeable and remembered (default: by date, manual order).
class UpcomingScreen extends StatelessWidget {
  const UpcomingScreen({super.key});

  static final viewKey = 'upcoming';
  static final fallback = ViewOptions(
    groupBy: GroupBy.date,
    sortBy: SortBy.manual,
  );

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final now = store.now;
    final tasks = store.upcoming;
    final o = store.viewOptions(viewKey, fallback);
    List<TaskGroup> groups;
    if (o.groupBy == GroupBy.date) {
      // One group per day for the coming week, then one per month.
      groups = [];
      final byKey = <String, List<Task>>{};
      final titles = <String, String>{};
      for (final t in sortTasks(tasks, SortBy.due)) {
        final off = dayOffset(t.dueAt!, now);
        final String key;
        if (off <= 7) {
          key = dayKey(t.dueAt!);
          titles[key] = formatDayHeading(t.dueAt!, now);
        } else {
          final p = zonedParts(t.dueAt!);
          key = 'm${p.year}-${'${p.month}'.padLeft(2, '0')}';
          titles[key] =
              '${monthsHeading[p.month]}${p.year != zonedParts(now).year ? ' ${p.year}' : ''}';
        }
        (byKey[key] ??= []).add(t);
      }
      for (final e in byKey.entries) {
        groups.add(
          TaskGroup(
            e.key,
            titles[e.key]!,
            o.sortBy == SortBy.manual ? e.value : sortTasks(e.value, o.sortBy),
          ),
        );
      }
    } else {
      groups = groupTasks(tasks, o.groupBy, o.sortBy, store);
    }
    groups = withCompleted(
      groups,
      o,
      store,
      (t) => t.dueAt != null && dayOffset(t.dueAt!, now) > 0,
    );
    return ListPage(
      title: tr('Upcoming'),
      selectable: tasks,
      actions: [ViewOptionsButton(viewKey: viewKey, fallback: fallback)],
      quickAdd: QuickAddField(
        defaultDue: endOfDay(addDays(now, 1)),
        hint: tr('Add a task… (due tomorrow unless you say otherwise)'),
      ),
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.event_outlined,
              title: tr('Nothing upcoming'),
              message: tr('Tasks with a future due date show up here, by day.'),
            )
          : GroupedTaskList(
              groups: groups,
              reorderable: o.sortBy == SortBy.manual,
            ),
    );
  }
}

class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final key = 'inbox';
    final o = store.viewOptions(key);
    final groups = withCompleted(
      groupTasks(store.inbox, o.groupBy, o.sortBy, store),
      o,
      store,
      (t) => t.projectId == null && t.parentId == null,
    );
    return ListPage(
      title: tr('Inbox'),
      selectable: store.inbox,
      actions: [ViewOptionsButton(viewKey: key)],
      quickAdd: QuickAddField(),
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.inbox_outlined,
              title: tr('Inbox zero'),
              message: tr('New tasks without a project land here.'),
            )
          : GroupedTaskList(
              groups: groups,
              showProject: false,
              reorderable: o.sortBy == SortBy.manual,
            ),
    );
  }
}

class AllTasksScreen extends StatelessWidget {
  const AllTasksScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final key = 'all';
    final fallback = ViewOptions(groupBy: GroupBy.project);
    final o = store.viewOptions(key, fallback);
    final groups = withCompleted(
      groupTasks(store.openTasks, o.groupBy, o.sortBy, store),
      o,
      store,
      (_) => true,
    );
    return ListPage(
      title: tr('All tasks'),
      selectable: store.openTasks,
      actions: [ViewOptionsButton(viewKey: key, fallback: fallback)],
      quickAdd: QuickAddField(),
      body: groups.isEmpty
          ? EmptyState(icon: Icons.checklist, title: tr('No open tasks'))
          : GroupedTaskList(
              groups: groups,
              showProject: o.groupBy != GroupBy.project,
              reorderable: o.sortBy == SortBy.manual,
            ),
    );
  }
}

/// Completed (spec/lists.md L-C-*): newest first in This week / This month / Older (the last two
/// collapsed), with a search field and a project filter once there is any history.
class CompletedScreen extends StatefulWidget {
  const CompletedScreen({super.key});
  @override
  State<CompletedScreen> createState() => _CompletedScreenState();
}

class _CompletedScreenState extends State<CompletedScreen> {
  String _query = '';
  String? _project;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final t in store.completed)
        if ((q.isEmpty || t.title.toLowerCase().contains(q)) &&
            (_project == null || t.projectId == _project))
          t,
    ];
    final groups = groupCompleted(roots(shown), store.now);
    final projects = store.activeProjects;
    final header = store.completed.isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: tr('Search'),
                      prefixIcon: Icon(Icons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                // N-15: as wide as the search field, a long name cut short.
                SizedBox(
                  width: 260,
                  child: DropdownButton<String?>(
                    value: _project,
                    isExpanded: true,
                    hint: Text(tr('All projects')),
                    underline: SizedBox(),
                    borderRadius: BorderRadius.circular(10),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          tr('All projects'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final p in projects)
                        DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _project = v),
                  ),
                ),
              ],
            ),
          );
    return ListPage(
      title: tr('Completed'),
      selectable: shown,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?header,
          if (store.completed.isEmpty)
            EmptyState(
              icon: Icons.check_circle_outline,
              title: tr('Nothing completed yet'),
              message: tr('Ticked-off tasks are kept here.'),
            )
          else if (groups.isEmpty)
            Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                tr('No completed tasks match.'),
                style: TextStyle(color: c.faint),
              ),
            )
          else
            GroupedTaskList(
              groups: groups,
              initialCollapsed: {'thisMonth', 'older'},
            ),
        ],
      ),
    );
  }
}

class FilterResultScreen extends StatelessWidget {
  const FilterResultScreen({super.key, required this.filterId});
  final String filterId;
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final f = store.filters.where((f) => f.id == filterId).firstOrNull;
    if (f == null) {
      return EmptyState(icon: Icons.filter_list, title: tr('Filter not found'));
    }
    final parsed = parseFilter(f.query);
    final key = 'filter:${f.id}';
    final o = store.viewOptions(key, ViewOptions(sortBy: SortBy.due));
    return ListPage(
      title: f.name,
      leading: Icon(
        iconFor(f.icon, fallback: Icons.filter_list),
        color: hex(f.color),
        size: 26,
      ),
      selectable: parsed.ok ? store.filterTasks(parsed.ast!) : null,
      actions: [
        IconBtn(
          icon: Icons.edit_outlined,
          tooltip: tr('Edit filter'),
          onTap: () => showFilterEditor(context, filter: f),
        ),
        ViewOptionsButton(
          viewKey: key,
          fallback: ViewOptions(sortBy: SortBy.due),
          allowCompleted: false,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _InlineQuery(key: ValueKey('query-${f.id}'), filter: f),
          if (!parsed.ok)
            Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                tr('This filter does not parse: {{error}} (at {{at}})', {
                  'error': parsed.error,
                  'at': parsed.at,
                }),
                style: TextStyle(color: c.danger),
              ),
            )
          else
            Builder(
              builder: (_) {
                final groups = groupTasks(
                  store.filterTasks(parsed.ast!),
                  o.groupBy,
                  o.sortBy,
                  store,
                );
                return groups.isEmpty
                    ? EmptyState(
                        icon: Icons.filter_list,
                        title: tr('No matching tasks'),
                      )
                    : GroupedTaskList(
                        groups: groups,
                        reorderable: o.sortBy == SortBy.manual,
                      );
              },
            ),
        ],
      ),
    );
  }
}

/// F-7: the filter's query, editable in place. A query that parses saves itself after a pause
/// (one undo step); one that does not shows its error and is left unsaved.
class _InlineQuery extends StatefulWidget {
  const _InlineQuery({super.key, required this.filter});
  final SavedFilter filter;
  @override
  State<_InlineQuery> createState() => _InlineQueryState();
}

class _InlineQueryState extends State<_InlineQuery> {
  late final _ctrl = TextEditingController(text: widget.filter.query);
  Timer? _debounce;
  String? _error;
  late AppStore _store;

  /// Typed here and not yet saved: only then does leaving save, so an edit made elsewhere (the
  /// editor dialog) is never overwritten by this field's older text.
  bool _dirty = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = context.readStore;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _save();
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final q = _ctrl.text.trim();
    if (!_dirty ||
        q == widget.filter.query ||
        q.isEmpty ||
        !parseFilter(q).ok) {
      return;
    }
    _dirty = false;
    _store.updateFilter(widget.filter, (x) => x.query = q);
  }

  void _changed(String v) {
    _dirty = true;
    final r = parseFilter(v.trim());
    setState(
      () => _error = v.trim().isEmpty
          ? tr('A filter needs a query')
          : (r.ok ? null : r.error),
    );
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: 600), _save);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Follow a query changed elsewhere while nothing typed here is pending.
    if (!_dirty && _ctrl.text != widget.filter.query) {
      _ctrl.text = widget.filter.query;
    }
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: TextField(
        key: const ValueKey('filter-query'),
        controller: _ctrl,
        onChanged: _changed,
        onSubmitted: (_) => _save(),
        style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: Icon(Icons.search, size: 18, color: c.faint),
          hintText: tr('Query, e.g. today & p1'),
          errorText: _error,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }
}

class LabelScreen extends StatelessWidget {
  const LabelScreen({super.key, required this.labelId});
  final String labelId;
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final l = store.label(labelId);
    if (l == null) {
      return EmptyState(
        icon: Icons.label_outline,
        title: tr('Label not found'),
      );
    }
    final tasks = store.openTasks
        .where((t) => t.labelIds.contains(l.id))
        .toList();
    final key = 'label:${l.id}';
    final o = store.viewOptions(key, ViewOptions(sortBy: SortBy.due));
    final groups = withCompleted(
      groupTasks(tasks, o.groupBy, o.sortBy, store),
      o,
      store,
      (t) => t.labelIds.contains(l.id),
    );
    return ListPage(
      title: l.name,
      leading: Icon(Icons.label_outline, color: hex(l.color), size: 26),
      selectable: tasks,
      actions: [
        ViewOptionsButton(
          viewKey: key,
          fallback: const ViewOptions(sortBy: SortBy.due),
        ),
      ],
      quickAdd: QuickAddField(
        hint: tr('Add a task… (@{{label}} is added for you)', {
          'label': l.name,
        }),
        labelId: l.id,
      ),
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.label_outline,
              title: tr('No tasks with this label'),
            )
          : GroupedTaskList(
              groups: groups,
              reorderable: o.sortBy == SortBy.manual,
            ),
    );
  }
}

/// Recently deleted (spec/lists.md L-6), after apps/mobile/src/screens/TrashScreen.tsx.
/// AR-1…4: what was tucked away without deleting: projects, sections, tasks, routines and habits.
/// Each restores to the normal lists.
class ArchiveScreen extends StatelessWidget {
  const ArchiveScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final projects = store.archivedProjects;
    final sections = store.archivedSections
        .where((s) => store.project(s.projectId)?.archivedAt == null)
        .toList();
    final tasks = store.archivedTasks;
    final archivedHabits = store.habits
        .where((h) => h.archivedAt != null)
        .toList();
    final routines = archivedHabits.where((h) => h.isGroup).toList();
    final habits = archivedHabits.where((h) => !h.isGroup).toList();
    String? routineName(String? id) => id == null
        ? null
        : store.habits.where((g) => g.id == id).firstOrNull?.name;

    Widget group(String title, List<Widget> rows) => rows.isEmpty
        ? SizedBox.shrink()
        : Padding(
            padding: EdgeInsets.only(bottom: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Caps(title, color: c.faint),
                ),
                ...rows,
              ],
            ),
          );
    Widget row(
      String title,
      VoidCallback restore, {
      Widget? icon,
      String? subtitle,
    }) => Container(
      margin: EdgeInsets.only(bottom: 6),
      padding: EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14.5),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.faint),
                  ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: restore,
            icon: const Icon(Icons.unarchive_outlined, size: 17),
            label: Text(tr('Restore')),
          ),
        ],
      ),
    );

    final empty =
        projects.isEmpty &&
        sections.isEmpty &&
        tasks.isEmpty &&
        archivedHabits.isEmpty;
    return ListPage(
      title: trc('Archive', 'place'),
      body: empty
          ? EmptyState(
              icon: Icons.archive_outlined,
              title: tr('Nothing archived'),
              message: tr(
                'Archive a task, section or project to tuck it away without deleting it.',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                group(tr('Projects'), [
                  for (final p in projects)
                    row(
                      p.name,
                      () => store.updateProject(p, (x) => x.archivedAt = null),
                      icon: Icon(
                        iconFor(p.icon),
                        size: 17,
                        color: hex(p.color),
                      ),
                    ),
                ]),
                group(tr('Sections'), [
                  for (final s in sections)
                    row(
                      s.name,
                      () => store.setSectionArchived(s, false),
                      icon: Icon(
                        Icons.view_agenda_outlined,
                        size: 17,
                        color: c.muted,
                      ),
                      subtitle: store.project(s.projectId)?.name,
                    ),
                ]),
                group(tr('Tasks'), [
                  for (final t in tasks)
                    row(
                      t.title,
                      () => store.setTaskArchived(t, false),
                      subtitle: store.breadcrumb(t),
                    ),
                ]),
                group(tr('Routines'), [
                  for (final h in routines)
                    row(
                      h.name,
                      () => store.archiveHabit(h, false),
                      icon: Icon(
                        iconFor(h.icon),
                        size: 17,
                        color: hex(h.color),
                      ),
                    ),
                ]),
                group(tr('Habits'), [
                  for (final h in habits)
                    row(
                      h.name,
                      () => store.archiveHabit(h, false),
                      icon: Icon(
                        iconFor(h.icon),
                        size: 17,
                        color: hex(h.color),
                      ),
                      subtitle: routineName(h.parentId),
                    ),
                ]),
              ],
            ),
    );
  }
}

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  static String _kind(TrashKind k) => switch (k) {
    TrashKind.task => tr('Task'),
    TrashKind.project => tr('Project'),
    TrashKind.folder => tr('Folder'),
    TrashKind.section => tr('Section'),
    TrashKind.label => tr('Label'),
    TrashKind.filter => tr('Filter'),
    TrashKind.habit => tr('Habit'),
  };

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    // L-6: the top of each deletion; what went with it comes back with it.
    final trash = store.trashItems;
    final mine = trash.where((i) => store.canEditTrashed(i.kind, i.id)).toSet();
    // N-15: with large text on a phone the buttons go under the name.
    final actionsBelow =
        isPhone(context) && MediaQuery.textScalerOf(context).scale(1) > 1.3;
    List<Widget> actions(TrashItem item) => [
      if (mine.contains(item)) ...[
        TextButton(
          onPressed: () => store.restoreItem(item.kind, item.id),
          child: Text(tr('Restore')),
        ),
        IconBtn(
          icon: Icons.delete_forever_outlined,
          tooltip: tr('Delete permanently'),
          color: c.danger,
          onTap: () => store.purgeItem(item.kind, item.id),
        ),
      ],
    ];
    return ListPage(
      title: tr('Recently deleted'),
      actions: [
        if (mine.isNotEmpty)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: c.danger),
            onPressed: () async {
              if (await confirm(
                context,
                title: tr('Empty trash?'),
                message: trn(
                  'Permanently delete {{count}} item in trash? This action cannot be undone.',
                  'Permanently delete all {{count}} items in trash? This action cannot be undone.',
                  mine.length,
                ),
                action: tr('Delete all'),
              )) {
                store.emptyTrash();
              }
            },
            child: Text(tr('Empty trash')),
          ),
      ],
      body: trash.isEmpty
          ? EmptyState(
              icon: Icons.delete_outline,
              title: tr('Recently deleted is empty'),
              message: tr(
                'Deleted items stay here for 30 days so you can restore them, then they are removed for good.',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in trash)
                  Container(
                    key: ValueKey('trash-${item.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: c.divider)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 19, color: c.faint),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: TextStyle(fontSize: 15, color: c.muted),
                              ),
                              Text(
                                [
                                  _kind(item.kind),
                                  tr('Deleted {{date}}', {
                                    'date': formatDueRelative(
                                      item.deletedAt,
                                      store.now,
                                    ),
                                  }),
                                  trn(
                                    '{{count}} day left',
                                    '{{count}} days left',
                                    store.trashDaysLeft(item.deletedAt),
                                  ),
                                  if (item.kind == TrashKind.task)
                                    store.breadcrumb(store.task(item.id)!),
                                ].join(' · '),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: c.faint,
                                ),
                              ),
                              if (actionsBelow) Wrap(children: actions(item)),
                            ],
                          ),
                        ),
                        if (!actionsBelow) ...actions(item),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
