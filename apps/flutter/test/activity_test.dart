// AC-1…AC-4: activity entries, comments and the feed (partly ported from activityFeed.test.ts).

import 'package:atlas/core/activity.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

const t0 = 1800000000000, me = 'u1', bo = 'u2';

void main() {
  test('Activity.fromJson leaves out kinds it does not know', () {
    expect(
      Activity.fromJson({'id': 'a', 'kind': 'teleported', 'task_id': 't'}),
      isNull,
    );
    expect(
      Activity.fromJson({
        'id': 'a',
        'kind': 'due',
        'task_id': 't',
        'actor_id': me,
      })?.kind,
      'due',
    );
  });

  group('recordActivity', () {
    var n = 0;
    String id() => 'id${n++}';
    test('merges typing into one title entry', () {
      final l = <Activity>[];
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'title',
        taskId: 't',
        from: 'D',
        to: 'Do',
        now: t0,
      );
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'title',
        taskId: 't',
        from: 'Do',
        to: 'Dog',
        now: t0 + 1000,
      );
      expect(l, hasLength(1));
      expect(
        [l.single.from, l.single.to, l.single.createdAt],
        ['D', 'Dog', t0 + 1000],
      );
    });
    test('putting your own change back within a minute leaves no entry; someone else is a change', () {
      final l = <Activity>[];
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'due',
        taskId: 't',
        from: '$t0',
        to: '${t0 + 1}',
        now: t0,
      );
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'due',
        taskId: 't',
        from: '${t0 + 1}',
        to: '$t0',
        now: t0 + 5000,
      );
      expect(l, isEmpty);
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'due',
        taskId: 't',
        from: '$t0',
        to: '${t0 + 1}',
        now: t0 + 10000,
      );
      recordActivity(
        l,
        newId: id,
        actorId: bo,
        kind: 'due',
        taskId: 't',
        from: '${t0 + 1}',
        to: '$t0',
        now: t0 + 15000,
      );
      expect((l..sort(compareNewestFirst)).map((a) => a.actorId), [bo, me]);
    });
    test('a description stores a fingerprint; coming back is a no-op', () {
      final l = <Activity>[];
      final a = recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'description',
        taskId: 't',
        from: 'a',
        to: hashText('a long text'),
        now: t0,
      )!;
      expect(isNoOp(a), isFalse);
      recordActivity(
        l,
        newId: id,
        actorId: me,
        kind: 'description',
        taskId: 't',
        from: 'a long text',
        to: hashText('a'),
        now: t0 + 1000,
      );
      expect(isNoOp(l.single), isTrue);
    });
  });

  group('buildActivityFeed', () {
    Activity a(
      String id,
      int at, {
      String task = 't1',
      String? project,
      String actor = me,
      String kind = 'due',
      String? from,
      String? to,
    }) => Activity(
      id: id,
      taskId: task,
      projectId: project,
      actorId: actor,
      kind: kind,
      from: from,
      to: to,
      createdAt: at,
    );
    final comment = TaskComment(
      id: 'c1',
      taskId: 't1',
      authorId: bo,
      body: 'hi',
      createdAt: 15,
    );
    final acts = [
      a('a1', 10),
      a('a2', 20, task: 't2', actor: bo, kind: 'status', to: 'completed'),
      a('a3', 30, task: '', project: 'p1', kind: 'project_renamed'),
      a('a4', 40, kind: 'title', from: 'x', to: 'x'),
    ];
    test('merges comments, newest first, hiding edits that came back', () {
      expect(
        buildActivityFeed(
          activities: acts,
          comments: [comment],
        ).items.map((i) => i.id),
        ['a3', 'a2', 'c1', 'a1'],
      );
    });
    test('scopes to tasks and projects', () {
      final f = buildActivityFeed(
        activities: acts,
        comments: [comment],
        scope: (taskIds: {'t1'}, projectIds: {'p1'}),
      );
      expect(f.items.map((i) => i.id), ['a3', 'c1', 'a1']);
    });
    test('filters by person and group, and pages', () {
      expect(
        buildActivityFeed(
          activities: acts,
          comments: [comment],
          people: {bo},
        ).items.map((i) => i.id),
        ['a2', 'c1'],
      );
      expect(
        buildActivityFeed(
          activities: acts,
          comments: [comment],
          groups: {'comments'},
        ).items,
        hasLength(1),
      );
      final page = buildActivityFeed(
        activities: acts,
        comments: [comment],
        limit: 2,
      );
      expect(page.hasMore, isTrue);
      expect(
        buildActivityFeed(
          activities: acts,
          comments: [comment],
          before: page.items[1].at,
        ).items.map((i) => i.id),
        ['c1', 'a1'],
      );
    });
  });

  testWidgets(
    'the store records edits; undo takes them back; comments show in the detail',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.historyCoalesce = Duration.zero;
      final t = store.addTask(title: 'Plan');
      store.updateTask(t, (x) => x.priority = 2);
      store.toggleTask(t);
      expect(
        store.activities.map((a) => a.kind),
        containsAll(['created', 'priority', 'status']),
      );
      expect(store.activities.every((a) => a.actorId == 'local'), isTrue);
      store.undo();
      expect(store.activities.map((a) => a.kind), isNot(contains('status')));

      Nav.of(tester.element(find.byType(PageHeader).first))
          .openTask(store.task(t.id)!);
      await settle(tester);
      final field = find.byKey(const ValueKey('comment-field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Ask Bo first');
      await tester.tap(find.byTooltip('Post comment'));
      await settle(tester);
      expect(store.commentsOn(t.id).single.body, 'Ask Bo first');
      expect(find.text('Ask Bo first'), findsOneWidget);
      expect(
        find.textContaining('set the priority of this task to P2'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('the Activity view lists entries and filters by kind', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final t = store.addTask(title: 'Plan');
    store.toggleTask(t);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.activity));
    await settle(tester);
    expect(find.textContaining('completed “Plan”'), findsOneWidget);
    expect(find.textContaining('created “Plan”'), findsOneWidget);
    await tester.tap(find.text('Completions'));
    await settle(tester);
    expect(find.textContaining('created “Plan”'), findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'AC-1: renaming in the detail records nothing while typing, one entry when finished',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(title: 'Plan');
      Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
      await settle(tester);
      int renames() => store.activities
          .where((a) => a.taskId == t.id && a.kind == 'title')
          .length;
      final title = find.widgetWithText(TextField, 'Plan');
      await tester.tap(title);
      await tester.enterText(title, 'Plan the');
      await tester.enterText(
        find.widgetWithText(TextField, 'Plan the'),
        'Plan the trip',
      );
      await settle(tester);
      expect(renames(), 0);
      expect(store.task(t.id)!.title, 'Plan');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(store.task(t.id)!.title, 'Plan the trip');
      expect(renames(), 1);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  test('AC-4: the stricter of mine and the server\'s applies; a server limit caps the choices', () {
    expect(effectiveActivityRetention(0, 0), 0);
    expect(effectiveActivityRetention(30, 0), 30);
    expect(effectiveActivityRetention(0, 45), 45);
    expect(effectiveActivityRetention(90, 45), 45);
    expect(effectiveActivityRetention(30, 45), 30);
    expect(activityRetentionOptions(0), [0, 30, 90, 365]);
    expect(activityRetentionOptions(45), [30, 45]);
    expect(activityRetentionOptions(365), [30, 90, 365]);
  });

  testWidgets('AC-4: only my own entries older than the limit are deleted', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final now = DateTime.now().millisecondsSinceEpoch;
    const day = 86400000;
    Activity at(String id, String actor, int daysAgo) => Activity(
      id: id,
      taskId: 't',
      actorId: actor,
      kind: 'created',
      createdAt: now - daysAgo * day,
    );
    store.activities.addAll([
      at('mine-old', me, 40),
      at('mine-new', me, 10),
      at('theirs-old', bo, 40),
    ]);
    expect(store.pruneOwnActivity(me, 30), 1);
    expect(store.activities.map((a) => a.id), ['mine-new', 'theirs-old']);
    expect(store.pruneOwnActivity(me, 0), 0, reason: 'Never keeps everything');
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('AC-4: Settings → Tasks sets how long my activity is kept', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings, 'tasks'));
    await settle(tester);
    final row = find.text('Delete my activity after');
    await tester.ensureVisible(row);
    expect(find.text('Never'), findsOneWidget);
    await tester.tap(find.text('Never'));
    await settle(tester);
    await tester.tap(find.text('90 days').last);
    await settle(tester);
    expect(store.prefs.activityRetentionDays, 90);
    await tester.pump(const Duration(seconds: 15));
  });
}
