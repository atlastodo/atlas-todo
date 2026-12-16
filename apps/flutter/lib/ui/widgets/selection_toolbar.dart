// The bar shown while tasks are selected (spec/lists.md L-S-2), after
// apps/mobile/src/ui/SelectionToolbar.tsx.

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/store.dart';
import '../selection.dart';
import '../theme.dart';
import 'common.dart';
import 'pickers.dart';
import 'sheet.dart';
import 'task_row.dart';
import '../../core/strings.dart';

class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final sel = SelectionScope.of(context)!;
    final c = context.c;
    final tasks = [for (final id in sel.ids) ?store.task(id)];
    final none = tasks.isEmpty;
    final b = BulkActions(context, tasks, sel);
    final noEdit = b.editable.isEmpty;
    final allDone = !noEdit && b.allDone;

    final phone = isPhone(context);
    // L-S-8: with a section selected, only what applies to sections and tasks alike.
    final sections = [for (final id in sel.sectionIds) ?store.section(id)];
    final editableSections = [
      for (final s in sections)
        if (store.canEdit(s.projectId)) s,
    ];
    final noSectionEdit = editableSections.isEmpty && noEdit;
    final sectionActions = <Widget>[
      IconBtn(
        icon: Icons.drive_file_move_outline,
        tooltip: tr('Move to…'),
        onTap: noSectionEdit ? null : () => b.moveSections(editableSections),
      ),
      IconBtn(
        icon: Icons.archive_outlined,
        tooltip: tr('Archive'),
        onTap: noSectionEdit ? null : () => b.archiveSections(editableSections),
      ),
      IconBtn(
        icon: Icons.delete_outline,
        color: c.danger,
        tooltip: tr('Delete'),
        onTap: noSectionEdit ? null : () => b.deleteSections(editableSections),
      ),
    ];
    final actions = sections.isNotEmpty
        ? sectionActions
        : <Widget>[
            IconBtn(
              icon: allDone ? Icons.undo : Icons.check_circle_outline,
              tooltip: allDone ? tr('Reopen') : tr('Complete'),
              onTap: noEdit ? null : b.toggle,
            ),
            IconBtn(
              icon: Icons.edit_calendar_outlined,
              tooltip: tr('Schedule'),
              onTap: noEdit ? null : b.schedule,
            ),
            IconBtn(
              icon: Icons.drive_file_move_outline,
              tooltip: tr('Move to…'),
              onTap: noEdit ? null : b.move,
            ),
            IconBtn(
              icon: Icons.label_outline,
              tooltip: tr('Labels…'),
              onTap: noEdit ? null : b.labels,
            ),
            // L-S-7: on phones Priority is a bottom sheet.
            if (phone)
              IconBtn(
                key: const ValueKey('bulk-priority'),
                icon: Icons.flag_outlined,
                tooltip: tr('Priority'),
                onTap: noEdit
                    ? null
                    : () async {
                        final p = await pickPrioritySheet(context, null);
                        if (p != null && context.mounted) b.priority(p);
                      },
              )
            else
              MenuBtn<int>(
                tooltip: tr('Priority'),
                enabled: !noEdit,
                icon: Icons.flag_outlined,
                onSelected: b.priority,
                itemBuilder: (_) => [
                  for (final p in [1, 2, 3, 4])
                    PopupMenuItem(
                      value: p,
                      child: Row(
                        children: [
                          Icon(
                            p == 4 ? Icons.outlined_flag : Icons.flag,
                            size: 18,
                            color: priorityColors[p] ?? c.faint,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            p == 4
                                ? tr('No priority')
                                : tr('Priority {{n}}', {'n': p}),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            IconBtn(
              icon: Icons.content_copy_outlined,
              tooltip: tr('Copy'),
              onTap: none ? null : b.copy,
            ),
            IconBtn(
              icon: Icons.copy_all_outlined,
              tooltip: tr('Duplicate'),
              onTap: noEdit ? null : b.duplicate,
            ),
            IconBtn(
              icon: Icons.delete_outline,
              color: c.danger,
              tooltip: tr('Delete'),
              onTap: noEdit ? null : b.delete,
            ),
          ];

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // L-S-9: the first time on a phone, how to select several at once.
            if (phone && !context.store.prefs.selectDragTipSeen)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  key: const ValueKey('select-drag-tip'),
                  children: [
                    Icon(Icons.swipe_vertical, size: 18, color: c.accentText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Drag along the circles to select more'),
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                    IconBtn(
                      icon: Icons.close,
                      size: 16,
                      tooltip: tr('Close'),
                      onTap: () => context.readStore.setPrefs(
                        (p) => p.selectDragTipSeen = true,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                IconBtn(
                  icon: Icons.close,
                  tooltip: phone ? tr('Cancel') : tr('Cancel (Esc)'),
                  onTap: sel.clear,
                ),
                const SizedBox(width: 8),
                Text(
                  sections.isNotEmpty
                      ? '${trn('{{count}} section', '{{count}} sections', sections.length)} · ${tr('{{count}} selected', {'count': tasks.length})}'
                      : none
                      ? tr('Select tasks')
                      : tr('{{count}} selected', {'count': tasks.length}),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (sel.visible.isNotEmpty && sel.count < sel.visible.length)
                  TextButton(
                    onPressed: () => sel.selectAll(sel.visible),
                    child: Text(tr('All')),
                  ),
                const SizedBox(width: 8),
                // L-S-2: the actions at the right edge, scrolling sideways where they don't fit.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: actions,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The bulk operations on the selected tasks, shared by the toolbar and the right-click menu (L-S-5).
class BulkActions {
  BulkActions(this.context, this.tasks, this.sel) : store = context.readStore;
  final BuildContext context;
  final List<Task> tasks;
  final SelectionController sel;

  /// Read once: Undo runs after the toolbar (and its context) is gone.
  final AppStore store;

  /// SH-8: tasks in the selection this user may edit (commenter tasks are excluded).
  late final List<Task> editable = [
    for (final t in tasks)
      if (store.canEdit(t.projectId)) t,
  ];
  int get n => editable.length;
  bool get allDone =>
      editable.isNotEmpty && editable.every((t) => t.isCompleted);

  void _done(
    String msg,
    List<Map<String, dynamic>> before, [
    List<Task> spawned = const [],
  ]) {
    sel.clear();
    if (!context.mounted) return;
    final undo = store.changedSince(before);
    toast(
      context,
      msg,
      action: tr('Undo'),
      onAction: () => store.restoreSnapshots(undo, spawned: spawned),
    );
  }

  void toggle() {
    if (editable.isEmpty) return;
    final reopen = allDone;
    final before = store.bulkEdit(editable, (_) {});
    // L-S-2: a recurring task's next occurrence goes again with Undo.
    final spawned = <Task>[];
    for (final t in editable) {
      if (t.isCompleted == reopen) {
        final s = store.toggleTask(t);
        if (s != null) spawned.add(s);
      }
    }
    _done(
      reopen
          ? trn('Reopened {{count}} task', 'Reopened {{count}} tasks', n)
          : trn('Completed {{count}} task', 'Completed {{count}} tasks', n),
      before,
      spawned,
    );
  }

  Future<void> schedule() {
    if (editable.isEmpty) return Future.value();
    return showQuickReschedule(context, editable).then((_) => sel.clear());
  }

  Future<void> move() async {
    if (editable.isEmpty) return;
    final loc = await pickLocation(context);
    if (loc == null) return;
    final before = store.bulkEdit(editable, (_) {});
    for (final t in editable) {
      store.moveTask(t, projectId: loc.$1, sectionId: loc.$2);
    }
    if (context.mounted) {
      _done(trn('Moved {{count}} task', 'Moved {{count}} tasks', n), before);
    }
  }

  Future<void> labels() {
    if (editable.isEmpty) return Future.value();
    return editLabels(context, editable).then((_) => sel.clear());
  }

  void priority(int p) {
    if (editable.isEmpty) return;
    _done(
      trn(
        'Priority set for {{count}} task',
        'Priority set for {{count}} tasks',
        n,
      ),
      store.bulkEdit(editable, (t) => t.priority = p),
    );
  }

  Future<void> copy() async {
    await copyTasks(context, tasks);
    sel.clear();
  }

  void duplicate() {
    if (editable.isEmpty) return;
    final copies = [for (final t in editable) store.duplicateTask(t)];
    sel.clear();
    if (!context.mounted) return;
    toast(
      context,
      trn('Duplicated {{count}} task', 'Duplicated {{count}} tasks', n),
      action: tr('Undo'),
      onAction: () => store.removeTasks(copies),
    );
  }

  // ─── Sections (L-S-8): the sections with their tasks, and the other selected tasks; one undo
  // step, which the toast's Undo takes back.

  List<Task> _others() {
    final inSections = sel.sectionTaskIds;
    return [
      for (final t in editable)
        if (!inSections.contains(t.id)) t,
    ];
  }

  String _what(List<Section> sections, List<Task> others) {
    final s = trn('{{count}} section', '{{count}} sections', sections.length);
    if (others.isEmpty) return s;
    return tr('{{sections}} and {{tasks}}', {
      'sections': s,
      'tasks': trn('{{count}} task', '{{count}} tasks', others.length),
    });
  }

  void _sectionsDone(String msg) {
    sel.clear();
    if (!context.mounted) return;
    toast(context, msg, action: tr('Undo'), onAction: store.undo);
  }

  Future<void> moveSections(List<Section> sections) async {
    final can = [
      for (final s in sections)
        if (store.canEdit(s.projectId)) s,
    ];
    final others = _others();
    if (can.isEmpty && others.isEmpty) return;
    final loc = await pickLocation(context);
    if (loc == null || loc.$1 == null) return;
    for (final s in can) {
      if (s.projectId != loc.$1) store.moveSection(s, loc.$1!);
    }
    for (final t in others) {
      store.moveTask(t, projectId: loc.$1, sectionId: loc.$2);
    }
    if (context.mounted) {
      _sectionsDone(tr('Moved {{what}}', {'what': _what(can, others)}));
    }
  }

  void archiveSections(List<Section> sections) {
    final can = [
      for (final s in sections)
        if (store.canEdit(s.projectId)) s,
    ];
    final others = _others();
    if (can.isEmpty && others.isEmpty) return;
    for (final s in can) {
      store.setSectionArchived(s, true);
    }
    for (final t in others) {
      store.setTaskArchived(t, true);
    }
    _sectionsDone(tr('Archived {{what}}', {'what': _what(can, others)}));
  }

  void deleteSections(List<Section> sections) {
    final can = [
      for (final s in sections)
        if (store.canEdit(s.projectId)) s,
    ];
    final others = _others();
    if (can.isEmpty && others.isEmpty) return;
    for (final s in can) {
      store.deleteSection(s);
    }
    for (final t in others) {
      if (t.deletedAt == null) store.deleteTask(t);
    }
    _sectionsDone(tr('Deleted {{what}}', {'what': _what(can, others)}));
  }

  void delete() {
    if (editable.isEmpty) return;
    final removed = <Task>[];
    for (final t in editable) {
      if (t.deletedAt == null) removed.addAll(store.deleteTask(t));
    }
    sel.clear();
    if (!context.mounted) return;
    toast(
      context,
      trn('Deleted {{count}} task', 'Deleted {{count}} tasks', n),
      action: tr('Undo'),
      onAction: () => store.restoreTasks(removed),
    );
  }
}

/// L-S-5: right-click in select mode opens the bulk actions at the pointer, headed by the count.
/// A right-clicked row that was not selected joins the selection first.
Future<void> showBulkMenu(
  BuildContext context,
  SelectionController sel,
  Task clicked,
  Offset position,
) => openOnce(context, 'bulk', () async {
  if (!sel.ids.contains(clicked.id)) sel.toggle(clicked.id);
  final store = context.readStore;
  final tasks = [for (final id in sel.ids) ?store.task(id)];
  if (tasks.isEmpty) return;
  final b = BulkActions(context, tasks, sel);
  final canEdit = b.editable.isNotEmpty;
  final String? v;
  if (isPhone(context)) {
    // L-S-7, N-8b: a grouped bottom action sheet on phones, from a long press.
    v = await showActionSheet<String>(
      context,
      key: const ValueKey('bulk-sheet'),
      title: tr('{{count}} selected', {'count': tasks.length}),
      groups: [
        if (canEdit)
          SheetActionGroup(
            title: tr('Task'),
            actions: [
              SheetAction(
                'toggle',
                b.allDone ? Icons.undo : Icons.check_circle_outline,
                b.allDone ? tr('Reopen') : tr('Complete'),
              ),
              SheetAction(
                'schedule',
                Icons.edit_calendar_outlined,
                tr('Schedule…'),
              ),
              SheetAction('priority', Icons.flag_outlined, tr('Priority…')),
            ],
          ),
        if (canEdit)
          SheetActionGroup(
            title: tr('Organize'),
            actions: [
              SheetAction(
                'move',
                Icons.drive_file_move_outline,
                tr('Move to…'),
              ),
              SheetAction('labels', Icons.label_outline, tr('Labels…')),
            ],
          ),
        SheetActionGroup(
          title: tr('Edit'),
          actions: [
            SheetAction('copy', Icons.content_copy_outlined, tr('Copy')),
            if (canEdit)
              SheetAction(
                'duplicate',
                Icons.copy_all_outlined,
                tr('Duplicate'),
              ),
          ],
        ),
        if (canEdit)
          SheetActionGroup(
            actions: [
              SheetAction(
                'delete',
                Icons.delete_outline,
                tr('Delete'),
                danger: true,
              ),
            ],
          ),
      ],
    );
  } else {
    v = await _bulkPopup(context, tasks.length, b, position);
  }
  if (v == null || !context.mounted) return;
  switch (v) {
    case 'toggle':
      b.toggle();
    case 'schedule':
      await b.schedule();
    case 'priority':
      final p = await pickPrioritySheet(context, null);
      if (p != null && context.mounted) b.priority(p);
    case 'move':
      await b.move();
    case 'labels':
      await b.labels();
    case 'copy':
      await b.copy();
    case 'duplicate':
      b.duplicate();
    case 'delete':
      b.delete();
    default:
      b.priority(int.parse(v.substring(1)));
  }
});

Future<String?> _bulkPopup(
  BuildContext context,
  int count,
  BulkActions b,
  Offset position,
) {
  final c = context.c;
  final canEdit = b.editable.isNotEmpty;
  PopupMenuItem<String> item(
    String v,
    IconData icon,
    String label, {
    Color? color,
  }) => PopupMenuItem(
    value: v,
    height: 38,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color ?? c.muted),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );
  return showAppMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx + 1,
      position.dy + 1,
    ),
    items: [
      PopupMenuItem(
        enabled: false,
        height: 32,
        child: Text(
          tr('{{count}} selected', {'count': count}),
          key: const ValueKey('bulk-menu-count'),
          style: TextStyle(color: c.faint, fontWeight: FontWeight.w600),
        ),
      ),
      if (canEdit) ...[
        item(
          'toggle',
          b.allDone ? Icons.undo : Icons.check_circle_outline,
          b.allDone ? tr('Reopen') : tr('Complete'),
        ),
        for (final p in [1, 2, 3, 4])
          item(
            'p$p',
            p == 4 ? Icons.outlined_flag : Icons.flag,
            p == 4 ? tr('No priority') : tr('Priority {{n}}', {'n': p}),
            color: priorityColors[p],
          ),
        item('schedule', Icons.edit_calendar_outlined, tr('Schedule…')),
        item('move', Icons.drive_file_move_outline, tr('Move to…')),
        item('labels', Icons.label_outline, tr('Labels…')),
      ],
      item('copy', Icons.content_copy_outlined, tr('Copy')),
      if (canEdit) ...[
        item('duplicate', Icons.copy_all_outlined, tr('Duplicate')),
        const PopupMenuDivider(),
        item('delete', Icons.delete_outline, tr('Delete'), color: c.danger),
      ],
    ],
  );
}
