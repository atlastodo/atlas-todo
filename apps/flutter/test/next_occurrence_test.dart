// T-R-4: completing a recurring task makes its next occurrence, the same one on every device.

import 'dart:convert';
import 'dart:io';

import 'package:atlas/core/derived_id.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/zones.dart';
import 'sync_engine_test.dart' show FakeApi, FakeServer, device, emptyStore;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => TimeZoneRules.current = const LocalZone());

  test('T-R-4: the derived ids are the ones the CLI makes', () {
    final f = jsonDecode(
      File('../../test-vectors/next_occurrence_vectors.json')
          .readAsStringSync(),
    ) as Map;
    for (final v in (f['vectors'] as List).cast<Map>()) {
      expect(nextOccurrenceId(v['task'] as String), v['next']);
      expect(
        nextReminderId(v['next'] as String, v['reminder'] as String),
        v['next_reminder'],
      );
    }
  });

  group('on two devices', () {
    late AppStore a, b;
    late SyncEngine ea, eb;
    setUp(() {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      a = emptyStore();
      b = emptyStore();
      ea = device(a, FakeApi(srv), ring);
      eb = device(b, FakeApi(srv), ring);
    });

    test('T-R-4: both completing the task offline makes one next occurrence, with one reminder', () async {
      final t = a.addTask(
        title: 'Water',
        dueAt: a.now + 3600000,
        recurrence: 'FREQ=DAILY',
      );
      a.setReminder(t, offsetMin: 10);
      await ea.sync();
      await eb.sync();
      a.toggleTask(a.task(t.id)!);
      b.toggleTask(b.task(t.id)!);
      await ea.sync();
      await eb.sync();
      await ea.sync();
      for (final s in [a, b]) {
        expect(s.tasks, hasLength(2));
        final next = s.tasks.singleWhere((x) => !x.isCompleted);
        expect(s.reminderOf(next.id)!.offsetMinBeforeDue, 10);
        expect(s.reminders, hasLength(2));
      }
    });

    test('HI-8: Undo works on the data as it is after a sync round came in between', () async {
      final t = a.addTask(
        title: 'Water',
        dueAt: a.now + 3600000,
        recurrence: 'FREQ=DAILY',
      );
      final gone = a.addTask(title: 'Keep me');
      final note = a.addComment(t, 'Use the blue can');
      await ea.sync();
      await eb.sync();

      // B acts; A's change arrives before B presses Undo.
      final done = b.task(t.id)!;
      final spawned = b.toggleTask(done);
      final removed = b.deleteTask(b.task(gone.id)!);
      final comment = b.comments.singleWhere((c) => c.id == note.id);
      b.deleteComment(comment);
      final before = b.bulkEdit([done], (x) => x.priority = 1);
      final undo = b.changedSince(before);
      a.updateTask(a.task(t.id)!, (x) => x.title = 'Water the ferns');
      await ea.sync();
      await eb.sync();

      b.restoreSnapshots(undo);
      b.deleteComment(comment, deleted: false);
      b.restoreTasks(removed);
      b.undoToggle(done, spawned);
      await eb.sync();
      await ea.sync();
      for (final s in [a, b]) {
        expect(s.liveTasks.map((x) => x.title).toSet(), {
          'Water the ferns',
          'Keep me',
        });
        expect(s.task(t.id)!.isCompleted, isFalse);
        expect(s.task(t.id)!.priority, 4);
        expect(s.commentsOn(t.id).single.body, 'Use the blue can');
      }

      // Undone, it can be completed again.
      b.toggleTask(b.task(t.id)!);
      await eb.sync();
      await ea.sync();
      expect(a.liveTasks.where((x) => x.title == 'Water the ferns'), [
        isA<Object>(),
        isA<Object>(),
      ]);
    });
  });

  test('T-R-4: start and a timed reminder keep their time of day across a clock change; a removed reminder stays away', () {
    TimeZoneRules.current = zone('Europe/Copenhagen');
    int at(int day, int hour) =>
        makeInstant(DateTime.now().year + 1, 9, day, hour, 0, 0);
    // The last Sunday of October is within a week of the 25th; a monthly rule crosses it.
    final s = emptyStore();
    final t = s.addTask(
      title: 'Rent',
      dueAt: at(10, 12),
      recurrence: 'FREQ=MONTHLY',
    );
    s.updateTask(t, (x) => x.startAt = at(9, 8));
    s.removeReminder(s.setReminder(t, offsetMin: 5));
    s.setReminder(t, at: at(10, 9));
    final next = s.toggleTask(t)!;
    ZonedParts p(int ms) => zonedParts(ms);
    expect([p(next.dueAt!).month, p(next.dueAt!).day], [10, 10]);
    expect([p(next.startAt!).day, p(next.startAt!).hour], [9, 8]);
    final r = s.reminders.singleWhere((r) => r.taskId == next.id);
    expect([p(r.at!).month, p(r.at!).day, p(r.at!).hour], [10, 10, 9]);
  });

  test('T-M-3: Skip occurrence moves the start and a timed reminder at the same time of day; Undo puts them back', () {
    TimeZoneRules.current = zone('Europe/Copenhagen');
    int at(int month, int day, int hour) =>
        makeInstant(DateTime.now().year + 1, month, day, hour, 0, 0);
    final s = emptyStore();
    final t = s.addTask(
      title: 'Rent',
      dueAt: at(9, 10, 12),
      recurrence: 'FREQ=MONTHLY',
    );
    s.updateTask(t, (x) => x.startAt = at(9, 9, 8));
    s.setReminder(t, at: at(9, 10, 9));
    final before = s.bulkEdit([t], (_) {});
    final moved = s.skipOccurrence(t)!;
    List<int?> state() => [
      s.task(t.id)!.dueAt,
      s.task(t.id)!.startAt,
      s.reminderOf(t.id)!.at,
    ];
    // Months count from 0: October to November, past the clock change.
    expect(state(), [at(10, 10, 12), at(10, 9, 8), at(10, 10, 9)]);
    s.undoSkip(s.changedSince(before), moved);
    expect(state(), [at(9, 10, 12), at(9, 9, 8), at(9, 10, 9)]);
  });

  test('T-R-4: completing again keeps the next occurrence there is, and makes a deleted one anew', () {
    final s = emptyStore();
    final t = s.addTask(
      title: 'Water',
      dueAt: s.now + 3600000,
      recurrence: 'FREQ=DAILY',
    );
    final next = s.toggleTask(t)!;
    s.updateTask(next, (x) => x.title = 'Renamed');
    s.toggleTask(t); // reopened
    s.toggleTask(t);
    expect(s.tasks.map((x) => x.title), ['Water', 'Renamed']);

    s.deleteTask(next);
    s.toggleTask(t);
    s.toggleTask(t);
    expect(s.liveTasks.map((x) => x.title), ['Water', 'Water']);
    expect(s.trash, isEmpty);
  });
}
