import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/quick_schedule.dart';
import '../../core/zoned_time.dart';
import '../../data/store.dart';
import '../theme.dart';
import 'common.dart';
import '../icons.dart';
import '../../core/project_tree.dart';
import '../../data/models.dart';
import '../../core/strings.dart';
import 'sheet.dart';

/// Result of [pickDue]: `clear` removes the date; otherwise [dueAt].
class DueChoice {
  const DueChoice(this.dueAt);
  final int? dueAt;
}

/// Quick options (Today, Tomorrow, Next week, …) plus a calendar and an optional time; a bottom
/// sheet on phones (QA-14).
Future<DueChoice?> pickDue(BuildContext context, int? current) =>
    openOnce(context, 'pick-due', () {
      if (isPhone(context)) {
        return showSheet<DueChoice>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => _DueDialog(current: current, sheet: true),
        );
      }
      return showDialog<DueChoice>(
        context: context,
        builder: (_) => _DueDialog(current: current),
      );
    });

class _DueDialog extends StatefulWidget {
  const _DueDialog({this.current, this.sheet = false});
  final int? current;
  final bool sheet;
  @override
  State<_DueDialog> createState() => _DueDialogState();
}

class _DueDialogState extends State<_DueDialog> {
  late DateTime _date;
  TimeOfDay? _time;

  @override
  void initState() {
    super.initState();
    final cur = widget.current;
    // TZ-1: the days and times shown and picked are the app's time zone's.
    final base = wallClockOf(cur ?? context.readStore.now);
    _date = DateTime(base.year, base.month, base.day);
    if (cur != null && !isAllDay(cur)) {
      _time = TimeOfDay(hour: base.hour, minute: base.minute);
    }
  }

  int _result(DateTime d, TimeOfDay? t) => t == null
      ? instantOfWallClock(d, defaultDueHour, defaultDueMinute)
      : instantOfWallClock(d, t.hour, t.minute);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = wallClockOf(context.readStore.now);
    final today = DateTime(now.year, now.month, now.day);
    // T-SW-7: the same days as the task menu and the swipe sheet.
    const icons = {
      QuickScheduleKey.today: Icons.wb_sunny_outlined,
      QuickScheduleKey.tomorrow: Icons.wb_twilight,
      QuickScheduleKey.weekend: Icons.weekend_outlined,
      QuickScheduleKey.nextWeek: Icons.next_week_outlined,
    };
    final labels = quickScheduleLabels;
    final quick = [
      for (final o in quickScheduleOptions(context.readStore.now))
        (labels[o.key]!, icons[o.key]!, wallClockOf(o.dueAt)),
    ];
    final body = Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        key: widget.sheet ? const ValueKey('due-sheet') : null,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, icon, d) in quick)
            Hover(
              cursor: SystemMouseCursors.click,
              builder: (_, h) => GestureDetector(
                onTap: () =>
                    Navigator.pop(context, DueChoice(_result(d, _time))),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    color: h ? c.selected : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: c.muted),
                      const SizedBox(width: 12),
                      Expanded(child: Text(label)),
                      Text(
                        capFirst(
                          '${weekdaysShortSun0[d.weekday % 7]} ${d.day} ${monthsShort[d.month - 1]}',
                        ),
                        style: TextStyle(color: c.faint, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Divider(height: 16),
          CalendarDatePicker(
            initialDate: _date,
            currentDate: today,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            onDateChanged: (d) => setState(() => _date = d),
          ),
          // N-15: wraps to a second line where the labels do not fit beside each other.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    icon: Icon(Icons.schedule, size: 16),
                    label: Text(
                      _time == null ? tr('Add time') : _time!.format(context),
                    ),
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime:
                            _time ?? const TimeOfDay(hour: 9, minute: 0),
                      );
                      if (t != null) setState(() => _time = t);
                    },
                  ),
                  if (_time != null)
                    IconBtn(
                      icon: Icons.close,
                      tooltip: tr('End of day'),
                      onTap: () => setState(() => _time = null),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.current != null)
                    TextButton(
                      onPressed: () =>
                          Navigator.pop(context, const DueChoice(null)),
                      child: Text(
                        tr('Clear'),
                        style: TextStyle(color: c.danger),
                      ),
                    ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      DueChoice(_result(_date, _time)),
                    ),
                    child: Text(tr('Set')),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    if (widget.sheet) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(child: body),
        ),
      );
    }
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(width: 360, child: body),
    );
  }
}

/// QA-14: priority as a bottom sheet; 4 is "No priority".
Future<int?> pickPrioritySheet(BuildContext context, int? current) => openOnce(
  context,
  'pick-priority',
  () => showActionSheet<int>(
    context,
    key: const ValueKey('priority-sheet'),
    title: tr('Priority'),
    actions: [
      for (final p in [1, 2, 3, 4])
        SheetAction(
          p,
          p == 4 ? Icons.outlined_flag : Icons.flag,
          p == 4 ? tr('No priority') : tr('Priority {{n}}', {'n': p}),
          color: priorityColors[p],
          checked: current == p,
        ),
    ],
  ),
);

/// Inbox, or a project and optionally one of its sections. Returns (projectId, sectionId) or null.
/// On phones a bottom sheet, which can also make a new project typed in place (QA-14, L-S-7).
Future<(String?, String?)?> pickLocation(
  BuildContext context, {
  String? title,
}) => openOnce(context, 'pick-location', () {
  final heading = title ?? tr('Move to');
  if (isPhone(context)) {
    return showSheet<(String?, String?)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _LocationSheet(title: heading),
    );
  }
  final store = context.readStore;
  final c = context.c;
  Widget row(
    BuildContext ctx,
    Widget icon,
    String text,
    (String?, String?) value, {
    double indent = 0,
  }) => Hover(
    cursor: SystemMouseCursors.click,
    builder: (_, h) => GestureDetector(
      onTap: () => Navigator.pop(ctx, value),
      child: Container(
        padding: EdgeInsets.fromLTRB(10 + indent, 9, 10, 9),
        decoration: BoxDecoration(
          color: h ? c.selected : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    ),
  );
  return showDialog<(String?, String?)>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        heading,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      content: SizedBox(
        width: 380,
        child: ListView(
          shrinkWrap: true,
          children: [
            row(
              ctx,
              Icon(Icons.inbox_outlined, size: 18, color: c.muted),
              tr('Inbox'),
              (null, null),
            ),
            for (final p in store.activeProjects) ...[
              row(
                ctx,
                Icon(iconFor(p.icon), size: 18, color: hex(p.color)),
                p.name,
                (p.id, null),
              ),
              for (final s in store.sectionsOf(p.id))
                row(
                  ctx,
                  Icon(
                    Icons.subdirectory_arrow_right,
                    size: 16,
                    color: c.faint,
                  ),
                  s.name,
                  (p.id, s.id),
                  indent: 22,
                ),
            ],
          ],
        ),
      ),
    ),
  );
});

class _LocationSheet extends StatefulWidget {
  const _LocationSheet({required this.title});
  final String title;
  @override
  State<_LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends State<_LocationSheet> {
  bool _creating = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final p = context.readStore.addProject(name);
    Navigator.pop(context, (p.id, null));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    Widget row(
      Widget icon,
      String text,
      (String?, String?) value, {
      double indent = 0,
    }) => ListTile(
      minTileHeight: 48,
      contentPadding: EdgeInsets.only(left: 20 + indent, right: 20),
      leading: icon,
      title: Text(text, style: const TextStyle(fontSize: 16)),
      onTap: () => Navigator.pop(context, value),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          key: const ValueKey('location-sheet'),
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_creating)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('new-project-name'),
                        controller: _name,
                        autofocus: true,
                        decoration: InputDecoration(
                          hintText: tr('Project name'),
                        ),
                        onSubmitted: (_) => _create(),
                      ),
                    ),
                    TextButton(onPressed: _create, child: Text(tr('Create'))),
                  ],
                ),
              )
            else
              ListTile(
                key: const ValueKey('new-project'),
                minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Icon(Icons.add, color: c.accent),
                title: Text(
                  tr('New project'),
                  style: TextStyle(fontSize: 16, color: c.accentText),
                ),
                onTap: () => setState(() => _creating = true),
              ),
            row(Icon(Icons.inbox_outlined, color: c.muted), tr('Inbox'), (
              null,
              null,
            )),
            for (final p in store.activeProjects) ...[
              row(Icon(iconFor(p.icon), color: hex(p.color)), p.name, (
                p.id,
                null,
              )),
              for (final s in store.sectionsOf(p.id))
                row(
                  Icon(
                    Icons.subdirectory_arrow_right,
                    size: 18,
                    color: c.faint,
                  ),
                  s.name,
                  (p.id, s.id),
                  indent: 22,
                ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// The swatches every colour choice uses.
class ColorChoice extends StatelessWidget {
  const ColorChoice({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final col in projectColors)
        GestureDetector(
          onTap: () => onChanged(col),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: hex(col),
                shape: BoxShape.circle,
                border: Border.all(
                  color: col == value ? context.c.text : Colors.transparent,
                  width: 2,
                ),
              ),
              child: col == value
                  ? const Icon(Icons.check, size: 15, color: Colors.white)
                  : null,
            ),
          ),
        ),
    ],
  );
}

/// New/edit project dialog.
/// Creates or edits a project, or with [folder] a folder (PF-1); [parentId] preselects the folder
/// a new one goes in.
Future<void> editProjectDialog(
  BuildContext context, {
  String? projectId,
  bool folder = false,
  String? parentId,
}) async {
  final store = context.readStore;
  final p = store.project(projectId);
  final isFolder = p?.isFolder ?? folder;
  final name = TextEditingController(text: p?.name ?? '');
  var color =
      p?.color ?? projectColors[store.projects.length % projectColors.length];
  var icon = p?.icon ?? (isFolder ? 'folder' : 'hash');
  var parent = p?.parentId ?? parentId;
  final blocked = p == null
      ? <String>{}
      : {p.id, ...projectDescendantIds(store.projects, p.id)};
  final folders = [
    for (final r in store.projectRows(expandAll: true))
      if (r.project.isFolder && !blocked.contains(r.project.id)) r,
  ];
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(
          isFolder
              ? (p == null ? tr('New folder') : tr('Edit folder'))
              : (p == null ? tr('New project') : tr('Edit project')),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: isFolder ? tr('Folder name') : tr('Project name'),
                ),
                onSubmitted: (_) => Navigator.pop(ctx, true),
              ),
              if (folders.isNotEmpty) ...[
                const SizedBox(height: 16),
                Caps(tr('Folder')),
                DropdownButton<String?>(
                  key: const ValueKey('project-folder'),
                  isExpanded: true,
                  value: folders.any((r) => r.project.id == parent)
                      ? parent
                      : null,
                  onChanged: (v) => set(() => parent = v),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(tr('No folder')),
                    ),
                    for (final r in folders)
                      DropdownMenuItem<String?>(
                        value: r.project.id,
                        child: Padding(
                          padding: EdgeInsets.only(left: 14.0 * r.depth),
                          child: Text(
                            r.project.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Caps(tr('Colour')),
              const SizedBox(height: 10),
              ColorChoice(value: color, onChanged: (v) => set(() => color = v)),
              const SizedBox(height: 16),
              Caps(tr('Icon')),
              const SizedBox(height: 10),
              IconChoice(
                value: icon,
                color: hex(color),
                onChanged: (v) => set(() => icon = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(p == null ? tr('Create') : tr('Save')),
          ),
        ],
      ),
    ),
  );
  if (saved != true || name.text.trim().isEmpty) return;
  if (p == null) {
    final created = store.addProject(
      name.text.trim(),
      color: color,
      parentId: parent,
      folder: isFolder,
    );
    if (icon != created.icon) {
      store.updateProject(created, (x) => x.icon = icon);
    }
  } else {
    store.updateProject(
      p,
      (x) => x
        ..name = name.text.trim()
        ..color = color
        ..icon = icon,
    );
    if (parent != p.parentId) store.moveProject(p, parent);
  }
}

/// PF-3: asks which folder [p] goes in and moves it there, with Undo.
Future<void> moveToFolder(BuildContext context, Project p) async {
  final store = context.readStore;
  final blocked = {p.id, ...projectDescendantIds(store.projects, p.id)};
  final folders = [
    for (final r in store.projectRows(expandAll: true))
      if (r.project.isFolder && !blocked.contains(r.project.id)) r,
  ];
  final picked = await showDialog<({String? id})>(
    context: context,
    builder: (ctx) => SimpleDialog(
      key: const ValueKey('folder-picker'),
      title: Text(tr('Move “{{name}}” to', {'name': p.name})),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, (id: null)),
          child: Row(
            children: [
              const Icon(Icons.vertical_align_top, size: 18),
              const SizedBox(width: 10),
              Text(
                p.parentId == null ? '${tr('No folder')} ✓' : tr('No folder'),
              ),
            ],
          ),
        ),
        for (final r in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, (id: r.project.id)),
            child: Padding(
              padding: EdgeInsets.only(left: 14.0 * r.depth),
              child: Row(
                children: [
                  Icon(
                    iconFor(r.project.icon, fallback: Icons.folder_outlined),
                    size: 18,
                    color: hex(r.project.color),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      r.project.id == p.parentId
                          ? '${r.project.name} ✓'
                          : r.project.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (folders.isEmpty)
          Padding(
            padding: EdgeInsets.all(24),
            child: Text(tr('No folders yet: create one under Projects.')),
          ),
      ],
    ),
  );
  if (picked == null || picked.id == p.parentId || !context.mounted) return;
  if (store.moveProject(p, picked.id)) {
    toast(
      context,
      picked.id == null
          ? tr('Moved out of its folder')
          : tr('Moved to “{{name}}”', {'name': store.project(picked.id)!.name}),
      action: tr('Undo'),
      onAction: store.undo,
    );
  }
}

/// PF-3: a folder's actions (the Projects screen's ⋯ and the phone menu's long press).
List<(IconData, String, VoidCallback, bool)> folderActions(
  BuildContext context,
  Project f,
) {
  final store = context.readStore;
  final inside = projectDescendantIds(store.projects, f.id).length;
  return [
    (
      Icons.add,
      tr('New project here'),
      () => editProjectDialog(context, parentId: f.id),
      false,
    ),
    (
      Icons.create_new_folder_outlined,
      tr('New folder here'),
      () => editProjectDialog(context, folder: true, parentId: f.id),
      false,
    ),
    (
      Icons.edit_outlined,
      tr('Edit folder'),
      () => editProjectDialog(context, projectId: f.id),
      false,
    ),
    (
      Icons.drive_file_move_outline,
      tr('Move to folder…'),
      () => moveToFolder(context, f),
      false,
    ),
    (
      Icons.archive_outlined,
      tr('Archive'),
      () => store.updateProject(f, (x) => x.archivedAt = store.now),
      false,
    ),
    (
      Icons.delete_outline,
      tr('Delete'),
      () async {
        if (await confirm(
          context,
          title: tr('Delete folder?'),
          message: inside == 0
              ? tr('“{{name}}” will be deleted.', {'name': f.name})
              : trn(
                  '“{{name}}”, the {{count}} item in it and all their tasks will be deleted.',
                  '“{{name}}”, the {{count}} items in it and all their tasks will be deleted.',
                  inside,
                  {'name': f.name},
                ),
        )) {
          store.deleteProject(f);
        }
      },
      true,
    ),
  ];
}
