import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/recurrence.dart';
import '../core/zoned_time.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'nav.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/pickers.dart';
import 'widgets/quick_add_field.dart';
import 'widgets/repeat_editor.dart';
import 'widgets/task_row.dart';
import 'screens/focus.dart' show formatFocused;
import 'widgets/recurring_edit.dart';
import 'screens/activity.dart' show TaskActivitySection;
import 'widgets/attachments.dart';
import 'widgets/reminders.dart';
import '../core/strings.dart';
import 'widgets/sheet.dart';

/// Opens a task: a dialog on wide screens (in two columns where they fit), a tall sheet on phones.
Future<void> showTaskDetail(
  BuildContext context,
  Task task,
) => openOnce(context, 'task:${task.id}', () {
  final wide = !isPhone(context);
  final nav = Nav.of(context);
  // Its own messenger: a toast raised in the detail (Undo) shows inside it, not under its barrier.
  Widget body(BuildContext ctx) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: Nav(
        current: nav.current,
        go: nav.go,
        openTask: nav.openTask,
        child: TaskDetail(taskId: task.id, wide: wide),
      ),
    ),
  );
  if (wide) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) => Dialog(
        // T-D-1b: a narrow window gives its width to the task.
        insetPadding: MediaQuery.sizeOf(ctx).width < 700
            ? const EdgeInsets.all(16)
            : const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020, maxHeight: 820),
          child: body(ctx),
        ),
      ),
    );
  }
  // T-D-P-1: phones show the detail as a tall sheet, pulled down to dismiss.
  return showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => SizedBox(
      key: const ValueKey('task-detail-sheet'),
      height: MediaQuery.sizeOf(ctx).height * 0.94,
      child: Scaffold(backgroundColor: Colors.transparent, body: body(ctx)),
    ),
  );
});

class TaskDetail extends StatefulWidget {
  const TaskDetail({super.key, required this.taskId, required this.wide});
  final String taskId;
  final bool wide;

  @override
  State<TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetail> {
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late final AppStore _store;

  // AC-1: the title and notes are saved when an edit is finished (Enter, leaving the field,
  // closing the detail), as one change: one Activity entry and one undo step, none per keystroke.
  final _titleFocus = FocusNode();
  final _notesFocus = FocusNode();

  // T-D-1b: keep the fields' state (drafts) when a resize changes the number of columns.
  final _mainKey = GlobalKey(), _propsKey = GlobalKey();
  static const _twoColumns = 800.0;
  // T-D-2: track which fields were edited locally so concurrent remote updates are reflected
  // while untouched and never overwritten on close.
  bool _dirtyTitle = false;
  bool _dirtyNotes = false;
  bool _syncing = false;
  late String _loadedTitle;
  late String _loadedNotes;

  @override
  void initState() {
    super.initState();
    _store = context.readStore;
    final t = _store.task(widget.taskId)!;
    _loadedTitle = t.title;
    _loadedNotes = t.notes;
    _title = TextEditingController(text: t.title)..addListener(_onTitleChanged);
    _notes = TextEditingController(text: t.notes)..addListener(_onNotesChanged);
    _titleFocus.addListener(_onBlur);
    _notesFocus.addListener(_onBlur);
  }

  void _onTitleChanged() {
    if (_syncing) return;
    _dirtyTitle = _title.text != _loadedTitle;
  }

  void _onNotesChanged() {
    if (_syncing) return;
    _dirtyNotes = _notes.text != _loadedNotes;
  }

  void _onBlur() {
    if (!_titleFocus.hasFocus && !_notesFocus.hasFocus) _commit();
  }

  /// T-D-2b: Esc in a text field leaves it (which saves the title and notes); the next Esc, with no
  /// field focused, closes the detail.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final focus = FocusManager.instance.primaryFocus;
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.escape ||
        focus?.context?.findAncestorStateOfType<EditableTextState>() == null) {
      return KeyEventResult.ignored;
    }
    focus!.unfocus();
    return KeyEventResult.handled;
  }

  /// Writes what was edited, if anything; an emptied title keeps the old one.
  void _commit() {
    if (!_dirtyTitle && !_dirtyNotes) return;
    final t = _store.task(widget.taskId);
    if (t == null || !_store.canEdit(t.projectId)) return;
    _save(
      _store,
      widget.taskId,
      title: _dirtyTitle ? _title.text : null,
      notes: _dirtyNotes ? _notes.text : null,
    );
    _dirtyTitle = false;
    _dirtyNotes = false;
    final updated = _store.task(widget.taskId);
    if (updated != null) {
      _loadedTitle = updated.title;
      _loadedNotes = updated.notes;
    }
  }

  static void _save(AppStore store, String id, {String? title, String? notes}) {
    if (title == null && notes == null) return;
    final t = store.task(id);
    if (t == null || t.deletedAt != null || !store.canEdit(t.projectId)) return;
    final newTitle = title != null && title.trim().isNotEmpty ? title : t.title;
    final newNotes = notes ?? t.notes;
    if (newTitle == t.title && newNotes == t.notes) return;
    store.updateTask(t, (x) {
      if (title != null) x.title = newTitle;
      if (notes != null) x.notes = newNotes;
    });
  }

  @override
  void dispose() {
    // Closing the detail finishes the edit; written after the tree settles.
    final t = _store.task(widget.taskId);
    final canSave = t != null && _store.canEdit(t.projectId);
    if (canSave && (_dirtyTitle || _dirtyNotes)) {
      final store = _store, id = widget.taskId;
      final title = _dirtyTitle ? _title.text : null;
      final notes = _dirtyNotes ? _notes.text : null;
      scheduleMicrotask(() => _save(store, id, title: title, notes: notes));
    }
    _titleFocus.dispose();
    _notesFocus.dispose();
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final t = store.task(widget.taskId);
    if (t == null || t.deletedAt != null) {
      return Center(
        child: EmptyState(
          icon: Icons.delete_outline,
          title: tr('This task was deleted'),
        ),
      );
    }
    // T-D-2: pull remote updates into untouched fields without clobbering local edits.
    if (t.title != _loadedTitle) {
      _loadedTitle = t.title;
      if (!_dirtyTitle && !_titleFocus.hasFocus && _title.text != t.title) {
        _syncing = true;
        _title.text = t.title;
        _syncing = false;
      }
    }
    if (t.notes != _loadedNotes) {
      _loadedNotes = t.notes;
      if (!_dirtyNotes && !_notesFocus.hasFocus && _notes.text != t.notes) {
        _syncing = true;
        _notes.text = t.notes;
        _syncing = false;
      }
    }
    // SH-8: a commenter reads and comments only.
    final readOnly = !store.canEdit(t.projectId);
    final project = store.project(t.projectId);

    final header = Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: [
          if (!widget.wide)
            IconBtn(
              icon: Icons.arrow_back,
              tooltip: tr('Back'),
              onTap: () => Navigator.pop(context),
            ),
          // N-15: long names are cut short on a narrow phone or with large text.
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Pill(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    color: c.selected,
                    onTap: readOnly
                        ? null
                        : () async {
                            final loc = await pickLocation(context);
                            if (loc != null) {
                              store.moveTask(
                                t,
                                projectId: loc.$1,
                                sectionId: loc.$2,
                              );
                            }
                          },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Dot(project != null ? hex(project.color) : c.faint),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            project?.name ?? tr('Inbox'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if (!readOnly) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.expand_more, size: 18, color: c.muted),
                        ],
                      ],
                    ),
                  ),
                ),
                if (t.parentId != null && store.task(t.parentId!) != null) ...[
                  Icon(Icons.chevron_right, size: 18, color: c.faint),
                  Flexible(
                    child: Pill(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Nav.of(context).openTask(store.task(t.parentId!)!);
                      },
                      child: Text(
                        store.task(t.parentId!)!.title,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Builder(
            builder: (ctx) => IconBtn(
              icon: Icons.more_horiz,
              tooltip: tr('More'),
              onTap: () {
                final box = ctx.findRenderObject() as RenderBox;
                showTaskMenu(
                  ctx,
                  t,
                  box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                );
              },
            ),
          ),
          if (widget.wide)
            IconBtn(
              icon: Icons.close,
              tooltip: tr('Close'),
              onTap: () => Navigator.pop(context),
            ),
        ],
      ),
    );

    final mainChildren = <Widget>[
      if (readOnly)
        Container(
          key: const Key('commenter-banner'),
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: c.hover,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            tr('You can comment in this project, but not edit it.'),
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TaskCheckbox(task: t, size: 26),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              controller: _title,
              readOnly: readOnly,
              maxLines: null,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: t.isCompleted ? c.faint : c.text,
                decoration: t.isCompleted ? TextDecoration.lineThrough : null,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: tr('Task title'),
                contentPadding: EdgeInsets.symmetric(vertical: 4),
              ),
              focusNode: _titleFocus,
              textInputAction: TextInputAction.done,
              onSubmitted: readOnly ? null : (_) => _commit(),
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),
      Text(tr('Notes'), style: TextStyle(color: c.muted, fontSize: 13)),
      const SizedBox(height: 8),
      TextField(
        controller: _notes,
        readOnly: readOnly,
        minLines: 3,
        maxLines: 12,
        style: const TextStyle(fontSize: 15, height: 1.5),
        decoration: InputDecoration(
          hintText: tr('Add notes…'),
          contentPadding: EdgeInsets.all(14),
        ),
        focusNode: _notesFocus,
      ),
      const SizedBox(height: 22),
      // ST-3: subtasks nest to any depth; each level has its own card.
      _SubtasksCard(task: t, readOnly: readOnly),
      const SizedBox(height: 20),
      // AT-1: attachments stay view-interactive for commenters (SH-8).
      TaskAttachmentsSection(task: t),
      const SizedBox(height: 20),
      // AC-2
      TaskActivitySection(task: t),
      const SizedBox(height: 20),
      Text(
        [
          tr('Created {{date}}', {'date': formatDateLong(t.createdAt)}),
          if (t.completedAt != null)
            tr('completed {{date}}, {{time}}', {
              'date': formatDateLong(t.completedAt!),
              'time': formatTime(t.completedAt!),
            }),
        ].join(' · '),
        style: TextStyle(color: c.faint, fontSize: 12.5),
      ),
    ];
    final main = Column(
      key: _mainKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: mainChildren,
    );
    Widget props({required bool embedded}) => _Properties(
      key: _propsKey,
      task: t,
      embedded: embedded,
      readOnly: readOnly,
    );

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Material(
        color: c.surface,
        child: Column(
          children: [
            header,
            Expanded(
              // T-D-1b: two columns only where both have room.
              child: LayoutBuilder(
                builder: (_, box) => widget.wide && box.maxWidth >= _twoColumns
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(
                                28,
                                24,
                                28,
                                28,
                              ),
                              children: [main],
                            ),
                          ),
                          Container(
                            width: 1,
                            color: c.divider,
                            margin: const EdgeInsets.symmetric(vertical: 24),
                          ),
                          SizedBox(width: 360, child: props(embedded: false)),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                        children: [
                          main,
                          const SizedBox(height: 12),
                          Divider(color: c.divider),
                          props(embedded: true),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubtasksCard extends StatelessWidget {
  const _SubtasksCard({required this.task, this.readOnly = false});
  final Task task;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final subs = store.subtasks(task.id);
    final done = subs.where((s) => s.isCompleted).length;
    final pct = subs.isEmpty ? 0.0 : done / subs.length;
    final phone = isPhone(context);
    final padH = phone
        ? const EdgeInsets.symmetric(horizontal: 20)
        : EdgeInsets.zero;
    return Container(
      padding: EdgeInsets.fromLTRB(phone ? 0 : 20, 16, phone ? 0 : 20, 8),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: padH,
            child: Row(
              children: [
                Icon(Icons.checklist, size: 19, color: c.muted),
                const SizedBox(width: 10),
                // N-15: cut short on a narrow phone with large text.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          tr('Subtasks'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$done/${subs.length}',
                        style: TextStyle(
                          color: c.faint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                if (subs.isNotEmpty)
                  Text(
                    '${(pct * 100).round()}%',
                    style: TextStyle(
                      color: c.accentText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          if (subs.isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: padH,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: pct),
                  duration: const Duration(milliseconds: 300),
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    backgroundColor: c.border,
                    color: c.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          for (final s in subs)
            Hover(
              cursor: SystemMouseCursors.click,
              builder: (ctx, h) => GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  Nav.of(context).openTask(s);
                },
                child: Padding(
                  padding: phone
                      ? const EdgeInsets.only(left: 8, right: 20)
                      : const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      if (phone)
                        TaskCheckbox(
                          task: s,
                          hitPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                        )
                      else ...[
                        TaskCheckbox(task: s),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Padding(
                          padding: phone
                              ? const EdgeInsets.symmetric(vertical: 10)
                              : EdgeInsets.zero,
                          child: Text(
                            s.title,
                            style: TextStyle(
                              fontSize: 15,
                              color: s.isCompleted ? c.faint : c.text,
                              decoration: s.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      if (store.subtasks(s.id).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.subdirectory_arrow_right,
                                size: 15,
                                color: c.faint,
                              ),
                              Text(
                                '${store.subtasks(s.id).where((x) => x.isCompleted).length}/${store.subtasks(s.id).length}',
                                key: ValueKey('nested-count-${s.id}'),
                                style: TextStyle(
                                  color: c.faint,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (h && !readOnly)
                        IconBtn(
                          icon: Icons.delete_outline,
                          size: 16,
                          tooltip: tr('Delete'),
                          onTap: () => deleteWithUndo(context, s),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (!readOnly) ...[
            Padding(
              padding: padH,
              child: Divider(color: c.border, height: 16),
            ),
            Padding(
              padding: padH,
              child: InlineAddTask(
                projectId: task.projectId,
                sectionId: task.sectionId,
                parentId: task.id,
                label: tr('Add a subtask'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Properties extends StatelessWidget {
  const _Properties({
    super.key,
    required this.task,
    this.embedded = false,
    this.readOnly = false,
  });
  final Task task;

  /// Inside the one-column detail's own scroll view, so it lays out at its full height.
  final bool embedded;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final t = task;

    Widget heading(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.muted),
          const SizedBox(width: 10),
          Text(text, style: TextStyle(color: c.muted, fontSize: 14)),
        ],
      ),
    );

    // N-22: a box that opens something is a button Tab reaches, named by its text.
    Widget box({Key? key, required Widget child, VoidCallback? onTap}) {
      Widget body(bool lit) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: lit ? c.hover : c.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.border),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontSize: 15),
          child: child,
        ),
      );
      if (onTap == null) return KeyedSubtree(key: key, child: body(false));
      return TapTarget(key: key, onTap: onTap, builder: (h, f) => body(h || f));
    }

    // SE-1b: the shared choice style.
    Widget chip(
      String label,
      bool selected,
      VoidCallback onTap, {
      IconData? icon,
      Color? iconColor,
    }) => ChoicePill(
      label: label,
      selected: selected,
      onTap: readOnly ? null : onTap,
      icon: icon,
      iconColor: iconColor,
    );

    Widget lockEdit(Widget child) =>
        readOnly ? ExcludeFocus(child: AbsorbPointer(child: child)) : child;

    final project = store.project(t.projectId);
    final section = store.section(t.sectionId);
    void setRule(String? r) => store.updateTask(t, (x) {
      x.recurrence = r == null
          ? null
          : (x.dueAt != null ? anchorMonthDay(r, x.dueAt!) : r);
      if (r != null && x.dueAt == null) x.dueAt = endOfDay(store.now);
    });

    return ListView(
      shrinkWrap: embedded,
      physics: embedded ? const NeverScrollableScrollPhysics() : null,
      padding: embedded
          ? const EdgeInsets.only(bottom: 28)
          : const EdgeInsets.fromLTRB(24, 10, 24, 28),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Caps(tr('Properties'), color: c.faint),
        ),
        heading(Icons.drive_file_move_outline, tr('Project')),
        box(
          onTap: readOnly
              ? null
              : () async {
                  final loc = await pickLocation(context);
                  if (loc != null) {
                    store.moveTask(t, projectId: loc.$1, sectionId: loc.$2);
                  }
                },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  project == null
                      ? tr('Inbox')
                      : section == null
                      ? project.name
                      : '${project.name} / ${section.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!readOnly)
                Icon(Icons.chevron_right, size: 18, color: c.faint),
            ],
          ),
        ),
        // SH-8: in a shared project, who does it.
        if (store.isShared(t.projectId)) ...[
          heading(Icons.person_outline, tr('Assignee')),
          box(
            key: const Key('assignee'),
            onTap: readOnly
                ? null
                : () async {
                    final picked = await pickAssignee(context, t);
                    if (picked != null) {
                      store.updateTask(
                        t,
                        (x) => x.assigneeId = picked.isEmpty ? null : picked,
                      );
                    }
                  },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t.assigneeId == null
                        ? tr('Unassigned')
                        : (t.assigneeId == store.actorId
                              ? tr('You')
                              : store.memberName(t.assigneeId!) ??
                                    tr('Someone')),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!readOnly)
                  Icon(Icons.chevron_right, size: 18, color: c.faint),
              ],
            ),
          ),
        ],
        heading(Icons.calendar_today_outlined, tr('Due date')),
        Row(
          children: [
            Expanded(
              child: box(
                onTap: readOnly
                    ? null
                    : () async {
                        final d = await pickDue(context, t.dueAt);
                        if (d != null && context.mounted) {
                          editScoped(context, t, (x) => x.dueAt = d.dueAt);
                        }
                      },
                child: Text(
                  t.dueAt == null ? tr('No date') : formatDateLong(t.dueAt!),
                  style: TextStyle(
                    color: t.dueAt != null && store.isOverdue(t)
                        ? c.danger
                        : null,
                  ),
                ),
              ),
            ),
            if (t.dueAt != null) ...[
              const SizedBox(width: 10),
              box(
                onTap: readOnly
                    ? null
                    : () async {
                        final cur = wallClockOf(t.dueAt!);
                        final tm = await showTimePicker(
                          context: context,
                          initialTime: isAllDay(t.dueAt!)
                              ? const TimeOfDay(hour: 9, minute: 0)
                              : TimeOfDay(hour: cur.hour, minute: cur.minute),
                        );
                        if (tm != null && context.mounted) {
                          editScoped(
                            context,
                            t,
                            (x) => x.dueAt = instantOfWallClock(
                              cur,
                              tm.hour,
                              tm.minute,
                            ),
                          );
                        }
                      },
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 17, color: c.muted),
                    const SizedBox(width: 8),
                    Text(
                      isAllDay(t.dueAt!) ? tr('Time') : formatTime(t.dueAt!),
                      style: TextStyle(
                        color: isAllDay(t.dueAt!) ? c.faint : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        if (t.dueAt != null && !readOnly) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              if (!isAllDay(t.dueAt!))
                chip(
                  tr('End of day'),
                  false,
                  () => editScoped(
                    context,
                    t,
                    (x) => x.dueAt = endOfDay(x.dueAt!),
                  ),
                ),
              chip(
                tr('Clear'),
                false,
                () => store.updateTask(t, (x) {
                  x.dueAt = null;
                  x.recurrence = null;
                }),
              ),
            ],
          ),
        ],
        // T-D-5: a start date with an optional time (23:59 = all day, as the due date) and Clear.
        heading(Icons.event_available_outlined, tr('Start date')),
        Row(
          children: [
            Expanded(
              child: box(
                key: const ValueKey('start-date'),
                onTap: readOnly
                    ? null
                    : () async {
                        final d = await pickDue(context, t.startAt);
                        if (d != null && context.mounted) {
                          editScoped(context, t, (x) => x.startAt = d.dueAt);
                        }
                      },
                child: Text(
                  t.startAt == null
                      ? tr('No date')
                      : formatDateLong(t.startAt!),
                ),
              ),
            ),
            if (t.startAt != null) ...[
              const SizedBox(width: 10),
              box(
                key: const ValueKey('start-time'),
                onTap: readOnly
                    ? null
                    : () async {
                        final cur = wallClockOf(t.startAt!);
                        final tm = await showTimePicker(
                          context: context,
                          initialTime: isAllDay(t.startAt!)
                              ? const TimeOfDay(hour: 9, minute: 0)
                              : TimeOfDay(hour: cur.hour, minute: cur.minute),
                        );
                        if (tm != null && context.mounted) {
                          editScoped(
                            context,
                            t,
                            (x) => x.startAt = instantOfWallClock(
                              cur,
                              tm.hour,
                              tm.minute,
                            ),
                          );
                        }
                      },
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 17, color: c.muted),
                    const SizedBox(width: 8),
                    Text(
                      isAllDay(t.startAt!)
                          ? tr('All day')
                          : formatTime(t.startAt!),
                      style: TextStyle(
                        color: isAllDay(t.startAt!) ? c.faint : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        if (t.startAt != null && !readOnly) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              if (!isAllDay(t.startAt!))
                chip(
                  tr('All day'),
                  false,
                  () => editScoped(
                    context,
                    t,
                    (x) => x.startAt = endOfDay(x.startAt!),
                  ),
                ),
              chip(
                tr('Clear start'),
                false,
                () => editScoped(context, t, (x) => x.startAt = null),
              ),
            ],
          ),
        ],
        // RM-1
        heading(Icons.notifications_none, tr('Reminder')),
        lockEdit(TaskReminderBox(task: t)),
        heading(Icons.outlined_flag, tr('Priority')),
        Row(
          children: [
            for (final p in [1, 2, 3, 4]) ...[
              Expanded(
                child: chip(
                  p == 4 ? tr('None') : 'P$p',
                  t.priority == p,
                  () => editScoped(context, t, (x) => x.priority = p),
                  icon: p == 4 ? null : Icons.outlined_flag,
                  iconColor: priorityColors[p],
                ),
              ),
              if (p != 4) const SizedBox(width: 8),
            ],
          ],
        ),
        heading(Icons.label_outline, tr('Labels')),
        _LabelsEditor(task: t, readOnly: readOnly),
        heading(Icons.hourglass_empty, tr('Estimate')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (min, label) in [
              (null, tr('None')),
              (15, tr('{{count}} min', {'count': 15})),
              (30, tr('{{count}} min', {'count': 30})),
              (45, tr('{{count}} min', {'count': 45})),
              (60, tr('{{count}} h', {'count': 1})),
              (120, tr('{{count}} h', {'count': 2})),
            ])
              chip(
                label,
                t.estimateMin == min,
                () => editScoped(context, t, (x) => x.estimateMin = min),
              ),
            if (!readOnly ||
                (t.estimateMin != null &&
                    ![15, 30, 45, 60, 120].contains(t.estimateMin)))
              chip(
                t.estimateMin != null &&
                        ![15, 30, 45, 60, 120].contains(t.estimateMin)
                    ? tr('{{count}} min', {'count': t.estimateMin})
                    : tr('Custom…'),
                t.estimateMin != null &&
                    ![15, 30, 45, 60, 120].contains(t.estimateMin),
                () async {
                  final v = await promptText(
                    context,
                    title: tr('Estimate in minutes'),
                    initial: '${t.estimateMin ?? ''}',
                    hint: '90',
                  );
                  final n = int.tryParse(v?.trim() ?? '');
                  if (n != null && n > 0 && context.mounted) {
                    editScoped(context, t, (x) => x.estimateMin = n);
                  }
                },
              ),
          ],
        ),
        // FO-3: time focused on this task, and a way to start.
        if (store.prefs.focusEnabled) ...[
          heading(Icons.timer_outlined, tr('Focus')),
          Row(
            children: [
              Expanded(
                child: Text(
                  () {
                    final ms = store.focus.focusedMs(taskId: t.id);
                    if (ms == 0) return tr('Nothing tracked yet');
                    return t.estimateMin != null
                        ? tr('Tracked {{time}} of {{count}} min estimated', {
                            'time': formatFocused(ms),
                            'count': t.estimateMin,
                          })
                        : tr('Tracked {{time}}', {'time': formatFocused(ms)});
                  }(),
                  key: const ValueKey('focus-tracked'),
                  style: TextStyle(color: c.muted),
                ),
              ),
              if (!t.isCompleted)
                TextButton.icon(
                  onPressed: () {
                    store.focus.start(t.id);
                    toast(
                      context,
                      tr('Focusing on “{{title}}”', {'title': t.title}),
                    );
                  },
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text(tr('Start focus')),
                ),
            ],
          ),
        ],
        heading(Icons.repeat, tr('Repeat')),
        lockEdit(
          RepeatEditor(
            rule: t.recurrence,
            onChanged: setRule,
            footer: t.recurrence != null && t.dueAt != null
                ? Text(
                    tr('Next: {{date}}', {
                      'date': formatDueRelative(
                        nextOccurrence(t.recurrence!, t.dueAt!, store.now) ??
                            t.dueAt!,
                        store.now,
                      ),
                    }),
                    style: TextStyle(color: c.faint, fontSize: 12.5),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

class _LabelsEditor extends StatefulWidget {
  const _LabelsEditor({required this.task, this.readOnly = false});
  final Task task;
  final bool readOnly;
  @override
  State<_LabelsEditor> createState() => _LabelsEditorState();
}

class _LabelsEditorState extends State<_LabelsEditor> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _add(String name) {
    final store = context.readStore;
    final n = name.trim().replaceFirst('@', '');
    if (n.isEmpty) return;
    final l = store.addLabel(n);
    if (!widget.task.labelIds.contains(l.id)) {
      store.updateTask(widget.task, (x) => x.labelIds = [...x.labelIds, l.id]);
    }
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final t = widget.task;
    final q = _ctrl.text.trim().toLowerCase();
    final suggestions = store.labels
        .where(
          (l) =>
              !t.labelIds.contains(l.id) &&
              (q.isEmpty || l.name.toLowerCase().contains(q)),
        )
        .take(6)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (t.labelIds.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final id in t.labelIds)
                  if (store.label(id) case final l?)
                    LabelPill(
                      name: l.name,
                      color: hex(l.color),
                      onRemove: widget.readOnly
                          ? null
                          : () => store.updateTask(
                              t,
                              (x) => x.labelIds = x.labelIds
                                  .where((i) => i != id)
                                  .toList(),
                            ),
                    ),
              ],
            ),
          ),
        if (!widget.readOnly) ...[
          TextField(
            controller: _ctrl,
            decoration: InputDecoration(hintText: tr('Add or create a label…')),
            onChanged: (_) => setState(() {}),
            onSubmitted: _add,
          ),
          if (suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final l in suggestions)
                    Pill(
                      onTap: () => _add(l.name),
                      color: c.raised,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add, size: 13, color: c.faint),
                          const SizedBox(width: 3),
                          Dot(hex(l.color), size: 7),
                          const SizedBox(width: 5),
                          Text(l.name),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// SH-8: the project's members to assign [t] to; '' unassigns, null cancels.
Future<String?> pickAssignee(BuildContext context, Task t) =>
    openOnce(context, 'pick-assignee', () {
      final store = context.readStore;
      final members = store
          .membersOf(t.projectId)
          .where((m) => m.role != 'commenter' || m.userId == t.assigneeId)
          .toList();
      return showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(tr('Assignee')),
          children: [
            SimpleDialogOption(
              key: const Key('assignee-none'),
              onPressed: () => Navigator.pop(ctx, ''),
              child: Text(tr('Unassigned')),
            ),
            for (final m in members)
              SimpleDialogOption(
                key: Key('assignee-${m.userId}'),
                onPressed: () => Navigator.pop(ctx, m.userId),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.userId == store.actorId
                            ? '${m.name} (${tr('You')})'
                            : m.name,
                      ),
                    ),
                    if (m.userId == t.assigneeId)
                      const Icon(Icons.check, size: 18),
                  ],
                ),
              ),
          ],
        ),
      );
    });
