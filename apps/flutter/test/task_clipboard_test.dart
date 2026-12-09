// Ported from packages/todo-core/src/taskClipboard.test.ts.

import 'package:atlas/core/task_clipboard.dart';
import 'package:atlas/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Task make({
  String title = 'Task',
  String notes = '',
  int priority = 4,
  int? dueAt,
  int? startAt,
  String? recurrence,
  int? estimateMin,
  String? projectId,
  String? sectionId,
}) => Task(
  id: 't',
  title: title,
  notes: notes,
  priority: priority,
  dueAt: dueAt,
  startAt: startAt,
  recurrence: recurrence, //
  estimateMin: estimateMin,
  projectId: projectId,
  sectionId: sectionId,
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  test(
    'emits a bare bullet for a title-only task',
    () => expect(
      serializeTasksForClipboard([make(title: 'Buy milk')]),
      '- Buy milk',
    ),
  );
  test(
    'indents the description under the title',
    () => expect(
      serializeTasksForClipboard([
        make(title: 'Buy milk', notes: 'Get the oat kind'),
      ]),
      '- Buy milk\n  Get the oat kind',
    ),
  );
  test(
    'indents every line and trims trailing blank lines',
    () => expect(
      serializeTasksForClipboard([make(title: 'Plan', notes: 'one\ntwo\n\n')]),
      '- Plan\n  one\n  two',
    ),
  );
  test('includes due, priority and project/section metadata', () {
    final out = serializeTasksForClipboard(
      [
        make(
          title: 'Report',
          priority: 2,
          dueAt: 1700000000000,
          projectId: 'p',
          sectionId: 's',
        ),
      ],
      ClipboardContext(
        formatDue: (_) => 'Jul 12',
        originOf: (_) => (project: 'Work', section: 'Todo'),
      ),
    );
    expect(out, '- Report (due Jul 12, p2, #Work/Todo)');
  });
  test('omits priority 4 and renders project-only origin', () {
    expect(
      serializeTasksForClipboard([
        make(title: 'Call', projectId: 'p'),
      ], ClipboardContext(originOf: (_) => (project: 'Health', section: null))),
      '- Call (#Health)',
    );
  });
  test('carries all metadata', () {
    final out = serializeTasksForClipboard(
      [
        make(
          title: 'Report',
          priority: 1,
          startAt: 1,
          dueAt: 2,
          recurrence: 'FREQ=WEEKLY;INTERVAL=2',
          estimateMin: 45,
        ),
      ],
      ClipboardContext(
        formatDue: (_) => 'Jul 12',
        formatStart: (_) => 'Jul 10',
        formatRecurrence: (_) => 'every 2 weeks',
        labelsOf: (_) => ['work', 'urgent'],
      ),
    );
    expect(
      out,
      '- Report (due Jul 12, start Jul 10, p1, every 2 weeks, ~45m, @work, @urgent)',
    );
  });
  test(
    'falls back to the raw rule',
    () => expect(
      serializeTasksForClipboard([make(title: 'R', recurrence: 'FREQ=DAILY')]),
      '- R (FREQ=DAILY)',
    ),
  );
  test(
    'joins multiple tasks',
    () => expect(
      serializeTasksForClipboard([
        make(title: 'A', notes: 'note a'),
        make(title: 'B'),
      ]),
      '- A\n  note a\n- B',
    ),
  );
}
