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

String importWarningText(ImportWarning w) {
  final d = {'detail': w.detail};
  return switch (w.code) {
    'notTodoist' => tr(
      '“{{detail}}” is not a Todoist export and was skipped.',
      d,
    ),
    'recurrence' || 'repeat' => tr(
      'A repeat Atlas cannot follow was left out: “{{detail}}”.',
      d,
    ),
    'date' => tr(
      'A date that could not be read was left out: “{{detail}}”.',
      d,
    ),
    'deadline' => tr(
      'Tasks with both a date and a deadline keep only the date.',
    ),
    'duration' => tr('Durations in days were left out.'),
    'assignee' => tr('Assignees were left out.'),
    'projectNote' => tr('Project comments were left out.'),
    'timezone' => tr('Unknown time zone “{{detail}}”: its dates use yours.', d),
    'folder' => tr(
      'Folders are not kept: “{{detail}}”’s lists become plain projects.',
      d,
    ),
    'noTaskId' => tr('Rows without a task id were skipped.'),
    'missingParent' => tr(
      'Some subtasks lost a parent that was not in the file.',
    ),
    'reminders' => tr('Reminders were left out.'),
    'checklist' => tr('Checklist items stay in the task’s notes.'),
    _ => w.toString(),
  };
}

String _countsText(Map<String, int> c) {
  int n(String k) => c[k] ?? 0;
  return [
    trn('{{count}} task', '{{count}} tasks', n('tasks')),
    trn('{{count}} project', '{{count}} projects', n('projects')),
    trn('{{count}} section', '{{count}} sections', n('sections')),
    trn('{{count}} label', '{{count}} labels', n('labels')),
    if (n('comments') > 0)
      trn('{{count}} comment', '{{count}} comments', n('comments')),
    if (n('completed') > 0)
      trn(
        '{{count}} completed task',
        '{{count}} completed tasks',
        n('completed'),
      ),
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
      tr('{{app}} export', {'app': label}),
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
    toast(context, tr('That file is not a {{app}} export.', {'app': label}));
    return;
  }
  final c = context.c;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('import-preview'),
      title: Text(tr('Import from {{app}}', {'app': label})),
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
                  tr('Not carried over'),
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
    trn('Imported {{count}} item', 'Imported {{count}} items', n),
    action: n > 0 ? tr('Undo') : null,
    onAction: n > 0 ? store.undo : null,
  );
}
