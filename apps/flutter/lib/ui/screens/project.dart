import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/grouping.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../selection.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/quick_add_field.dart';
import '../widgets/task_row.dart';
import 'lists.dart';
import 'sharing.dart' show showShareDialog;
import '../icons.dart';
import '../widgets/selection_toolbar.dart' show showBulkMenu;
import '../widgets/hold_drag.dart';
import '../widgets/sheet.dart';
import '../../core/project_tree.dart';
import '../../core/strings.dart';

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.projectId});
  final String projectId;
  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  final _collapsed = <String>{};

  /// SH-8: local-only List/Board view override for commenters who cannot edit the project.
  ProjectView? _localView;

  /// B-4: remembered per project.
  bool get _showCompleted =>
      context.readStore.prefs.projectShowDone[widget.projectId] ?? false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final p = store.project(widget.projectId);
    if (p == null) {
      return EmptyState(icon: Icons.tag, title: tr('Project not found'));
    }
    final editable = store.canEdit(p.id);
    final view = editable ? p.view : (_localView ?? p.view);
    void setView(ProjectView v) {
      if (editable) {
        store.updateProject(p, (x) => x.view = v);
      } else {
        setState(() => _localView = v);
      }
    }

    final key = 'project:${p.id}';
    final o = store.viewOptions(key);
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 700;
    // P-H-1: below 640 px only List/Board stays in the header; the rest folds into ⋯ (icons only
    // for List/Board below 400 px).
    final compact = width < 640;

    // Select and the j/k cursor walk the project's open top-level tasks (L-S-*, N-5).
    final sel = SelectionScope.of(context);
    final open = store.liveTasks
        .where(
          (t) => t.projectId == p.id && !t.isCompleted && t.parentId == null,
        )
        .toList();

    Future<void> act(String v) async {
      switch (v) {
        case 'select':
          sel?.start();
        case 'favorite':
          store.toggleFavoriteProject(p);
        case 'options':
          await showViewOptionsSheet(context, key, allowGroup: false);
        case 'section':
          if (!editable) return;
          final name = await promptText(
            context,
            title: tr('New section'),
            hint: tr('Section name'),
            action: tr('Add'),
          );
          if (name != null && name.isNotEmpty) {
            store.addSection(p.id, name);
          }
        case 'edit':
          if (!editable) return;
          await editProjectDialog(context, projectId: p.id);
        case 'share':
          await showShareDialog(context, p);
        case 'move':
          if (!editable) return;
          await moveToFolder(context, p);
        case 'duplicate':
          final copy = store.duplicateProject(p);
          if (context.mounted) {
            Nav.of(context).go(Destination(DestKind.project, copy.id));
            toast(context, tr('Duplicated as “{{name}}”', {'name': copy.name}));
          }
        case 'activity':
          Nav.of(context).go(Destination(DestKind.activity, p.id));
        case 'completed':
          final on = !_showCompleted;
          store.setPrefs(
            (x) => x.projectShowDone = {
              ...x.projectShowDone,
              widget.projectId: on,
            },
          );
        case 'archive':
          if (!editable) return;
          store.updateProject(p, (x) => x.archivedAt = store.now);
          if (context.mounted) {
            Nav.of(context).go(const Destination(DestKind.projects));
          }
        case 'delete':
          if (!editable) return;
          if (await confirm(
            context,
            title: tr('Delete project?'),
            message: tr('“{{name}}” and all its tasks will be deleted.', {
              'name': p.name,
            }),
          )) {
            store.deleteProject(p);
            if (context.mounted) {
              Nav.of(context).go(const Destination(DestKind.inbox));
            }
          }
      }
    }

    // P-H-1: the ⋯ actions; at compact widths a bottom action sheet.
    final menu = <(String, IconData, String, Color?)>[
      if (compact) ...[
        (
          'favorite',
          store.isFavoriteProject(p) ? Icons.star : Icons.star_border,
          store.isFavoriteProject(p)
              ? tr('Remove from favourites')
              : tr('Add to favourites'),
          null,
        ),
        if (sel != null && open.isNotEmpty && !sel.active)
          ('select', Icons.checklist, tr('Select'), null),
        if (view == ProjectView.list)
          ('options', Icons.tune, tr('Group & sort…'), null),
        ('-', Icons.remove, '', null),
      ],
      if (editable) ...[
        ('section', Icons.segment, tr('Add section'), null),
        ('edit', Icons.edit_outlined, tr('Edit project'), null),
      ],
      (
        'share',
        Icons.group_outlined,
        store.isShared(p.id) ? tr('Members') : tr('Share'),
        null,
      ),
      ('duplicate', Icons.copy_all_outlined, tr('Duplicate'), null),
      if (editable)
        ('move', Icons.drive_file_move_outline, tr('Move to folder…'), null),
      (
        'completed',
        Icons.check_circle_outline,
        _showCompleted ? tr('Hide completed') : tr('Show completed'),
        null,
      ),
      ('activity', Icons.history, tr('Activity'), null),
      if (editable) ...[
        ('-', Icons.remove, '', null),
        ('archive', Icons.archive_outlined, tr('Archive'), null),
        ('delete', Icons.delete_outline, tr('Delete'), c.danger),
      ],
    ];

    final header = PageHeader(
      title: p.name,
      leading: Icon(iconFor(p.icon), color: hex(p.color), size: 28),
      actions: [
        if (!compact && sel != null && open.isNotEmpty && !sel.active)
          TextButton.icon(
            onPressed: () => sel.start(),
            icon: const Icon(Icons.checklist, size: 19),
            label: Text(tr('Select')),
            style: TextButton.styleFrom(foregroundColor: c.muted),
          ),
        if (!compact)
          IconBtn(
            icon: store.isFavoriteProject(p) ? Icons.star : Icons.star_border,
            color: store.isFavoriteProject(p) ? const Color(0xFFF59E0B) : null,
            tooltip: store.isFavoriteProject(p)
                ? tr('Remove from favourites')
                : tr('Add to favourites'),
            onTap: () => store.toggleFavoriteProject(p),
          ),
        if (!compact && view == ProjectView.list)
          ViewOptionsButton(
            viewKey: key,
            allowGroup: false,
            allowCompleted: false,
          ),
        if (compact)
          Segmented<ProjectView>(
            value: view,
            options: width < 400
                ? const [(ProjectView.list, '☰'), (ProjectView.board, '▥')]
                : [
                    (ProjectView.list, tr('List')),
                    (ProjectView.board, tr('Board')),
                  ],
            names: {
              ProjectView.list: tr('List'),
              ProjectView.board: tr('Board'),
            },
            onChanged: setView,
          ),
        if (compact)
          IconBtn(
            key: const ValueKey('project-actions'),
            icon: Icons.more_horiz,
            tooltip: tr('Project actions'),
            onTap: () async {
              final groups = <SheetActionGroup<String>>[];
              var cur = <SheetAction<String>>[];
              for (final (v, icon, label, color) in menu) {
                if (v == '-') {
                  if (cur.isNotEmpty) {
                    groups.add(SheetActionGroup(actions: cur));
                    cur = <SheetAction<String>>[];
                  }
                } else {
                  cur.add(
                    SheetAction(
                      v,
                      icon,
                      label,
                      color: color,
                      danger: color == c.danger,
                    ),
                  );
                }
              }
              if (cur.isNotEmpty) {
                groups.add(SheetActionGroup(actions: cur));
              }
              final v = await showActionSheet<String>(
                context,
                key: const ValueKey('project-action-sheet'),
                title: p.name,
                groups: groups,
              );
              if (v != null && context.mounted) await act(v);
            },
          )
        else
          MenuBtn<String>(
            key: const ValueKey('project-actions'),
            tooltip: tr('Project actions'),
            icon: Icons.more_horiz,
            onSelected: act,
            itemBuilder: (_) => [
              for (final (v, _, label, color) in menu)
                if (v == '-')
                  const PopupMenuDivider()
                else
                  PopupMenuItem(
                    value: v,
                    child: Text(label, style: TextStyle(color: color)),
                  ),
            ],
          ),
        if (!compact) const SizedBox(width: 8),
        if (compact)
          const SizedBox.shrink()
        else if (!narrow)
          Segmented<ProjectView>(
            value: view,
            options: [
              (ProjectView.list, tr('List')),
              (ProjectView.board, tr('Board')),
            ],
            onChanged: setView,
          )
        else
          IconBtn(
            icon: view == ProjectView.list
                ? Icons.view_kanban_outlined
                : Icons.view_list_outlined,
            tooltip: view == ProjectView.list ? tr('Board') : tr('List'),
            onTap: () => setView(
              view == ProjectView.list ? ProjectView.board : ProjectView.list,
            ),
          ),
      ],
    );

    final sections = store.sectionsOf(p.id);
    bool visible(Task t) =>
        t.projectId == p.id &&
        t.parentId == null &&
        (view == ProjectView.board
            ? !t.isCompleted
            : _showCompleted || !t.isCompleted);
    List<Task> tasksIn(String? sectionId) => sortTasks(
      store.liveTasks.where((t) => visible(t) && t.sectionId == sectionId),
      o.sortBy,
    );
    // L-S-8: a section's open tasks, with their open subtasks, as a section mark selects them.
    List<String> idsIn(String sid) {
      final out = <String>[];
      void walk(Task t) {
        out.add(t.id);
        store.subtasks(t.id).where((s) => !s.isCompleted).forEach(walk);
      }

      tasksIn(sid).where((t) => !t.isCompleted).forEach(walk);
      return out;
    }

    // Select all, j/k and paint selection follow the rows as shown, open subtasks included.
    if (sel != null) {
      final order = <String>[];
      void walk(Task t) {
        order.add(t.id);
        for (final s in store.subtasks(t.id).where((s) => !s.isCompleted)) {
          walk(s);
        }
      }

      for (final sid in [
        null,
        for (final s in sections)
          if (!_collapsed.contains(s.id)) s.id,
      ]) {
        tasksIn(sid).where((t) => !t.isCompleted).forEach(walk);
      }
      sel.visible = order;
    }

    final listView = ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 80),
      children: [
        for (final row in <Widget>[
          // P-8: an empty project says so above its Add task.
          if (sections.isEmpty && tasksIn(null).isEmpty)
            InlineHint(
              key: const ValueKey('project-empty'),
              tr('No tasks here — enjoy the calm.'),
              icon: Icons.spa_outlined,
            ),
          for (final t in tasksIn(null)) TaskTile(key: ValueKey(t.id), task: t),
          if (editable && (sections.isEmpty || tasksIn(null).isNotEmpty))
            _SectionDropTarget(
              // QA-3: keyed, so an open field stays open as tasks are added above it.
              key: const ValueKey('add/'),
              projectId: p.id,
              sectionId: null,
              child: InlineAddTask(projectId: p.id),
            ),
          for (final s in sections) ...[
            _SectionDropTarget(
              key: ValueKey('section/${s.id}'),
              projectId: p.id,
              sectionId: s.id,
              before: tasksIn(s.id).firstOrNull,
              child: GroupHeader(
                title: s.name,
                count: tasksIn(s.id).length,
                collapsed: _collapsed.contains(s.id),
                onToggle: () => setState(
                  () => _collapsed.contains(s.id)
                      ? _collapsed.remove(s.id)
                      : _collapsed.add(s.id),
                ),
                actions: editable ? _sectionActions(context, s) : const [],
                leading: SectionSelectMark(
                  sectionId: s.id,
                  taskIds: idsIn(s.id),
                ),
              ),
            ),
            if (!_collapsed.contains(s.id)) ...[
              for (final t in tasksIn(s.id))
                TaskTile(key: ValueKey(t.id), task: t),
              if (editable)
                _SectionDropTarget(
                  key: ValueKey('add/${s.id}'),
                  projectId: p.id,
                  sectionId: s.id,
                  child: InlineAddTask(projectId: p.id, sectionId: s.id),
                ),
            ],
          ],
          if (editable) ...[
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: Icon(Icons.add, size: 18, color: c.muted),
                label: Text(
                  tr('Add section'),
                  style: TextStyle(color: c.muted, fontSize: 15),
                ),
                onPressed: () async {
                  final name = await promptText(
                    context,
                    title: tr('New section'),
                    hint: tr('Section name'),
                    action: tr('Add'),
                  );
                  if (name != null && name.isNotEmpty) {
                    store.addSection(p.id, name);
                  }
                },
              ),
            ),
          ],
        ])
          ContentRow(key: row.key, child: row),
      ],
    );

    return Column(
      children: [
        header,
        Expanded(
          child: view == ProjectView.board
              ? _Board(
                  project: p,
                  sections: sections,
                  tasksIn: tasksIn,
                  done: _showCompleted
                      ? (store.liveTasks
                            .where(
                              (t) =>
                                  t.projectId == p.id &&
                                  t.parentId == null &&
                                  t.isCompleted,
                            )
                            .toList()
                          ..sort(
                            (a, b) => (b.completedAt ?? 0).compareTo(
                              a.completedAt ?? 0,
                            ),
                          ))
                      : null,
                )
              : editable
              // PERF-1: rows are built as they scroll into view.
              ? TaskDragScope(child: listView)
              : listView,
        ),
      ],
    );
  }
}

/// Drop onto a section header (lands first) or its "Add task" row (lands last).
class _SectionDropTarget extends StatelessWidget {
  const _SectionDropTarget({
    super.key,
    required this.projectId,
    required this.sectionId,
    required this.child,
    this.before,
  });
  final String projectId;
  final String? sectionId;
  final Task? before;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    if (!store.canEdit(projectId)) return child;
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) =>
          d.data.id != before?.id && store.canEdit(d.data.projectId),
      onAcceptWithDetails: (d) =>
          store.moveToSection(d.data, projectId, sectionId, before: before),
      builder: (context, cand, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (before == null) _DropLine(active: cand.isNotEmpty),
          child,
          if (before != null) _DropLine(active: cand.isNotEmpty),
        ],
      ),
    );
  }
}

class _DropLine extends StatelessWidget {
  const _DropLine({required this.active});
  final bool active;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    height: active ? 3 : 0,
    margin: EdgeInsets.symmetric(vertical: active ? 3 : 0),
    decoration: BoxDecoration(
      color: context.c.accent,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

List<Widget> _sectionActions(BuildContext context, Section s) {
  final store = context.readStore;
  Future<void> runSectionAction(String v) async {
    switch (v) {
      // L-S-8: select mode with this section and its open tasks selected.
      case 'select':
        final sel = SelectionScope.of(context);
        if (sel != null && !sel.containsSection(s.id)) {
          final ids = <String>[];
          void walk(Task t) {
            ids.add(t.id);
            store.subtasks(t.id).where((x) => !x.isCompleted).forEach(walk);
          }

          store.liveTasks
              .where(
                (t) =>
                    t.sectionId == s.id && t.parentId == null && !t.isCompleted,
              )
              .forEach(walk);
          sel.toggleSection(s.id, ids);
        }
      case 'up':
        store.shiftSection(s, -1);
      case 'down':
        store.shiftSection(s, 1);
      case 'duplicate':
        store.duplicateSection(s);
      case 'move':
        final target = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(tr('Move “{{name}}” to', {'name': s.name})),
            children: [
              for (final p in store.activeProjects.where(
                (p) => p.id != s.projectId,
              ))
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, p.id),
                  child: Row(
                    children: [
                      Icon(iconFor(p.icon), color: hex(p.color), size: 18),
                      const SizedBox(width: 10),
                      Text(p.name),
                    ],
                  ),
                ),
            ],
          ),
        );
        if (target != null && context.mounted) {
          store.moveSection(s, target);
          toast(
            context,
            tr('Moved “{{name}}” to {{project}}', {
              'name': s.name,
              'project': store.project(target)?.name ?? '',
            }),
          );
        }
      case 'archive':
        store.setSectionArchived(s, true);
        if (context.mounted) {
          toast(
            context,
            tr('Archived “{{name}}”', {'name': s.name}),
            action: tr('Undo'),
            onAction: () => store.setSectionArchived(s, false),
          );
        }
      case 'delete':
        if (await confirm(
          context,
          title: tr('Delete section?'),
          message: tr('“{{name}}” and its tasks will be deleted.', {
            'name': s.name,
          }),
        )) {
          store.deleteSection(s);
        }
    }
  }

  return [
    IconBtn(
      icon: Icons.edit_outlined,
      size: 17,
      tooltip: tr('Rename section'),
      onTap: () async {
        final name = await promptText(
          context,
          title: tr('Rename section'),
          initial: s.name,
        );
        if (name != null && name.isNotEmpty) store.renameSection(s, name);
      },
    ),
    if (isPhone(context))
      IconBtn(
        icon: Icons.more_vert,
        size: 18,
        tooltip: tr('Section actions'),
        onTap: () async {
          final list = store.sectionsOf(s.projectId);
          final v = await showActionSheet<String>(
            context,
            key: const ValueKey('section-action-sheet'),
            title: s.name,
            groups: [
              SheetActionGroup(
                actions: [SheetAction('select', Icons.checklist, tr('Select'))],
              ),
              SheetActionGroup(
                title: tr('Organize'),
                actions: [
                  if (list.first != s)
                    SheetAction('up', Icons.arrow_upward, tr('Move up')),
                  if (list.last != s)
                    SheetAction('down', Icons.arrow_downward, tr('Move down')),
                  SheetAction(
                    'move',
                    Icons.drive_file_move_outline,
                    tr('Move to project…'),
                  ),
                  SheetAction(
                    'duplicate',
                    Icons.copy_all_outlined,
                    tr('Duplicate'),
                  ),
                ],
              ),
              SheetActionGroup(
                actions: [
                  SheetAction(
                    'archive',
                    Icons.archive_outlined,
                    tr('Archive section'),
                  ),
                  SheetAction(
                    'delete',
                    Icons.delete_outline,
                    tr('Delete section'),
                    danger: true,
                  ),
                ],
              ),
            ],
          );
          if (v != null && context.mounted) await runSectionAction(v);
        },
      )
    else
      MenuBtn<String>(
        tooltip: tr('Section actions'),
        icon: Icons.more_vert,
        size: 18,
        onSelected: runSectionAction,
        itemBuilder: (_) {
          final list = store.sectionsOf(s.projectId);
          return [
            PopupMenuItem(value: 'select', child: Text(tr('Select'))),
            if (list.first != s)
              PopupMenuItem(value: 'up', child: Text(tr('Move up'))),
            if (list.last != s)
              PopupMenuItem(value: 'down', child: Text(tr('Move down'))),
            PopupMenuItem(value: 'move', child: Text(tr('Move to project…'))),
            PopupMenuItem(value: 'duplicate', child: Text(tr('Duplicate'))),
            PopupMenuItem(value: 'archive', child: Text(tr('Archive section'))),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'delete',
              child: Text(
                tr('Delete section'),
                style: TextStyle(color: context.c.danger),
              ),
            ),
          ];
        },
      ),
  ];
}

// ─── Board ──────────────────────────────────────────────────────────────────

class _Board extends StatefulWidget {
  const _Board({
    required this.project,
    required this.sections,
    required this.tasksIn,
    this.done,
  });
  final Project project;

  /// B-4: the Done column's tasks, newest first; null hides it.
  final List<Task>? done;
  final List<Section> sections;
  final List<Task> Function(String?) tasksIn;
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final editable = store.canEdit(widget.project.id);
    final unsectioned = widget.tasksIn(null);
    final columns = <(Section?, List<Task>)>[
      if (unsectioned.isNotEmpty || widget.sections.isEmpty)
        (null, unsectioned),
      for (final s in widget.sections) (s, widget.tasksIn(s.id)),
    ];
    return LayoutBuilder(
      builder: (context, box) => Scrollbar(
        controller: _scroll,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: SizedBox(
            height: box.maxHeight - 8,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (s, tasks) in columns)
                  _BoardColumn(
                    project: widget.project,
                    section: s,
                    tasks: tasks,
                  ),
                if (widget.done != null)
                  _BoardColumn(
                    project: widget.project,
                    section: null,
                    tasks: widget.done!,
                    done: true,
                  ),
                if (editable)
                  SizedBox(
                    width: 280,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: DashedAddButton(
                          label: tr('Add section'),
                          onTap: () async {
                            final name = await promptText(
                              context,
                              title: tr('New section'),
                              hint: tr('Section name'),
                              action: tr('Add'),
                            );
                            if (name != null && name.isNotEmpty) {
                              store.addSection(widget.project.id, name);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardColumn extends StatelessWidget {
  const _BoardColumn({
    required this.project,
    required this.section,
    required this.tasks,
    this.done = false,
  });
  final Project project;
  final Section? section;
  final List<Task> tasks;

  /// B-4: the Done column: completed cards, no drops, no add.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final editable = store.canEdit(project.id);
    final c = context.c;
    return Container(
      width: 310,
      margin: const EdgeInsets.only(right: 18),
      // B-5: a section column takes a dragged column header and moves that section here.
      child: DragTarget<Section>(
        onWillAcceptWithDetails: (d) =>
            editable && section != null && d.data.id != section!.id,
        onAcceptWithDetails: (d) => store.reorderSection(
          d.data,
          store.sectionsOf(project.id).indexOf(section!),
        ),
        builder: (context, colCandidates, _) => DragTarget<Task>(
          onWillAcceptWithDetails: (d) =>
              editable && !done && store.canEdit(d.data.projectId),
          onAcceptWithDetails: (d) =>
              store.moveToSection(d.data, project.id, section?.id),
          builder: (context, candidates, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: candidates.isNotEmpty
                  ? c.accentSoft.withValues(alpha: 0.6)
                  : c.accentSoft.withValues(alpha: 0),
              border: colCandidates.isNotEmpty
                  ? Border(left: BorderSide(color: c.accent, width: 3))
                  : null,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 0, 12),
                  child: Row(
                    children: [
                      // L-S-8: the column's section, with its open cards.
                      if (section != null && !done)
                        SectionSelectMark(
                          sectionId: section!.id,
                          taskIds: [
                            for (final t in tasks)
                              if (!t.isCompleted) t.id,
                          ],
                        ),
                      Expanded(
                        child: _ColumnHandle(
                          section: section,
                          child: Text(
                            '${(done ? tr('Done') : section?.name ?? tr('No section')).toUpperCase()} (${tasks.length})',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              fontSize: 13.5,
                              color: c.text.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      ),
                      if (section != null && editable)
                        ..._sectionActions(context, section!),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    // B-8: room for the + button on phones, as a list has.
                    padding: EdgeInsets.only(
                      bottom: isPhone(context) ? 96 : 24,
                    ),
                    children: [
                      for (final t in tasks)
                        DragTarget<Task>(
                          onWillAcceptWithDetails: (d) =>
                              editable &&
                              !done &&
                              d.data.id != t.id &&
                              store.canEdit(d.data.projectId),
                          onAcceptWithDetails: (d) => store.moveToSection(
                            d.data,
                            project.id,
                            section?.id,
                            before: t,
                          ),
                          builder: (context, cand, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                height: cand.isNotEmpty ? 4 : 0,
                                margin: EdgeInsets.only(
                                  bottom: cand.isNotEmpty ? 8 : 0,
                                ),
                                decoration: BoxDecoration(
                                  color: c.accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              _DraggableCard(task: t),
                            ],
                          ),
                        ),
                      if (!done && editable) ...[
                        Divider(color: c.border, height: 24),
                        InlineAddTask(
                          projectId: project.id,
                          sectionId: section?.id,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// B-5: a section column's title drags the column to a new place.
class _ColumnHandle extends StatelessWidget {
  const _ColumnHandle({required this.section, required this.child});
  final Section? section;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (section == null || !context.store.canEdit(section!.projectId)) {
      return child;
    }
    final c = context.c;
    return Draggable<Section>(
      data: section,
      feedback: Material(
        color: c.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(section!.name),
        ),
      ),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: child),
    );
  }
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({required this.task});
  final Task task;
  @override
  Widget build(BuildContext context) {
    final selecting = SelectionScope.of(context)?.active ?? false;
    final editable = context.store.canEdit(task.projectId);
    final phone = isPhone(context);
    final card = BoardCard(
      task: task,
      handledByTwoStageDrag: phone && editable && !selecting,
    );
    if (!editable || selecting) {
      return Padding(padding: const EdgeInsets.only(bottom: 12), child: card);
    }
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 300,
        child: Transform.rotate(
          angle: 0.02,
          child: BoardCard(task: task, elevated: true),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: phone
          // N-8c, P-4: on phones, two-stage hold arms softly; move drags, hold still opens menu.
          ? HoldToDragOrMenu<Task>(
              data: task,
              borderRadius: BorderRadius.circular(14),
              onHoldMenu: (at) => showTaskMenu(context, task, at),
              feedback: feedback,
              childWhenDragging: Opacity(opacity: 0.35, child: card),
              child: card,
            )
          : Draggable<Task>(
              data: task,
              feedback: feedback,
              childWhenDragging: Opacity(opacity: 0.35, child: card),
              child: card,
            ),
    );
  }
}

class BoardCard extends StatefulWidget {
  const BoardCard({
    super.key,
    required this.task,
    this.elevated = false,
    this.handledByTwoStageDrag = false,
  });
  final Task task;
  final bool elevated;
  final bool handledByTwoStageDrag;
  @override
  State<BoardCard> createState() => _BoardCardState();
}

class _BoardCardState extends State<BoardCard> {
  bool _showSubs = true;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final t = widget.task;
    final subs = store.subtasks(t.id);
    final labels = [for (final id in t.labelIds) ?store.label(id)];
    final overdue = store.isOverdue(t);
    final hasMeta =
        t.priority < 4 ||
        t.dueAt != null ||
        labels.isNotEmpty ||
        subs.isNotEmpty ||
        t.recurrence != null;
    // B-6: in select mode a tap selects, and a right-click opens the bulk menu.
    final sel = SelectionScope.of(context);
    final selecting = sel?.active ?? false;
    final selected = sel?.contains(t.id) ?? false;

    return Hover(
      cursor: SystemMouseCursors.click,
      builder: (context, h) => GestureDetector(
        onTap: () =>
            selecting ? sel!.toggle(t.id) : Nav.of(context).openTask(t),
        onSecondaryTapDown: (d) => selecting
            ? showBulkMenu(context, sel!, t, d.globalPosition)
            : showTaskMenu(context, t, d.globalPosition),
        // N-8c: non-draggable cards (and select mode) open their menu immediately while held.
        onLongPressStart: selecting
            ? (d) => showBulkMenu(context, sel!, t, d.globalPosition)
            : widget.handledByTwoStageDrag
            ? null
            : (d) => showTaskMenu(context, t, d.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? c.accent
                  : (h ? c.faint.withValues(alpha: 0.6) : c.border),
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              if (widget.elevated || h)
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: widget.elevated ? 0.18 : 0.05,
                  ),
                  blurRadius: widget.elevated ? 24 : 8,
                  offset: const Offset(0, 4),
                ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: isPhone(context)
                    ? EdgeInsets.zero
                    : const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isPhone(context))
                      TaskCheckbox(
                        task: t,
                        hitPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      )
                    else ...[
                      TaskCheckbox(task: t),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Padding(
                        padding: isPhone(context)
                            ? const EdgeInsets.fromLTRB(0, 14, 14, 12)
                            : EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.35,
                                color: t.isCompleted ? c.faint : c.text,
                                decoration: t.isCompleted
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            if (t.notes.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  t.notes,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.faint,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hasMeta) ...[
                Divider(height: 1, indent: 12, endIndent: 12, color: c.divider),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (t.priority < 4)
                        Icon(
                          Icons.outlined_flag,
                          size: 18,
                          color: priorityColors[t.priority],
                        ),
                      if (t.dueAt != null)
                        Pill(
                          color: overdue
                              ? c.danger.withValues(alpha: 0.1)
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 13,
                                color: overdue ? c.danger : c.faint,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                formatDue(t.dueAt!),
                                style: TextStyle(
                                  color: overdue ? c.danger : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (final l in labels)
                        LabelPill(name: l.name, color: hex(l.color)),
                      if (t.recurrence != null)
                        Tooltip(
                          message: formatRule(t.recurrence!) ?? '',
                          child: Icon(Icons.repeat, size: 16, color: c.faint),
                        ),
                      if (subs.isNotEmpty)
                        Pill(
                          onTap: () => setState(() => _showSubs = !_showSubs),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check, size: 13, color: c.faint),
                              const SizedBox(width: 4),
                              Text(
                                '${subs.where((s) => s.isCompleted).length}/${subs.length}',
                              ),
                              Icon(
                                _showSubs
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                                size: 15,
                                color: c.faint,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (subs.isNotEmpty && _showSubs)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      isPhone(context) ? 0 : 12,
                      0,
                      12,
                      10,
                    ),
                    child: Column(
                      children: [
                        for (final s in subs)
                          GestureDetector(
                            onTap: () => Nav.of(context).openTask(s),
                            child: Padding(
                              padding: isPhone(context)
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  if (isPhone(context))
                                    TaskCheckbox(
                                      task: s,
                                      size: 20,
                                      hitPadding: const EdgeInsets.fromLTRB(
                                        12,
                                        12,
                                        12,
                                        12,
                                      ),
                                    )
                                  else ...[
                                    TaskCheckbox(task: s, size: 20),
                                    const SizedBox(width: 10),
                                  ],
                                  Expanded(
                                    child: Padding(
                                      padding: isPhone(context)
                                          ? const EdgeInsets.symmetric(
                                              vertical: 10,
                                            )
                                          : EdgeInsets.zero,
                                      child: Text(
                                        s.title,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: s.isCompleted
                                              ? c.faint
                                              : c.text.withValues(alpha: 0.85),
                                          decoration: s.isCompleted
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// All projects, with counts, for the "Projects" destination.
class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final archived = store.projects.where((p) => p.archivedAt != null).toList();
    // PF-2: a folder row toggles its subtree; its ⋯ holds its actions.
    Widget folderRow(FlatProjectRow r) {
      final f = r.project;
      final open = !store.prefs.folderCollapsed.containsKey(f.id);
      return Hover(
        cursor: SystemMouseCursors.click,
        builder: (_, h) => GestureDetector(
          key: ValueKey('folder-${f.id}'),
          onTap: () => store.toggleFolder(f),
          child: Container(
            padding: EdgeInsets.fromLTRB(12 + 22.0 * r.depth, 8, 4, 8),
            decoration: BoxDecoration(
              color: h ? c.hover : null,
              border: Border(bottom: BorderSide(color: c.divider)),
            ),
            child: Row(
              children: [
                Icon(
                  open
                      ? Icons.folder_open_outlined
                      : iconFor(f.icon, fallback: Icons.folder_outlined),
                  color: hex(f.color),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  trn('{{count}} item', '{{count}} items', r.childCount),
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  color: c.faint,
                ),
                if (isPhone(context))
                  IconBtn(
                    key: ValueKey('folder-menu-${f.id}'),
                    tooltip: tr('Folder actions'),
                    icon: Icons.more_horiz,
                    onTap: () async {
                      final items = folderActions(context, f);
                      final i = await showActionSheet<int>(
                        context,
                        key: const ValueKey('folder-action-sheet'),
                        title: f.name,
                        groups: [
                          SheetActionGroup(
                            actions: [
                              for (final (idx, (icon, label, _, _))
                                  in items.indexed)
                                if (idx < 4) SheetAction(idx, icon, label),
                            ],
                          ),
                          SheetActionGroup(
                            actions: [
                              for (final (idx, (icon, label, _, danger))
                                  in items.indexed)
                                if (idx >= 4)
                                  SheetAction(idx, icon, label, danger: danger),
                            ],
                          ),
                        ],
                      );
                      if (i != null) items[i].$3();
                    },
                  )
                else
                  MenuBtn<int>(
                    key: ValueKey('folder-menu-${f.id}'),
                    tooltip: tr('Folder actions'),
                    icon: Icons.more_horiz,
                    itemBuilder: (ctx) => [
                      for (final (i, (icon, label, _, danger)) in folderActions(
                        context,
                        f,
                      ).indexed)
                        PopupMenuItem(
                          value: i,
                          child: Row(
                            children: [
                              Icon(
                                icon,
                                size: 18,
                                color: danger ? c.danger : c.muted,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                label,
                                style: TextStyle(
                                  color: danger ? c.danger : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onSelected: (i) => folderActions(context, f)[i].$3(),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    Widget row(Project p, {bool archived = false, int depth = 0}) {
      final open = store.liveTasks
          .where(
            (t) => t.projectId == p.id && !t.isCompleted && t.parentId == null,
          )
          .length;
      final overdue = store.liveTasks
          .where((t) => t.projectId == p.id && store.isOverdue(t))
          .length;
      return Hover(
        cursor: SystemMouseCursors.click,
        builder: (_, h) => GestureDetector(
          onTap: archived
              ? null
              : () => Nav.of(context).go(Destination(DestKind.project, p.id)),
          child: Container(
            padding: EdgeInsets.fromLTRB(12 + 22.0 * depth, 14, 12, 14),
            decoration: BoxDecoration(
              color: h ? c.hover : null,
              border: Border(bottom: BorderSide(color: c.divider)),
            ),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Icon(
                    iconFor(
                      p.icon,
                      fallback: p.isFolder ? Icons.folder_outlined : Icons.tag,
                    ),
                    color: hex(p.color).withValues(alpha: archived ? 0.5 : 1),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: archived ? c.faint : c.text,
                      ),
                    ),
                  ),
                  if (store.isFavoriteProject(p))
                    const Padding(
                      padding: EdgeInsets.only(right: 10),
                      child: Icon(
                        Icons.star,
                        size: 16,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  // The counts take what they need, up to half the row (large text); the name the rest.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (overdue > 0) ...[
                              TextSpan(
                                text: tr('{{count}} overdue', {
                                  'count': overdue,
                                }),
                                style: TextStyle(color: c.danger),
                              ),
                              const TextSpan(text: '  ·  '),
                            ],
                            TextSpan(
                              text: tr('{{count}} open', {'count': open}),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                  ),
                  if (archived && store.canEdit(p.id)) ...[
                    TextButton(
                      onPressed: () =>
                          store.updateProject(p, (x) => x.archivedAt = null),
                      child: Text(tr('Unarchive')),
                    ),
                    // P-6: an archived project can go for good, as an open one can from its menu.
                    IconBtn(
                      icon: Icons.delete_outline,
                      tooltip: tr('Delete'),
                      color: c.danger,
                      onTap: () async {
                        if (await confirm(
                          context,
                          title: tr('Delete project?'),
                          message: tr(
                            '“{{name}}” and all its tasks will be deleted.',
                            {'name': p.name},
                          ),
                        )) {
                          store.deleteProject(p);
                        }
                      },
                    ),
                  ] else
                    Icon(Icons.chevron_right, color: c.faint),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ListPage(
      title: tr('Projects'),
      actions: [
        OutlinedButton.icon(
          key: const ValueKey('new-folder'),
          onPressed: () => editProjectDialog(context, folder: true),
          icon: const Icon(Icons.create_new_folder_outlined, size: 18),
          label: Text(tr('New folder')),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => editProjectDialog(context),
          icon: const Icon(Icons.add, size: 18),
          label: Text(tr('New project')),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          for (final r in store.projectRows())
            if (r.project.isFolder)
              folderRow(r)
            else
              row(r.project, depth: r.depth),
          if (store.projectRows().isEmpty)
            EmptyState(icon: Icons.tag, title: tr('No projects yet')),
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 28),
            Caps(tr('Archived'), color: c.faint),
            const SizedBox(height: 6),
            for (final p in archived) row(p, archived: true),
          ],
          const SizedBox(height: 28),
          Caps(tr('Labels'), color: c.faint),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final l in store.labels)
                Pill(
                  onTap: () =>
                      Nav.of(context).go(Destination(DestKind.label, l.id)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Dot(hex(l.color)),
                      const SizedBox(width: 6),
                      Text(
                        l.name,
                        style: TextStyle(color: c.text, fontSize: 14),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${store.openTasks.where((t) => t.labelIds.contains(l.id)).length}',
                        style: TextStyle(color: c.faint),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
