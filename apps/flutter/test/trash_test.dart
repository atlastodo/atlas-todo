// L-6: Recently deleted holds every kind for 30 days, with what goes with each.

import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

const day = Duration.millisecondsPerDay;

void main() {
  testWidgets(
    'L-6: a project goes to the trash with its sections and tasks, and comes back with them',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addProject('Garden');
      final s = store.addSection(p.id, 'Beds');
      final t = store.addTask(title: 'Weed', projectId: p.id, sectionId: s.id);
      store.deleteProject(p);
      expect(store.projects, isEmpty);
      expect(store.sections, isEmpty);
      expect(store.liveTasks, isEmpty);
      expect(store.trashItems.map((i) => (i.kind, i.name)), [
        (TrashKind.project, 'Garden'),
      ]);
      expect(store.activities.map((a) => a.kind), contains('project_deleted'));
      expect(store.task(t.id)!.deletedAt, isNull, reason: 'read-time');

      store.restoreItem(TrashKind.project, p.id);
      expect(store.projects.single.name, 'Garden');
      expect(store.sectionsOf(p.id).single.name, 'Beds');
      expect(store.liveTasks.single.title, 'Weed');
      expect(store.trashItems, isEmpty);
      // AC-1: put back within a minute, the deletion's entry is taken back.
      expect(
        store.activities.map((a) => a.kind),
        isNot(contains('project_deleted')),
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('L-6: every kind is listed, newest first, and restores', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final p = store.addProject('Home');
    final s = store.addSection(p.id, 'Kitchen');
    final l = store.addLabel('urgent');
    final f = store.addFilter('Hot', 'p1', '#ef4444');
    final h = store.addHabit('Read', '#22c55e');
    final t = store.addTask(title: 'Call', labelIds: [l.id]);
    for (final delete in <void Function()>[
      () => store.deleteSection(s),
      () => store.deleteLabel(l),
      () => store.deleteFilter(f),
      () => store.deleteHabit(h),
      () => store.deleteTask(t),
    ]) {
      delete();
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(store.trashItems.map((i) => i.kind), [
      TrashKind.task,
      TrashKind.habit,
      TrashKind.filter,
      TrashKind.label,
      TrashKind.section,
    ]);
    expect(store.labels, isEmpty);
    expect(store.filters, isEmpty);
    expect(store.habits, isEmpty);
    expect(store.sectionsOf(p.id), isEmpty);

    for (final i in store.trashItems) {
      store.restoreItem(i.kind, i.id);
    }
    expect(store.trashItems, isEmpty);
    expect(store.labels.single.name, 'urgent');
    expect(store.filters.single.name, 'Hot');
    expect(store.habits.single.name, 'Read');
    expect(store.sectionsOf(p.id).single.name, 'Kitchen');
    expect(store.liveTasks.single.labelIds, [l.id]);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('L-6: removing for good takes along what goes with each kind', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final p = store.addProject('Garden');
    final s = store.addSection(p.id, 'Beds');
    final t = store.addTask(title: 'Weed', projectId: p.id, sectionId: s.id);
    store.addComment(t, 'with gloves');
    final l = store.addLabel('urgent');
    final other = store.addTask(title: 'Call', labelIds: [l.id]);
    final group = store.addHabitGroup('Morning', '#000000');
    final member = store.addHabit('Stretch', '#000000', parentId: group.id);
    store.setCheckin(member, store.todayKey, CheckinState.done);

    store.deleteProject(p);
    store.deleteLabel(l);
    store.deleteHabit(group);
    expect(store.habits, isEmpty, reason: 'a routine hides its members');
    expect(store.trashItems.map((i) => i.name).toSet(), {
      'Garden',
      'urgent',
      'Morning',
    });
    for (final i in store.trashItems) {
      store.purgeItem(i.kind, i.id);
    }
    expect(store.trashItems, isEmpty);
    expect(store.task(t.id), isNull);
    expect(store.comments, isEmpty);
    expect(store.task(other.id)!.labelIds, isEmpty);
    expect(store.checkins, isEmpty);
    expect(
      store.toJson()['habits'],
      isEmpty,
      reason: 'the members went with the routine',
    );
    expect(store.toJson()['sections'], isEmpty);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('L-6: after 30 days in the trash an item is removed for good', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final old = store.addProject('Old');
    final recent = store.addProject('Recent');
    final task = store.addTask(title: 'Stale');
    store.deleteProject(old);
    store.deleteProject(recent);
    store.deleteTask(task);
    old.deletedAt = store.now - 31 * day;
    task.deletedAt = store.now - 30 * day - 1000;
    recent.deletedAt = store.now - 29 * day;
    expect(store.trashDaysLeft(recent.deletedAt!), 1);
    expect(store.trashDaysLeft(store.now), 30);
    expect(store.sweepTrash(), 2);
    expect(store.trashItems.map((i) => i.name), ['Recent']);
    expect(store.task(task.id), isNull);
    expect(store.sweepTrash(), 0);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'L-6: Recently deleted shows the kind and days left; Restore and Empty trash',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addProject('Garden');
      final f = store.addFilter('Hot', 'p1', '#ef4444');
      store.deleteProject(p);
      store.deleteFilter(f);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.trash));
      await settle(tester);
      expect(find.text('Garden'), findsOneWidget);
      expect(find.textContaining('Project · Deleted'), findsOneWidget);
      expect(find.textContaining('30 days left'), findsNWidgets(2));

      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('trash-${p.id}')),
          matching: find.text('Restore'),
        ),
      );
      await settle(tester);
      expect(store.projects.single.name, 'Garden');

      await tester.tap(find.text('Empty trash'));
      await settle(tester);
      await tester.tap(find.text('Delete all'));
      await settle(tester);
      expect(store.trashItems, isEmpty);
      expect(find.text('Recently deleted is empty'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'L-6, SH-8: a commenter sees what was deleted in the shared project, and removes none of it',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addProject('Shared');
      final s = store.addSection(p.id, 'Beds');
      final theirs = store.addTask(title: 'Theirs', projectId: p.id);
      final mine = store.addTask(title: 'Mine');
      store.actorId = 'me';
      store.members = [
        for (final (id, role) in [('me', 'commenter'), ('ana', 'owner')])
          ProjectMember(projectId: p.id, userId: id, role: role),
      ];
      for (final t in [theirs, mine]) {
        store.deleteTask(t);
      }
      store.deleteSection(s);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.trash));
      await settle(tester);
      expect(find.text('Theirs'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);
      expect(find.byTooltip('Delete permanently'), findsOneWidget);

      await tester.tap(find.text('Empty trash'));
      await settle(tester);
      await tester.tap(find.text('Delete all'));
      await settle(tester);
      expect(store.trashItems.map((i) => i.name).toSet(), {'Theirs', 'Beds'});
      expect(find.text('Empty trash'), findsNothing);

      store.task(theirs.id)!.deletedAt = store.now - 31 * day;
      store.changed();
      expect(store.sweepTrash(), 0);
      expect(store.task(theirs.id), isNotNull);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
