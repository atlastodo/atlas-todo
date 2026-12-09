// IM-1/IM-2: importing a Todoist CSV or backup zip, or a TickTick CSV (after ImportTodoist.tsx and
// ImportTicktick.tsx): pick the file, see what it holds and what cannot come along, then merge it
// as one undoable change.

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/iana_zone.dart';
import '../../core/importers.dart';
import '../../core/zoned_time.dart';
import '../../data/store.dart';
import '../../data/transfer.dart';
import '../file_io.dart';
import '../theme.dart';
import 'common.dart';
import '../../core/strings.dart';

enum ImportSource { todoist, ticktick }

String importWarningText(ImportWarning w) => switch (w.code) {
  'notTodoist' => '“${w.detail}” is not a Todoist export and was skipped.',
  'recurrence' => 'A repeat Atlas cannot follow was left out: “${w.detail}”.',
  'date' => 'A date that could not be read was left out: “${w.detail}”.',
  'deadline' => 'Tasks with both a date and a deadline keep only the date.',
  'duration' => 'Durations in days were left out.',
  'assignee' => 'Assignees were left out.',
  'projectNote' => 'Project comments were left out.',
  'timezone' => 'Unknown time zone “${w.detail}”: its dates use yours.',
  'folder' =>
    'Folders are not kept: “${w.detail}”’s lists become plain projects.',
  'noTaskId' => 'Rows without a task id were skipped.',
  'missingParent' => 'Some subtasks lost a parent that was not in the file.',
  'repeat' => 'A repeat Atlas cannot follow was left out: “${w.detail}”.',
  'reminders' => 'Reminders were left out.',
  'checklist' => 'Checklist items stay in the task’s notes.',
  _ => w.toString(),
};

String _countsText(Map<String, int> c) {
  String n(String k, String one, String many) =>
      c[k] == 1 ? '1 $one' : '${c[k] ?? 0} $many';
  return [
    n('tasks', 'task', 'tasks'),
    n('projects', 'project', 'projects'),
    n('sections', 'section', 'sections'),
    n('labels', 'label', 'labels'),
    if ((c['comments'] ?? 0) > 0) n('comments', 'comment', 'comments'),
    if ((c['completed'] ?? 0) > 0)
      n('completed', 'completed task', 'completed tasks'),
  ].join(' · ');
}

/// Converts a picked file; throws [ImportFailure] for one that is not from [source].
ImportResult convertImport(
  ImportSource source,
  String name,
  List<int> bytes, {
  required String userId,
  TimeZoneRules? zone,
  int? now,
}) {
  TimeZoneRules? named(String n) => isValidZoneName(n) ? zoneByName(n) : null;
  return switch (source) {
    ImportSource.todoist => todoistToBundle(
      readTodoistFiles(name, bytes),
      userId: userId,
      zone: zone,
      zoneByName: named,
      now: now,
    ),
    ImportSource.ticktick => ticktickToBundle(
      utf8.decode(bytes, allowMalformed: true),
      userId: userId,
      zone: zone,
      zoneByName: named,
      now: now,
    ),
  };
}

Future<void> importFromOtherApp(
  BuildContext context,
  ImportSource source,
) async {
  final store = context.readStore;
  final label = source == ImportSource.todoist ? 'Todoist' : 'TickTick';
  ({String name, List<int> bytes})? file;
  try {
    file = await fileIo.openBytes(
      source == ImportSource.todoist ? const ['csv', 'zip'] : const ['csv'],
      '$label export',
    );
  } on UnsupportedError {
    if (context.mounted) {
      toast(context, tr('Opening files is not available here.'));
    }
    return;
  }
  if (file == null || !context.mounted) return;
  final ImportResult r;
  try {
    r = convertImport(
      source,
      file.name,
      file.bytes,
      userId: store.actor,
      zone: TimeZoneRules.current,
      now: store.now,
    );
  } on ImportFailure {
    toast(context, 'That file is not a $label export.');
    return;
  }
  final c = context.c;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('import-preview'),
      title: Text('Import from $label'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_countsText(r.counts), key: const ValueKey('import-counts')),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Importing the same file again updates these instead of adding copies.',
                ),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              if (r.warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Not carried over',
                  style: TextStyle(color: c.muted, fontWeight: FontWeight.w600),
                ),
                for (final w in r.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '• ${importWarningText(w)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Import')),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final n = importBundle(store, r.bundle);
  toast(
    context,
    n == 1 ? 'Imported 1 item' : 'Imported $n items',
    action: n > 0 ? 'Undo' : null,
    onAction: n > 0 ? store.undo : null,
  );
}
