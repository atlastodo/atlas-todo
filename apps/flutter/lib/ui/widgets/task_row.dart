import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';

import '../../core/format.dart';
import '../../core/grouping.dart';
import '../../core/quick_schedule.dart';
import '../../core/recurrence.dart';
import '../../core/swipe.dart';
import '../../core/task_clipboard.dart';
import '../../core/zoned_time.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../selection.dart';
import '../theme.dart';
import 'common.dart';
import 'pickers.dart';
import 'quick_add_field.dart';
import 'swipeable_row.dart';
import '../../core/haptics.dart';
import '../screens/focus.dart' show focusOn;
import 'selection_toolbar.dart' show showBulkMenu;
import '../../core/strings.dart';
import 'hold_drag.dart';
import 'sheet.dart';

// ─── Actions shared by rows, cards and the detail view ─────────────────────

void toggleWithUndo(BuildContext context, Task t) {
  final store = context.readStore;
  if (!store.canEdit(t.projectId)) return;
  final wasDone = t.isCompleted;
  final spawned = store.toggleTask(t);
  if (wasDone) return;
  Haptics.success();
  final next = spawned?.dueAt;
  toast(
    context,
    next != null
        ? tr('Completed · next {{date}}', {
            'date': formatDueRelative(next, store.now),
          })
        : tr('Completed “{{title}}”', {'title': t.title}),
    action: tr('Undo'),
    onAction: () => store.undoToggle(t, spawned),
  );
}

void deleteWithUndo(BuildContext context, Task t) {
  final store = context.readStore;
  if (!store.canEdit(t.projectId)) return;
  final removed = store.deleteTask(t);
  toast(
    context,
    tr('Deleted “{{title}}”', {'title': t.title}),
    action: tr('Undo'),
    onAction: () => store.restoreTasks(removed),
  );
}

/// Sets the due date of [ts], keeping each one's time when [keepTime]; with Undo.
void rescheduleWithUndo(BuildContext context, List<Task> ts, int? dueAt) {
  final store = context.readStore;
  final editable = [
    for (final t in ts)
      if (store.canEdit(t.projectId)) t,
  ];
  if (editable.isEmpty) return;
  final undo = store.changedSince(
    store.bulkEdit(editable, (t) => t.dueAt = dueAt),
  );
  final what = editable.length == 1
      ? '“${editable.single.title}”'
      : trn('{{count}} task', '{{count}} tasks', editable.length);
  toast(
    context,
    dueAt == null
        ? tr('Removed the date of {{what}}', {'what': what})
        : tr('Moved {{what}} to {{date}}', {
            'what': what,
            'date': formatDueRelative(dueAt, store.now),
          }),
    action: tr('Undo'),
    onAction: () => store.restoreSnapshots(undo),
  );
}

void indentWithFeedback(BuildContext context, Task t) {
  final store = context.readStore;
  if (!store.canEdit(t.projectId)) return;
  if (!store.indent(t)) {
    toast(context, tr('Nothing above to nest under'));
  }
}

void outdentWithFeedback(BuildContext context, Task t) {
  final store = context.readStore;
  if (!store.canEdit(t.projectId)) return;
  if (!store.outdent(t)) {
    toast(context, tr('Already at the top level'));
  }
}

/// The quick reschedule sheet (spec T-SW-7): Today, Tomorrow, This weekend, Next week, No date.
Future<void> showQuickReschedule(
  BuildContext context,
  List<Task> ts,
) => openOnce(context, 'reschedule', () async {
  final store = context.readStore;
  final c = context.c;
  final options = quickScheduleOptions(store.now);
  final title = ts.length == 1
      ? ts.single.title
      : trn('{{count}} task', '{{count}} tasks', ts.length);
  final picked = await showSheet<({int? dueAt, bool custom})>(
    context: context,
    showDragHandle: true,
    backgroundColor: c.surface,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                tr('Reschedule: {{title}}', {'title': title}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final o in options)
              ListTile(
                dense: true,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: Icon(_scheduleIcons[o.key], size: 20, color: c.muted),
                title: Text(
                  quickScheduleLabels[o.key]!,
                  style: const TextStyle(fontSize: 15),
                ),
                trailing: Text(
                  formatDayHeadingShort(o.dueAt),
                  style: TextStyle(color: c.faint, fontSize: 13),
                ),
                onTap: () =>
                    Navigator.pop(ctx, (dueAt: o.dueAt, custom: false)),
              ),
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: Icon(
                Icons.calendar_month_outlined,
                size: 20,
                color: c.muted,
              ),
              title: Text(tr('Pick a date…'), style: TextStyle(fontSize: 15)),
              onTap: () => Navigator.pop(ctx, (dueAt: null, custom: true)),
            ),
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: Icon(
                Icons.event_busy_outlined,
                size: 20,
                color: c.faint,
              ),
              title: Text(
                tr('No date'),
                style: TextStyle(fontSize: 15, color: c.muted),
              ),
              onTap: () => Navigator.pop(ctx, (dueAt: null, custom: false)),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked.custom) {
    final d = await pickDue(context, ts.length == 1 ? ts.single.dueAt : null);
    if (d != null && context.mounted) rescheduleWithUndo(context, ts, d.dueAt);
  } else {
    rescheduleWithUndo(context, ts, picked.dueAt);
  }
});

const _scheduleIcons = {
  QuickScheduleKey.today: Icons.wb_sunny_outlined,
  QuickScheduleKey.tomorrow: Icons.wb_twilight,
  QuickScheduleKey.weekend: Icons.weekend_outlined,
  QuickScheduleKey.nextWeek: Icons.next_week_outlined,
};

/// Picks labels for [ts] (adds/removes), with Undo.
/// The label dialog on its own: the chosen ids, or null when cancelled (QA-9).
/// Labels to toggle, and a new one typed in place; a bottom sheet on phones (QA-14, L-S-7).
Future<Set<String>?> pickLabels(BuildContext context, Set<String> initial) =>
    openOnce(
      context,
      'pick-labels',
      () => isPhone(context)
          ? showSheet<Set<String>>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (_) => _LabelsDialog(initial: initial, sheet: true),
            )
          : showDialog<Set<String>>(
              context: context,
              builder: (_) => _LabelsDialog(initial: initial),
            ),
    );

Future<void> editLabels(BuildContext context, List<Task> ts) async {
  final store = context.readStore;
  final initial = ts.length == 1
      ? {...ts.single.labelIds}
      : {for (final t in ts) ...t.labelIds}
            .where((id) => ts.every((t) => t.labelIds.contains(id)))
            .toSet();
  final chosen = await pickLabels(context, initial);
  if (chosen == null || !context.mounted) return;
  final removed = initial.difference(chosen);
  final before = store.bulkEdit(
    ts,
    (t) => t.labelIds = {
      ...t.labelIds.where((id) => !removed.contains(id)),
      ...chosen,
    }.toList(),
  );
  final undo = store.changedSince(before);
  toast(
    context,
    tr('Labels updated'),
    action: tr('Undo'),
    onAction: () => store.restoreSnapshots(undo),
  );
}

class _LabelsDialog extends StatefulWidget {
  const _LabelsDialog({required this.initial, this.sheet = false});
  final Set<String> initial;
  final bool sheet;
  @override
  State<_LabelsDialog> createState() => _LabelsDialogState();
}

class _LabelsDialogState extends State<_LabelsDialog> {
  late final _chosen = {...widget.initial};
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final q = _ctrl.text.trim().toLowerCase();
    final shown = store.labels
        .where((l) => l.name.toLowerCase().contains(q))
        .toList();
    final exact = store.labelByName(_ctrl.text.trim()) != null;
    final field = TextField(
      controller: _ctrl,
      autofocus: !widget.sheet,
      decoration: InputDecoration(hintText: tr('Find or create a label')),
      onChanged: (_) => setState(() {}),
    );
    final list = ListView(
      shrinkWrap: true,
      children: [
        for (final l in shown)
          CheckboxListTile(
            dense: !widget.sheet,
            value: _chosen.contains(l.id),
            controlAffinity: ListTileControlAffinity.leading,
            secondary: Dot(hex(l.color)),
            title: Text(l.name),
            onChanged: (v) =>
                setState(() => v! ? _chosen.add(l.id) : _chosen.remove(l.id)),
          ),
        if (q.isNotEmpty && !exact)
          ListTile(
            key: const ValueKey('labels-create'),
            dense: !widget.sheet,
            leading: const Icon(Icons.add, size: 20),
            title: Text(
              tr('New label “{{name}}”', {'name': _ctrl.text.trim()}),
            ),
            onTap: () => setState(() {
              _chosen.add(store.addLabel(_ctrl.text.trim()).id);
              _ctrl.clear();
            }),
          ),
      ],
    );
    final done = FilledButton(
      key: const ValueKey('labels-done'),
      onPressed: () => Navigator.pop(context, _chosen),
      child: Text(tr('Done')),
    );
    if (widget.sheet) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: Column(
            key: const ValueKey('labels-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Labels'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  done,
                ],
              ),
              field,
              const SizedBox(height: 8),
              Flexible(child: list),
            ],
          ),
        ),
      );
    }
    return AlertDialog(
      title: Text(tr('Labels')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field,
            const SizedBox(height: 8),
            Flexible(child: list),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        done,
      ],
    );
  }
}

/// Copies tasks as the original's readable block (spec T-M-4, `taskClipboard.ts`).
Future<void> copyTasks(BuildContext context, List<Task> ts) async {
  final store = context.readStore;
  if (ts.isEmpty) return;
  final text = serializeTasksForClipboard(
    ts,
    ClipboardContext(
      formatDue: formatDue,
      formatRecurrence: (r) => formatRule(r) ?? r,
      labelsOf: (t) => [for (final id in t.labelIds) ?store.label(id)?.name],
      originOf: (t) {
        final p = t.projectId == null
            ? null
            : store.project(t.projectId!)?.name;
        final s = t.sectionId == null
            ? null
            : store.section(t.sectionId!)?.name;
        return p == null && s == null ? null : (project: p, section: s);
      },
    ),
  );
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    toast(
      context,
      ts.length == 1
          ? tr('Copied')
          : trn('Copied {{count}} task', 'Copied {{count}} tasks', ts.length),
    );
  }
}

/// The task context menu (spec T-M-1).
Future<void> showTaskMenu(
  BuildContext context,
  Task t,
  Offset position,
) => openOnce(context, 'task-menu', () async {
  final store = context.readStore;
  final c = context.c;
  final selection = SelectionScope.read(context);
  final editable = store.canEdit(t.projectId);
  PopupMenuItem<String> item(
    String value,
    IconData icon,
    String label, {
    Color? color,
  }) => PopupMenuItem(
    value: value,
    height: 38,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color ?? c.muted),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color ?? c.text, fontSize: 14)),
      ],
    ),
  );
  final options = quickScheduleOptions(store.now);
  Haptics.impact();
  // T-M-2: phones get the same actions as a bottom action sheet with large rows.
  final v = isPhone(context)
      ? await _taskActionSheet(
          context,
          t,
          selection != null,
          editable: editable,
        )
      : await showAppMenu<String>(
          context: context,
          position: RelativeRect.fromLTRB(
            position.dx,
            position.dy,
            position.dx + 1,
            position.dy + 1,
          ),
          items: [
            if (selection != null)
              item('select', Icons.checklist, tr('Select')),
            if (editable) ...[
              item(
                'toggle',
                t.isCompleted ? Icons.undo : Icons.check_circle_outline,
                t.isCompleted ? tr('Reopen') : tr('Complete'),
              ),
              if (t.recurrence != null && !t.isCompleted)
                item('skip', Icons.skip_next_outlined, tr('Skip occurrence')),
              if (!t.isCompleted && store.canIndent(t))
                item('indent', Icons.subdirectory_arrow_right, tr('Indent')),
              if (!t.isCompleted && store.canOutdent(t))
                item('outdent', Icons.subdirectory_arrow_left, tr('Outdent')),
              item('move', Icons.drive_file_move_outline, tr('Move to…')),
              if (_onBoard(store, t))
                item(
                  'column',
                  Icons.view_column_outlined,
                  tr('Move to column…'),
                ),
              item('labels', Icons.label_outline, tr('Labels…')),
            ],
            if (store.prefs.focusEnabled && !t.isCompleted)
              item('focus', Icons.timer_outlined, tr('Start focus')),
            if (editable) ...[
              const PopupMenuDivider(),
              PopupMenuItem(
                enabled: false,
                height: 40,
                child: Row(
                  children: [
                    for (final p in [1, 2, 3, 4])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: IconBtn(
                          icon: p == 4 ? Icons.outlined_flag : Icons.flag,
                          color: priorityColors[p] ?? c.faint,
                          tooltip: p == 4
                              ? tr('No priority')
                              : tr('Priority {{n}}', {'n': p}),
                          active: t.priority == p,
                          onTap: () => Navigator.pop(context, 'p$p'),
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuItem(
                enabled: false,
                height: 40,
                child: Row(
                  children: [
                    for (final o in options)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: IconBtn(
                          icon: _scheduleIcons[o.key]!,
                          tooltip: quickScheduleLabels[o.key]!,
                          onTap: () => Navigator.pop(context, 'due:${o.dueAt}'),
                        ),
                      ),
                    IconBtn(
                      icon: Icons.calendar_month_outlined,
                      tooltip: tr('Pick a date…'),
                      onTap: () => Navigator.pop(context, 'date'),
                    ),
                    IconBtn(
                      icon: Icons.event_busy_outlined,
                      tooltip: tr('No date'),
                      onTap: () => Navigator.pop(context, 'nodate'),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
            ],
            item('open', Icons.open_in_new, tr('Open')),
            if (editable) item('rename', Icons.edit_outlined, tr('Rename')),
            item('copy', Icons.content_copy, tr('Copy')),
            if (editable) ...[
              item('duplicate', Icons.copy_all_outlined, tr('Duplicate')),
              item('archive', Icons.archive_outlined, tr('Archive')),
              item(
                'delete',
                Icons.delete_outline,
                tr('Delete'),
                color: c.danger,
              ),
            ],
          ],
        );
  if (v == null || !context.mounted) return;
  switch (v) {
    case 'select':
      selection?.start(t.id);
    case 'open':
      Nav.of(context).openTask(t);
    case 'rename':
      if (editable) startRename(t);
    case 'toggle':
      toggleWithUndo(context, t);
    case 'skip':
      if (!editable) return;
      final before = store.bulkEdit([t], (_) {});
      final moved = store.skipOccurrence(t);
      if (moved != null) {
        final undo = store.changedSince(before);
        toast(
          context,
          tr('Skipped to {{date}}', {
            'date': formatDueRelative(store.task(t.id)!.dueAt!, store.now),
          }),
          action: tr('Undo'),
          onAction: () => store.undoSkip(undo, moved),
        );
      }
    case 'indent':
      indentWithFeedback(context, t);
    case 'outdent':
      outdentWithFeedback(context, t);
    case 'date':
      if (!editable) return;
      final d = await pickDue(context, t.dueAt);
      if (d != null && context.mounted) {
        rescheduleWithUndo(context, [t], d.dueAt);
      }
    case 'nodate':
      rescheduleWithUndo(context, [t], null);
    case 'move':
      if (!editable) return;
      final loc = await pickLocation(context);
      if (loc != null) store.moveTask(t, projectId: loc.$1, sectionId: loc.$2);
    case 'labels':
      if (!editable) return;
      await editLabels(context, [t]);
    case 'column':
      if (!editable) return;
      await moveToColumn(context, t);
    case 'focus':
      focusOn(context, t.id);
    case 'copy':
      await copyTasks(context, [t]);
    case 'duplicate':
      if (editable) store.duplicateTask(t);
    case 'archive':
      if (!editable) return;
      store.setTaskArchived(t, true);
      toast(
        context,
        tr('Archived “{{title}}”', {'title': t.title}),
        action: tr('Undo'),
        onAction: () => store.setTaskArchived(t, false),
      );
    case 'delete':
      deleteWithUndo(context, t);
    default:
      if (!editable) return;
      if (v.startsWith('due:')) {
        rescheduleWithUndo(context, [t], int.parse(v.substring(4)));
      } else if (v.startsWith('p')) {
        store.updateTask(t, (x) => x.priority = int.parse(v.substring(1)));
      }
  }
});

Future<String?> _taskActionSheet(
  BuildContext context,
  Task t,
  bool selectable, {
  required bool editable,
}) {
  final store = context.readStore;
  final c = context.c;
  final options = quickScheduleOptions(store.now);
  final crumb = store.breadcrumb(t);
  final dueLabel = t.dueAt != null
      ? formatDueRelative(t.dueAt!, store.now)
      : tr('No date');
  final subtitle = crumb.isEmpty ? dueLabel : '$crumb · $dueLabel';

  final taskActions = <SheetAction<String>>[
    if (editable)
      SheetAction(
        'toggle',
        t.isCompleted ? Icons.undo : Icons.check_circle_outline,
        t.isCompleted ? tr('Reopen') : tr('Complete'),
      ),
    if (editable && t.recurrence != null && !t.isCompleted)
      SheetAction('skip', Icons.skip_next_outlined, tr('Skip occurrence')),
    if (store.prefs.focusEnabled && !t.isCompleted)
      SheetAction('focus', Icons.timer_outlined, tr('Start focus')),
    if (selectable) SheetAction('select', Icons.checklist, tr('Select')),
  ];

  final organizeActions = <SheetAction<String>>[
    if (editable) ...[
      SheetAction(
        'move',
        Icons.drive_file_move_outline,
        tr('Move to…'),
        trailing: crumb.isEmpty ? tr('Inbox') : crumb,
      ),
      if (_onBoard(store, t))
        SheetAction(
          'column',
          Icons.view_column_outlined,
          tr('Move to column…'),
        ),
      SheetAction(
        'labels',
        Icons.label_outline,
        tr('Labels…'),
        trailing: t.labelIds.isEmpty ? null : '${t.labelIds.length}',
      ),
      if (!t.isCompleted && store.canIndent(t))
        SheetAction('indent', Icons.subdirectory_arrow_right, tr('Indent')),
      if (!t.isCompleted && store.canOutdent(t))
        SheetAction('outdent', Icons.subdirectory_arrow_left, tr('Outdent')),
    ],
  ];

  final editActions = <SheetAction<String>>[
    if (editable) SheetAction('rename', Icons.edit_outlined, tr('Rename')),
    if (editable)
      SheetAction('duplicate', Icons.copy_all_outlined, tr('Duplicate')),
    SheetAction('copy', Icons.content_copy, tr('Copy')),
    SheetAction('open', Icons.open_in_new, tr('Open')),
  ];

  final destructiveActions = <SheetAction<String>>[
    if (editable) ...[
      SheetAction('archive', Icons.archive_outlined, tr('Archive')),
      SheetAction('delete', Icons.delete_outline, tr('Delete'), danger: true),
    ],
  ];

  Color scheduleColor(QuickScheduleKey key) => switch (key) {
    QuickScheduleKey.today => c.success,
    QuickScheduleKey.tomorrow => const Color(0xFFF59E0B),
    QuickScheduleKey.weekend => const Color(0xFF3B82F6),
    QuickScheduleKey.nextWeek => const Color(0xFF8B5CF6),
  };

  bool isSameDueDay(int dueAt) =>
      t.dueAt != null &&
      dayOffset(t.dueAt!, store.now) == dayOffset(dueAt, store.now);

  String shortDayOf(int dueAt) =>
      capFirst(weekdaysShortSun0[wallClockOf(dueAt).weekday % 7]);

  return showActionSheet<String>(
    context,
    key: const ValueKey('task-action-sheet'),
    title: t.title,
    subtitle: subtitle,
    headerBuilder: editable
        ? (ctx) {
            Widget dateTile({
              required IconData icon,
              required Color iconColor,
              required String label,
              String? sub,
              bool active = false,
              required String value,
            }) => Expanded(
              child: Material(
                color: active ? c.accentSoft : c.raised,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: active ? c.accent : c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(ctx, value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 9,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 19, color: iconColor),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: c.text,
                          ),
                        ),
                        if (sub != null)
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: c.faint),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            Widget prioBtn(int p) {
              final active = t.priority == p;
              final flagColor = priorityColors[p] ?? c.faint;
              final shortLabel = p == 4 ? tr('None') : 'P$p';
              final tip = p == 4
                  ? tr('No priority')
                  : tr('Priority {{n}}', {'n': p});
              return Expanded(
                child: Tooltip(
                  message: tip,
                  child: Material(
                    color: active
                        ? flagColor.withValues(alpha: 0.14)
                        : c.raised,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: active ? flagColor : c.border,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, 'p$p'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              p == 4 ? Icons.outlined_flag : Icons.flag,
                              size: 16,
                              color: flagColor,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                shortLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetSectionHeading(tr('Schedule')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(width: 7),
                            dateTile(
                              icon: _scheduleIcons[options[i].key]!,
                              iconColor: scheduleColor(options[i].key),
                              label: quickScheduleLabels[options[i].key]!,
                              sub: shortDayOf(options[i].dueAt),
                              active: isSameDueDay(options[i].dueAt),
                              value: 'due:${options[i].dueAt}',
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          dateTile(
                            icon: _scheduleIcons[options[3].key]!,
                            iconColor: scheduleColor(options[3].key),
                            label: quickScheduleLabels[options[3].key]!,
                            sub: shortDayOf(options[3].dueAt),
                            active: isSameDueDay(options[3].dueAt),
                            value: 'due:${options[3].dueAt}',
                          ),
                          const SizedBox(width: 7),
                          dateTile(
                            icon: Icons.calendar_month_outlined,
                            iconColor: c.muted,
                            label: tr('Pick a date…'),
                            sub: tr('Calendar'),
                            value: 'date',
                          ),
                          const SizedBox(width: 7),
                          dateTile(
                            icon: Icons.event_busy_outlined,
                            iconColor: c.faint,
                            label: tr('No date'),
                            sub: '—',
                            active: t.dueAt == null,
                            value: 'nodate',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SheetSectionHeading(tr('Priority')),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                  child: Row(
                    children: [
                      for (final p in [1, 2, 3, 4]) ...[
                        if (p > 1) const SizedBox(width: 6),
                        prioBtn(p),
                      ],
                    ],
                  ),
                ),
              ],
            );
          }
        : null,
    groups: [
      SheetActionGroup(title: tr('Task'), actions: taskActions),
      SheetActionGroup(title: tr('Organize'), actions: organizeActions),
      SheetActionGroup(title: tr('Edit'), actions: editActions),
      SheetActionGroup(actions: destructiveActions),
    ],
  );
}

/// The swipe action a direction resolves to for [t] (spec T-SW-3…5), or null.
SwipeAction? swipeActionFor(
  BuildContext context,
  Task t,
  TaskSwipeAction action,
) {
  final store = context.readStore;
  if (!store.canEdit(t.projectId)) return null;
  final effect = resolveTaskSwipe(
    action,
    TaskSwipeRow(
      isSubtask: t.parentId != null,
      canIndent: !t.isCompleted && store.canIndent(t),
      canOutdent: !t.isCompleted && store.canOutdent(t),
    ),
  );
  return switch (effect) {
    null => null,
    TaskSwipeEffect.complete => SwipeAction(
      icon: t.isCompleted ? Icons.undo : Icons.check,
      color: const Color(0xFF059669),
      label: t.isCompleted ? tr('Reopen') : tr('Complete'),
      onTrigger: () => toggleWithUndo(context, t),
    ),
    TaskSwipeEffect.schedule => SwipeAction(
      icon: Icons.edit_calendar_outlined,
      color: const Color(0xFFD97706),
      label: tr('Reschedule'),
      onTrigger: () => showQuickReschedule(context, [t]),
    ),
    TaskSwipeEffect.indent => SwipeAction(
      icon: Icons.subdirectory_arrow_right,
      color: const Color(0xFF2563EB),
      label: tr('Indent'),
      onTrigger: () => indentWithFeedback(context, t),
    ),
    TaskSwipeEffect.outdent => SwipeAction(
      icon: Icons.subdirectory_arrow_left,
      color: const Color(0xFF4F46E5),
      label: tr('Outdent'),
      onTrigger: () => outdentWithFeedback(context, t),
    ),
    TaskSwipeEffect.delete => SwipeAction(
      icon: Icons.delete_outline,
      color: const Color(0xFFDC2626),
      label: tr('Delete'),
      onTrigger: () => deleteWithUndo(context, t),
    ),
  };
}

// ─── Checkbox ───────────────────────────────────────────────────────────────

class TaskCheckbox extends StatelessWidget {
  const TaskCheckbox({
    super.key,
    required this.task,
    this.size = 22,
    this.hitPadding = EdgeInsets.zero,
  });
  final Task task;
  final double size;
  final EdgeInsetsGeometry hitPadding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final editable = context.store.canEdit(task.projectId);
    final color = priorityColors[task.priority] ?? c.faint;
    final done = task.isCompleted;
    // N-22: a button that says whether the task is done.
    final target = TapTarget(
      label: done ? tr('Reopen') : tr('Complete'),
      checked: done,
      onTap: editable ? () => toggleWithUndo(context, task) : null,
      builder: (h, f) => Padding(
        padding: hitPadding,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done
                ? (task.priority == 4 ? c.faint : color)
                : (h || f || task.priority != 4
                      ? color.withValues(alpha: 0.1)
                      : color.withValues(alpha: 0)),
            border: Border.all(
              color: done ? color.withValues(alpha: 0) : color,
              width: 1.6,
            ),
          ),
          child: done || h || f
              ? Icon(
                  Icons.check,
                  size: size * 0.62,
                  color: done ? Colors.white : color,
                )
              : null,
        ),
      ),
    );
    if (!editable) return target;
    return Tooltip(
      message: done ? tr('Reopen') : tr('Complete'),
      waitDuration: const Duration(seconds: 1),
      child: target,
    );
  }
}

// ─── Row ────────────────────────────────────────────────────────────────────

class TaskTile extends StatefulWidget {
  const TaskTile({
    super.key,
    required this.task,
    this.showProject = false,
    this.depth = 0,
  });
  final Task task;
  final bool showProject;
  final int depth;

  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> {
  bool _expanded = true;
  bool _adding = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final t = widget.task;
    final subs = store
        .subtasks(t.id)
        .where((s) => !s.isCompleted || t.isCompleted)
        .toList();
    final allSubs = store.subtasks(t.id);
    final doneSubs = allSubs.where((s) => s.isCompleted).length;
    final editable = store.canEdit(t.projectId);

    final row = _TaskRow(
      task: t,
      showProject: widget.showProject,
      depth: widget.depth,
      subtaskCount: allSubs.isEmpty ? null : (doneSubs, allSubs.length),
      expanded: _expanded,
      onToggleExpanded: allSubs.isEmpty
          ? null
          : () => setState(() => _expanded = !_expanded),
      onAddSubtask: editable ? () => setState(() => _adding = true) : null,
    );

    if (!_expanded || (subs.isEmpty && !(_adding && editable))) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Container(
          margin: const EdgeInsets.only(left: 16),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c.border, width: 1.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in subs)
                TaskTile(
                  key: ValueKey(s.id),
                  task: s,
                  showProject: widget.showProject,
                  depth: widget.depth + 1,
                ),
              if (_adding && editable)
                Padding(
                  padding: const EdgeInsets.only(left: 18, top: 6, bottom: 6),
                  child: QuickAddField(
                    projectId: t.projectId,
                    sectionId: t.sectionId,
                    parentId: t.id,
                    hint: tr('Add a subtask…'),
                    autofocus: true,
                    dense: true,
                    onClose: () => setState(() => _adding = false),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.showProject,
    required this.depth,
    required this.subtaskCount,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onAddSubtask,
  });
  final Task task;
  final bool showProject;
  final int depth;
  final (int, int)? subtaskCount;
  final bool expanded;
  final VoidCallback? onToggleExpanded;
  final VoidCallback? onAddSubtask;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: taskRenaming,
    builder: (context, renaming, _) => _build(context, renaming),
  );

  Widget _build(BuildContext context, String? renaming) {
    final store = context.store;
    final c = context.c;
    final t = task;
    final editable = store.canEdit(t.projectId);
    final now = store.now;
    final labels = [for (final id in t.labelIds) ?store.label(id)];
    final overdue = store.isOverdue(t);
    final dueToday = t.dueAt != null && dayOffset(t.dueAt!, now) == 0;
    final dueColor = overdue
        ? c.danger
        : dueToday
        ? c.success
        : c.muted;
    final selection = SelectionScope.of(context);
    final selecting = selection?.active ?? false;
    final selected = selection?.contains(t.id) ?? false;
    final hasCursor = selection?.cursor == t.id;
    final phone = isPhone(context);
    final phoneCheck = phone && !selecting;
    if (hasCursor) {
      // Keep the keyboard cursor on screen as j/k walks the list.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        const d = Duration(milliseconds: 120);
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: d,
        );
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          duration: d,
        );
      });
    }

    final row = Hover(
      cursor: SystemMouseCursors.click,
      builder: (context, hovered) => GestureDetector(
        onTap: () =>
            selecting ? selection!.toggle(t.id) : Nav.of(context).openTask(t),
        onSecondaryTapDown: (d) => selecting
            ? showBulkMenu(context, selection!, t, d.globalPosition)
            : showTaskMenu(context, t, d.globalPosition),
        // L-T-1, N-8c: holding opens the menu immediately while the finger is still down. Where
        // rows can be dragged, _DragRow's two-stage hold handles both dragging and opening the menu.
        onLongPressStart: selecting
            // L-S-7: in select mode a hold opens the bulk actions immediately while held.
            ? (d) => showBulkMenu(context, selection!, t, d.globalPosition)
            : (TaskDragScope.maybeOf(context) != null && editable)
            ? null
            : (d) => showTaskMenu(context, t, d.globalPosition),
        child: _paintGutter(
          context,
          selecting ? selection : null,
          t.id,
          Container(
            padding: phoneCheck
                ? EdgeInsets.only(left: depth > 0 ? 4 : 0, right: 6)
                : EdgeInsets.fromLTRB(depth > 0 ? 16 : 6, 10, 6, 10),
            decoration: BoxDecoration(
              color: selected
                  ? c.accentSoft
                  : hovered || hasCursor
                  ? c.hover
                  : c.bg,
              border: Border(
                bottom: BorderSide(color: c.divider),
                left: BorderSide(
                  color: hasCursor ? c.accent : c.accent.withValues(alpha: 0),
                  width: 3,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selecting) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      // L-S-9: larger on phones, where they are what paints.
                      child: SelectMark(
                        selected: selected,
                        size: phone ? 26 : 21,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else if (phone)
                  // T-R-3: generous 46×46 tap target on phone so taps near the circle complete.
                  TaskCheckbox(
                    task: t,
                    hitPadding: const EdgeInsets.fromLTRB(12, 11, 12, 13),
                  )
                else ...[
                  TaskCheckbox(task: t),
                  const SizedBox(width: 12),
                ],
                // T-R-7: the title takes what the meta leaves; the meta drops under it on a tight row.
                Expanded(
                  child: Padding(
                    padding: phoneCheck
                        ? const EdgeInsets.symmetric(vertical: 11)
                        : EdgeInsets.zero,
                    child: _TitleMeta(
                      title: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (renaming == t.id && editable)
                            _RenameField(task: t)
                          else
                            Text(
                              t.title,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: t.isCompleted ? c.faint : c.text,
                                decoration: t.isCompleted
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: c.faint,
                              ),
                            ),
                          if (t.notes.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                t.notes,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: c.faint),
                              ),
                            ),
                          if (showProject)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Row(
                                children: [
                                  if (t.projectId != null) ...[
                                    Dot(
                                      hex(
                                        store.project(t.projectId)?.color ??
                                            '#a3a3a3',
                                      ),
                                      size: 6,
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Text(
                                      store.breadcrumb(t),
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.faint,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (labels.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  for (final l in labels)
                                    _LabelChip(
                                      name: l.name,
                                      color: hex(l.color),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      // T-R-6: the hover actions' room is kept free, so showing them covers and
                      // moves nothing. Phones have no pointer: theirs (with a mouse) overlay.
                      actionsRoom: phone
                          ? 0
                          : _Slim.width * (onAddSubtask != null ? 2 : 1),
                      actions: hovered && !selecting
                          ? ColoredBox(
                              color: c.hover,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (hovered &&
                                      !selecting &&
                                      onAddSubtask != null)
                                    _Slim(
                                      IconBtn(
                                        icon: Icons.playlist_add,
                                        size: 17,
                                        tooltip: tr('Add subtask'),
                                        onTap: onAddSubtask,
                                      ),
                                    ),
                                  if (hovered && !selecting)
                                    _Slim(
                                      Builder(
                                        builder: (ctx) => IconBtn(
                                          icon: Icons.more_horiz,
                                          size: 17,
                                          tooltip: tr('More'),
                                          onTap: () {
                                            final box =
                                                ctx.findRenderObject()
                                                    as RenderBox;
                                            showTaskMenu(
                                              ctx,
                                              t,
                                              box.localToGlobal(
                                                box.size.bottomLeft(
                                                  Offset.zero,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                      meta: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (subtaskCount != null) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.check_circle_outline,
                                size: 14,
                                color: c.faint,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${subtaskCount!.$1}/${subtaskCount!.$2}',
                                style: TextStyle(fontSize: 12, color: c.faint),
                              ),
                            ],
                            if (t.recurrence != null) ...[
                              const SizedBox(width: 10),
                              Tooltip(
                                message:
                                    formatRule(t.recurrence!) ?? t.recurrence!,
                                child: Icon(
                                  Icons.repeat,
                                  size: 15,
                                  color: c.faint,
                                ),
                              ),
                            ],
                            if (t.priority < 4) ...[
                              const SizedBox(width: 10),
                              Icon(
                                Icons.outlined_flag,
                                size: 16,
                                color: priorityColors[t.priority],
                              ),
                            ],
                            if (t.dueAt != null) ...[
                              const SizedBox(width: 12),
                              Text(
                                formatDueRelative(t.dueAt!, now),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: dueColor,
                                  fontWeight: overdue ? FontWeight.w500 : null,
                                ),
                              ),
                            ],
                            if (onToggleExpanded != null)
                              _Slim(
                                IconBtn(
                                  icon: expanded
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                  size: 18,
                                  tooltip: expanded
                                      ? tr('Hide subtasks')
                                      : tr('Show subtasks'),
                                  onTap: onToggleExpanded,
                                ),
                              )
                            else
                              const SizedBox(width: 6),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final prefs = store.prefs;
    final tagged = MetaData(
      metaData: _RowTag(t.id),
      behavior: HitTestBehavior.translucent,
      child: selecting
          ? Listener(
              // Mouse: press a row and drag across others (L-S-6).
              onPointerDown: (e) {
                if (e.kind == PointerDeviceKind.mouse) {
                  selection!.paintBegin(t.id);
                }
              },
              onPointerMove: (e) {
                if (e.kind == PointerDeviceKind.mouse && selection!.painting) {
                  paintSelectAt(context, e.position);
                }
              },
              onPointerUp: (_) => selection!.paintEnd(),
              onPointerCancel: (_) => selection!.paintEnd(),
              child: row,
            )
          : row,
    );
    final swipe = SwipeableRow(
      enabled: !selecting,
      background: c.bg,
      right: swipeActionFor(context, t, prefs.swipeRight),
      left: swipeActionFor(context, t, prefs.swipeLeft),
      child: tagged,
    );
    final drag = TaskDragScope.maybeOf(context);
    final Widget out = drag == null || selecting || !editable
        ? swipe
        : _DragRow(task: t, child: swipe);
    if (renaming != 'after:${t.id}' || !editable) return out;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        out,
        _DraftField(after: t, depth: depth),
      ],
    );
  }
}

/// L-R-1: the task whose title is being edited in its row (its id), or `after:<id>` for the new-task
/// field Enter opens under it. Null when nothing is.
final taskRenaming = ValueNotifier<String?>(null);

/// Starts renaming [t] in place in whichever list shows it.
void startRename(Task t) => taskRenaming.value = t.id;

class _RenameField extends StatefulWidget {
  const _RenameField({required this.task});
  final Task task;
  @override
  State<_RenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends State<_RenameField> {
  late final _ctrl = TextEditingController(text: widget.task.title);
  final _focus = FocusNode();
  final _bar = OverlayPortalController();
  late AppStore _store;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _ctrl.text.length,
    );
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(save: true);
    });
    _bar.show(); // L-R-1: the phone bar, when shown (build)
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = context.readStore;
  }

  void _finish({required bool save, bool next = false}) {
    if (_done) return;
    _done = true;
    final title = _ctrl.text.trim();
    if (save && title.isNotEmpty && title != widget.task.title) {
      _store.updateTask(widget.task, (x) => x.title = title);
    }
    if (taskRenaming.value == widget.task.id) {
      taskRenaming.value = next ? 'after:${widget.task.id}' : null;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// L-R-1 on phones: saves the rename, then sets the task's date.
  Future<void> _pickDate() async {
    final t = widget.task, store = _store;
    final nav = Navigator.of(context);
    _finish(save: true);
    final r = await pickDue(nav.context, t.dueAt);
    if (r != null) store.updateTask(t, (x) => x.dueAt = r.dueAt);
  }

  /// L-R-1 on phones: saves the rename, then opens the task (its notes).
  void _openNotes() {
    final nav = Nav.of(context);
    _finish(save: true);
    nav.openTask(widget.task);
  }

  Widget _keyboardBar(BuildContext context) {
    final c = context.c;
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.viewInsetsOf(context).bottom,
      child: TextFieldTapRegion(
        child: Material(
          key: const ValueKey('rename-bar'),
          color: c.surface,
          elevation: 4,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                TextButton.icon(
                  key: const ValueKey('rename-bar-date'),
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event_outlined, size: 20),
                  label: Text(tr('Date')),
                ),
                TextButton.icon(
                  key: const ValueKey('rename-bar-notes'),
                  onPressed: _openNotes,
                  icon: const Icon(Icons.notes, size: 20),
                  label: Text(tr('Notes')),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => _finish(save: true),
                  child: Text(tr('Done')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final field = _buildField(context);
    if (!isPhone(context)) return field;
    return OverlayPortal(
      controller: _bar,
      overlayChildBuilder: _keyboardBar,
      child: field,
    );
  }

  Widget _buildField(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _finish(save: false),
    },
    child: TextField(
      key: const ValueKey('rename-field'),
      controller: _ctrl,
      focusNode: _focus,
      autofocus: true,
      style: const TextStyle(fontSize: 14, height: 1.4),
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.zero,
        border: UnderlineInputBorder(),
      ),
      onSubmitted: (_) => _finish(save: true, next: true),
    ),
  );
}

/// The field Enter opens under a renamed row: Enter adds a task there (same project, section, parent
/// and due date, right below) and moves on under it; Esc, or Enter on an empty field, closes it.
class _DraftField extends StatefulWidget {
  const _DraftField({required this.after, required this.depth});
  final Task after;
  final int depth;
  @override
  State<_DraftField> createState() => _DraftFieldState();
}

class _DraftFieldState extends State<_DraftField> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  late AppStore _store;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(add: true, next: false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = context.readStore;
  }

  void _finish({required bool add, required bool next}) {
    if (_done) return;
    _done = true;
    final title = _ctrl.text.trim();
    final key = 'after:${widget.after.id}';
    if (!add || title.isEmpty) {
      if (taskRenaming.value == key) taskRenaming.value = null;
      return;
    }
    final a = widget.after;
    final t = _store.addTask(
      title: title,
      projectId: a.projectId,
      sectionId: a.sectionId,
      parentId: a.parentId,
      dueAt: a.dueAt,
    );
    final siblings = _store.liveTasks
        .where(
          (x) =>
              x.id != t.id &&
              x.projectId == a.projectId &&
              x.sectionId == a.sectionId &&
              x.parentId == a.parentId &&
              x.sortOrder > a.sortOrder,
        )
        .map((x) => x.sortOrder);
    final next0 = siblings.isEmpty
        ? null
        : siblings.reduce((p, q) => p < q ? p : q);
    _store.updateTask(
      t,
      (x) => x.sortOrder = next0 == null
          ? a.sortOrder + 1
          : (a.sortOrder + next0) / 2,
    );
    if (taskRenaming.value == key) {
      taskRenaming.value = next ? 'after:${t.id}' : null;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: EdgeInsets.fromLTRB(widget.depth > 0 ? 50 : 40, 8, 6, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _finish(add: false, next: false),
        },
        child: TextField(
          key: const ValueKey('new-task-below'),
          controller: _ctrl,
          focusNode: _focus,
          autofocus: true,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            hintText: tr('New task'),
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onSubmitted: (_) => _finish(add: true, next: true),
        ),
      ),
    );
  }
}

/// Lays a meta-row button out in one text line's height, so hover buttons and the expand chevron
/// overhang the row's padding instead of making the row taller when they appear (T-R-*).
class _Slim extends StatelessWidget {
  const _Slim(this.child);
  final Widget child;
  static const width = 32.0;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: 18,
    child: OverflowBox(maxHeight: 40, maxWidth: 40, child: child),
  );
}

/// Marks a row in the hit test so a paint gesture can tell which row is under the pointer.
class _RowTag {
  const _RowTag(this.id);
  final String id;
}

/// Extends a paint selection to the row under [global] (L-S-6).
void paintSelectAt(BuildContext context, Offset global) {
  final sel = SelectionScope.read(context);
  if (sel == null || !sel.painting) return;
  final result = HitTestResult();
  RendererBinding.instance.hitTestInView(
    result,
    global,
    View.of(context).viewId,
  );
  for (final e in result.path) {
    final target = e.target;
    if (target is RenderMetaData && target.metaData is _RowTag) {
      sel.paintOver((target.metaData as _RowTag).id);
      return;
    }
  }
}

/// The original's small label chip under a row's title.
class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.name, required this.color});
  final String name;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Dot(color, size: 6),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 128),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: c.muted),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Drag and drop (spec T-DD-*) ─────────────────────────────────────────────

/// Turns on hold-and-drag for the task rows below it (the project list). Each row, subtasks
/// included, drags on its own; dropping on a row's top or bottom edge puts the task before or
/// after it at that row's level, and on its middle nests it as a subtask.
class TaskDragScope extends InheritedWidget {
  const TaskDragScope({
    super.key,
    required super.child,
    this.reorderOnly = false,
  });

  /// L-D-1: a smart list, where a drop before or after a row only reorders (the task keeps its
  /// project); dropping onto a row still nests.
  final bool reorderOnly;
  static TaskDragScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TaskDragScope>();
  @override
  bool updateShouldNotify(TaskDragScope oldWidget) => false;
}

enum DropZone { before, into, after }

/// Where a pointer at [dy] in a row of [height] drops: the outer quarters are edges, the middle nests.
DropZone dropZoneAt(double dy, double height) => dy < height * 0.25
    ? DropZone.before
    : dy > height * 0.75
    ? DropZone.after
    : DropZone.into;

class _DragRow extends StatefulWidget {
  const _DragRow({required this.task, required this.child});
  final Task task;
  final Widget child;
  @override
  State<_DragRow> createState() => _DragRowState();
}

class _DragRowState extends State<_DragRow> {
  DropZone? _zone;

  DropZone _zoneFor(Offset global) {
    final box = context.findRenderObject() as RenderBox;
    return dropZoneAt(box.globalToLocal(global).dy, box.size.height);
  }

  void _drop(Task dragged, DropZone zone) {
    final store = context.readStore;
    final reorderOnly = TaskDragScope.maybeOf(context)?.reorderOnly ?? false;
    final ok = zone == DropZone.into
        ? store.nestUnder(dragged, widget.task)
        : reorderOnly
        ? store.reorderNextTo(
            dragged,
            widget.task,
            after: zone == DropZone.after,
          )
        : store.dropNextTo(dragged, widget.task, after: zone == DropZone.after);
    if (!ok) toast(context, tr('A task can’t go inside its own subtasks'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = widget.task;
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) {
        final store = context.readStore;
        return d.data.id != t.id &&
            store.canEdit(t.projectId) &&
            store.canEdit(d.data.projectId);
      },
      onMove: (d) {
        final z = _zoneFor(d.offset);
        if (z != _zone) setState(() => _zone = z);
      },
      onLeave: (_) => setState(() => _zone = null),
      onAcceptWithDetails: (d) {
        final z = _zoneFor(d.offset);
        setState(() => _zone = null);
        Haptics.impact(light: true);
        _drop(d.data, z);
      },
      builder: (context, cand, _) {
        final zone = cand.isEmpty ? null : _zone;
        return LayoutBuilder(
          builder: (context, box) => HoldToDragOrMenu<Task>(
            data: t,
            onHoldMenu: (at) {
              if (mounted && !(SelectionScope.of(context)?.active ?? false)) {
                showTaskMenu(context, t, at);
              }
            },
            // The pointer itself is the drop point, so the zones follow the finger, not the card.
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: Transform.translate(
              offset: const Offset(-24, -20),
              child: _DragFeedback(task: t, width: box.maxWidth),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: widget.child),
            child: Stack(
              children: [
                widget.child,
                if (zone == DropZone.into)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.accent.withValues(alpha: 0.08),
                          border: Border.all(color: c.accent, width: 2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                if (zone == DropZone.before || zone == DropZone.after)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: zone == DropZone.before ? 0 : null,
                    bottom: zone == DropZone.after ? 0 : null,
                    child: IgnorePointer(
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.task, required this.width});
  final Task task;
  final double width;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: width.isFinite ? width : 320,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.accent.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(Icons.drag_indicator, size: 18, color: c.faint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                task.title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: c.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round mark that replaces the checkbox in select mode.
class SelectMark extends StatelessWidget {
  const SelectMark({super.key, required this.selected, this.size = 21});
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? c.accent : c.accent.withValues(alpha: 0),
        border: Border.all(color: selected ? c.accent : c.faint, width: 1.6),
      ),
      child: selected
          ? Icon(Icons.check, size: size * 0.62, color: Colors.white)
          : null,
    );
  }
}

// ─── Groups ─────────────────────────────────────────────────────────────────

/// Top-level rows of [tasks]: a subtask whose parent is also listed is shown under it instead.
List<Task> roots(List<Task> tasks) {
  final ids = tasks.map((t) => t.id).toSet();
  return tasks
      .where((t) => t.parentId == null || !ids.contains(t.parentId))
      .toList();
}

class GroupHeader extends StatelessWidget {
  const GroupHeader({
    super.key,
    required this.title,
    required this.count,
    required this.collapsed,
    required this.onToggle,
    this.color,
    this.danger = false,
    this.actions = const [],
    this.leading,
  });

  /// Before the chevron: a section's selection mark in select mode (L-S-8).
  final Widget? leading;
  final String title;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;
  final Color? color;
  final bool danger;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 4),
      child: Row(
        children: [
          ?leading,
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onToggle,
                behavior: HitTestBehavior.opaque,
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: collapsed ? -0.25 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: Icon(Icons.expand_more, size: 20, color: c.muted),
                    ),
                    const SizedBox(width: 6),
                    if (color != null) ...[
                      Dot(color!, size: 8),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Caps(
                        title,
                        trailing: '$count',
                        color: danger ? c.danger : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// A list of groups with collapsible headers, as the smart lists and filters show them.
class GroupedTaskList extends StatefulWidget {
  const GroupedTaskList({
    super.key,
    required this.groups,
    this.showProject = true,
    this.addTo,
    this.initialCollapsed = const {},
    this.reorderable = false,
    this.sliver = false,
  });

  /// PERF-1: as a lazy sliver that builds only the rows in view, each in [ContentWidth] (what
  /// [ListPage] shows); else a column of every row.
  final bool sliver;

  /// This list as a sliver (PERF-1).
  GroupedTaskList asSliver() => GroupedTaskList(
    key: key,
    groups: groups,
    showProject: showProject,
    addTo: addTo,
    initialCollapsed: initialCollapsed,
    reorderable: reorderable,
    sliver: true,
  );
  final List<TaskGroup> groups;
  final bool showProject;

  /// L-D-1: rows can be dragged to reorder (a smart list in manual order).
  final bool reorderable;

  /// Groups that start collapsed (Completed: This month and Older).
  final Set<String> initialCollapsed;

  /// When set, each group ends in "+ Add task" with these defaults.
  final ({String? projectId, String? sectionId, int? due})? addTo;

  @override
  State<GroupedTaskList> createState() => _GroupedTaskListState();
}

class _GroupedTaskListState extends State<GroupedTaskList> {
  late final _collapsed = {...widget.initialCollapsed};

  @override
  Widget build(BuildContext context) {
    final list = _build(context);
    return widget.reorderable
        ? TaskDragScope(reorderOnly: true, child: list)
        : list;
  }

  Widget _build(BuildContext context) {
    // The rows as cheap entries: a group's header, or a top-level task with its subtasks.
    final entries = <Object>[
      for (final g in widget.groups) ...[
        if (g.title.isNotEmpty) g,
        if (!_collapsed.contains(g.key))
          for (final t in roots(g.tasks)) (g.key, t),
      ],
    ];
    Widget entry(Object e) => switch (e) {
      TaskGroup g => GroupHeader(
        key: ValueKey('group/${g.key}'),
        title: g.title,
        count: g.tasks.length,
        collapsed: _collapsed.contains(g.key),
        danger: g.danger,
        color: g.color != null ? hex(g.color!) : null,
        onToggle: () => setState(
          () => _collapsed.contains(g.key)
              ? _collapsed.remove(g.key)
              : _collapsed.add(g.key),
        ),
      ),
      (String key, Task t) => TaskTile(
        key: ValueKey('$key/${t.id}'),
        task: t,
        showProject: widget.showProject,
      ),
      _ => const SizedBox.shrink(),
    };
    if (widget.sliver) {
      return SliverList.builder(
        itemCount: entries.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          final i = entries.indexWhere(
            (e) => switch (e) {
              TaskGroup g => key.value == 'group/${g.key}',
              (String k, Task t) => key.value == '$k/${t.id}',
              _ => false,
            },
          );
          return i < 0 ? null : i;
        },
        itemBuilder: (context, i) {
          final w = entry(entries[i]);
          return ContentRow(key: w.key, child: w);
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final e in entries) entry(e)],
    );
  }
}

/// B-7: a top-level open task in a project shown as a board.
bool _onBoard(AppStore store, Task t) =>
    t.projectId != null &&
    t.parentId == null &&
    !t.isCompleted &&
    store.project(t.projectId!)?.view == ProjectView.board;

/// B-7: "Move to column…": the project's columns, the current one marked; the move has Undo.
Future<void> moveToColumn(BuildContext context, Task t) async {
  final store = context.readStore;
  final sections = store.sectionsOf(t.projectId!);
  final choices = <(String?, String)>[
    (null, tr('No section')),
    for (final s in sections) (s.id, s.name),
  ];
  final picked = isPhone(context)
      ? await showActionSheet<(String?,)>(
          context,
          key: const ValueKey('column-picker'),
          title: tr('Move to column'),
          actions: [
            for (final (id, name) in choices)
              SheetAction(
                (id,),
                Icons.view_column_outlined,
                name,
                checked: t.sectionId == id,
              ),
          ],
        )
      : await showDialog<(String?,)>(
          context: context,
          builder: (ctx) => SimpleDialog(
            key: const ValueKey('column-picker'),
            title: Text(tr('Move to column')),
            children: [
              for (final (id, name) in choices)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, (id,)),
                  child: Row(
                    children: [
                      Expanded(child: Text(name)),
                      if (t.sectionId == id) const Icon(Icons.check, size: 18),
                    ],
                  ),
                ),
            ],
          ),
        );
  if (picked == null || picked.$1 == t.sectionId || !context.mounted) return;
  final before = store.bulkEdit([t], (_) {});
  store.moveToSection(t, t.projectId!, picked.$1);
  final undo = store.changedSince(before);
  final name = picked.$1 == null
      ? tr('No section')
      : store
            .sectionsOf(t.projectId!)
            .firstWhere((s) => s.id == picked.$1)
            .name;
  toast(
    context,
    tr('Moved to {{name}}', {'name': name}),
    action: tr('Undo'),
    onAction: () => store.restoreSnapshots(undo),
  );
}

/// L-S-4 on touch: in select mode the row's left gutter (about 60 px wide, the row's full height)
/// starts a paint selection after a 5 px vertical move, before the list can scroll; a tap there
/// toggles the row like a tap anywhere on it.
Widget _paintGutter(
  BuildContext context,
  SelectionController? selection,
  String id,
  Widget row,
) {
  if (selection == null) return row;
  return Stack(
    children: [
      row,
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: 60,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 5),
          ),
          child: GestureDetector(
            key: ValueKey('paint-gutter-$id'),
            behavior: HitTestBehavior.opaque,
            onTap: () => selection.toggle(id),
            onVerticalDragStart: (_) {
              selection.paintBegin(id);
              // L-S-9: used, so the hint has done its job.
              final store = context.readStore;
              if (!store.prefs.selectDragTipSeen) {
                store.setPrefs((p) => p.selectDragTipSeen = true);
              }
            },
            onVerticalDragUpdate: (d) =>
                paintSelectAt(context, d.globalPosition),
            onVerticalDragEnd: (_) => selection.paintEnd(),
            onVerticalDragCancel: selection.paintEnd,
          ),
        ),
      ),
    ],
  );
}

/// T-R-6, T-R-7: [title] beside [actionsRoom] and [meta] when that leaves the title at least half the width, else [meta]
/// under it, right-aligned. The meta always gets its natural width.
class _TitleMeta extends MultiChildRenderObjectWidget {
  _TitleMeta({
    required Widget title,
    required Widget meta,
    required Widget actions,
    required this.actionsRoom,
  }) : super(
         children: [
           title,
           // Shrinks only a meta wider than the whole row.
           FittedBox(
             fit: BoxFit.scaleDown,
             alignment: Alignment.topRight,
             child: meta,
           ),
           actions,
         ],
       );

  /// The width kept free left of the meta for the actions, shown or not.
  final double actionsRoom;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTitleMeta(actionsRoom);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderTitleMeta).actionsRoom = actionsRoom;
}

class _TitleMetaData extends ContainerBoxParentData<RenderBox> {}

class _RenderTitleMeta extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TitleMetaData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TitleMetaData> {
  _RenderTitleMeta(this._actionsRoom);
  static const _gap = 10.0, _below = 4.0;

  double _actionsRoom;
  set actionsRoom(double v) {
    if (v == _actionsRoom) return;
    _actionsRoom = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TitleMetaData) {
      child.parentData = _TitleMetaData();
    }
  }

  RenderBox get _title => firstChild!;
  RenderBox get _meta => childAfter(_title)!;
  RenderBox get _actions => lastChild!;

  /// The title's width beside the meta, or null when the meta goes under it.
  double? _beside(double w, double metaW) {
    if (metaW == 0) return math.max(0, w - _actionsRoom);
    final rest = w - _actionsRoom - metaW - _gap;
    return rest >= w / 2 ? rest : null;
  }

  Size _layout(BoxConstraints c, bool dry) {
    final w = c.maxWidth;
    final metaSize = dry
        ? _meta.getDryLayout(BoxConstraints(maxWidth: w))
        : (_meta..layout(BoxConstraints(maxWidth: w), parentUsesSize: true))
              .size;
    final beside = w.isFinite ? _beside(w, metaSize.width) : null;
    final tc = w.isFinite
        ? BoxConstraints.tightFor(width: beside ?? w)
        : const BoxConstraints();
    final titleSize = dry
        ? _title.getDryLayout(tc)
        : (_title..layout(tc, parentUsesSize: true)).size;
    if (!dry) {
      // The hover actions sit left of the meta, in the room kept for them (T-R-6).
      _actions.layout(
        BoxConstraints(maxWidth: w.isFinite ? w : double.infinity),
        parentUsesSize: true,
      );
      (_actions.parentData! as _TitleMetaData).offset = Offset(
        math.max(
          0,
          (w.isFinite ? w - metaSize.width : 0) - _actions.size.width,
        ),
        beside == null ? titleSize.height + _below : 0,
      );
      (_title.parentData! as _TitleMetaData).offset = Offset.zero;
      (_meta.parentData! as _TitleMetaData).offset = Offset(
        w.isFinite ? w - metaSize.width : 0,
        beside == null ? titleSize.height + _below : 0,
      );
    }
    return c.constrain(
      Size(
        w.isFinite ? w : math.max(titleSize.width, metaSize.width),
        beside == null
            ? titleSize.height + _below + metaSize.height
            : math.max(titleSize.height, metaSize.height),
      ),
    );
  }

  @override
  void performLayout() => size = _layout(constraints, false);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, true);

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _title.getMinIntrinsicWidth(height),
    _meta.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _title.getMaxIntrinsicWidth(height) +
      _actionsRoom +
      _gap +
      _meta.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _layout(BoxConstraints(maxWidth: width), true).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// L-S-8: a section's (or board column's) selection mark in select mode: marking it selects the
/// section with [taskIds]. Nothing outside select mode.
class SectionSelectMark extends StatelessWidget {
  const SectionSelectMark({
    super.key,
    required this.sectionId,
    required this.taskIds,
  });
  final String sectionId;
  final List<String> taskIds;

  @override
  Widget build(BuildContext context) {
    final sel = SelectionScope.of(context);
    if (sel == null || !sel.active) return const SizedBox.shrink();
    return Semantics(
      button: true,
      selected: sel.containsSection(sectionId),
      label: tr('Select section'),
      child: GestureDetector(
        key: ValueKey('section-select-$sectionId'),
        behavior: HitTestBehavior.opaque,
        onTap: () => sel.toggleSection(sectionId, taskIds),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 10, 0),
          child: SelectMark(
            selected: sel.containsSection(sectionId),
            size: isPhone(context) ? 26 : 21,
          ),
        ),
      ),
    );
  }
}
