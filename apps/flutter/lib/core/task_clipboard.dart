// Tasks as a readable clipboard block, after packages/todo-core/src/taskClipboard.ts (Atlas Todo,
// AGPL-3.0-only): one `- title (metadata)` line per task, notes indented beneath.

import '../data/models.dart';

class ClipboardContext {
  const ClipboardContext({
    this.originOf,
    this.formatDue,
    this.formatStart,
    this.formatRecurrence,
    this.labelsOf,
  });
  final ({String? project, String? section})? Function(Task t)? originOf;
  final String Function(int ms)? formatDue;
  final String Function(int ms)? formatStart;
  final String Function(String rule)? formatRecurrence;
  final List<String> Function(Task t)? labelsOf;
}

String serializeTasksForClipboard(
  List<Task> tasks, [
  ClipboardContext ctx = const ClipboardContext(),
]) => [for (final t in tasks) ..._lines(t, ctx)].join('\n');

List<String> _lines(Task t, ClipboardContext ctx) {
  final out = ['- ${t.title}${_meta(t, ctx)}'];
  final notes = t.notes.trim();
  if (notes.isNotEmpty) {
    for (final l in notes.split('\n')) {
      out.add('  $l');
    }
  }
  return out;
}

String _iso(int ms) => DateTime.fromMillisecondsSinceEpoch(
  ms,
  isUtc: true,
).toIso8601String().substring(0, 10);

String _meta(Task t, ClipboardContext ctx) {
  final parts = <String>[];
  if (t.dueAt != null) parts.add('due ${(ctx.formatDue ?? _iso)(t.dueAt!)}');
  if (t.startAt != null) {
    parts.add(
      'start ${(ctx.formatStart ?? ctx.formatDue ?? _iso)(t.startAt!)}',
    );
  }
  if (t.priority < 4) parts.add('p${t.priority}');
  if (t.recurrence != null && t.recurrence!.isNotEmpty) {
    parts.add(ctx.formatRecurrence?.call(t.recurrence!) ?? t.recurrence!);
  }
  if (t.estimateMin != null) parts.add('~${t.estimateMin}m');
  for (final l in ctx.labelsOf?.call(t) ?? const <String>[]) {
    parts.add('@$l');
  }
  final o = ctx.originOf?.call(t);
  if (o != null) {
    if (o.project != null && o.section != null) {
      parts.add('#${o.project}/${o.section}');
    } else if (o.project != null) {
      parts.add('#${o.project}');
    } else if (o.section != null) {
      parts.add('#${o.section}');
    }
  }
  return parts.isEmpty ? '' : ' (${parts.join(', ')})';
}
