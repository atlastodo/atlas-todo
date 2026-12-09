// SH-6, SH-8, SH-9 on screen, offline: membership rows as a sync would leave them in the store.

import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/screens/activity.dart' show actorName;
import 'package:atlas/ui/task_detail.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';
import 'sync_engine_test.dart' show emptyStore;

void share(AppStore store, Project p, {String myRole = 'owner'}) {
  store.actorId = 'me';
  store.members = [
    ProjectMember(
      projectId: p.id,
      userId: 'me',
      email: 'me@example.test',
      role: myRole,
    ),
    ProjectMember(
      projectId: p.id,
      userId: 'ana',
      email: 'ana@example.test',
      displayName: 'Ana',
      role: myRole == 'owner' ? 'editor' : 'owner',
    ),
    ProjectMember(
      projectId: p.id,
      userId: 'bo',
      email: 'bo@example.test',
      role: 'commenter',
      state: 'pending',
    ),
  ];
  store.changed();
}

void main() {
  test('membership: shared only with another active member; roles; names', () {
    final store = emptyStore();
    final p = store.addProject('Team');
    store.actorId = 'me';
    store.members = [
      ProjectMember(projectId: p.id, userId: 'me', role: 'owner'),
    ];
    expect(store.isShared(p.id), isFalse, reason: 'only oneself');
    share(store, p, myRole: 'commenter');
    expect(store.isShared(p.id), isTrue);
    expect(store.membersOf(p.id).map((m) => m.userId), [
      'ana',
      'me',
    ], reason: 'owner first; pending left out');
    expect(store.roleIn(p.id), 'commenter');
    expect(store.canEdit(p.id), isFalse);
    expect(store.canEdit(null), isTrue, reason: 'the Inbox is personal');
    expect(actorName(store, 'ana'), 'Ana');
    expect(actorName(store, 'me'), 'You');
    expect(actorName(store, 'stranger'), 'Someone');
    final t = store.addTask(title: 'x', projectId: p.id)..assigneeId = 'me';
    expect(store.assignedToMe, [t]);
    expect(Task.fromJson(t.toJson()).assigneeId, 'me');
  });

  testWidgets(
    'SH-8: assign a task to a member; it shows under Assigned to me',
    (tester) async {
      final store = await pumpApp(tester);
      final p = store.activeProjects.first;
      final t = store.liveTasks.firstWhere(
        (t) => t.projectId == p.id && t.parentId == null && !t.isCompleted,
      );
      share(store, p);
      await settle(tester);
      expect(find.text('Assigned to me'), findsOneWidget);

      showTaskDetail(tester.element(find.byType(PageHeader).first), t);
      await settle(tester);
      expect(find.byKey(const Key('commenter-banner')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('assignee')));
      await tester.tap(find.byKey(const Key('assignee')));
      await settle(tester);
      expect(
        find.byKey(const Key('assignee-bo')),
        findsNothing,
        reason: 'pending members are not offered',
      );
      await tester.tap(find.byKey(const Key('assignee-me')));
      await settle(tester);
      expect(t.assigneeId, 'me');
      Navigator.of(tester.element(find.byKey(const Key('assignee')))).pop();
      await settle(tester);

      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.assigned));
      await settle(tester);
      expect(find.text(t.title), findsWidgets);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('SH-8: a commenter sees the task read only', (tester) async {
    final store = await pumpApp(tester);
    final p = store.activeProjects.first;
    final t = store.liveTasks.firstWhere(
      (t) => t.projectId == p.id && t.parentId == null && !t.isCompleted,
    );
    share(store, p, myRole: 'commenter');
    await settle(tester);
    showTaskDetail(tester.element(find.byType(PageHeader).first), t);
    await settle(tester);
    expect(find.byKey(const Key('commenter-banner')), findsOneWidget);
    final title = tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.controller?.text == t.title);
    expect(title.readOnly, isTrue);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('SH-6: Notifications without an account explains itself', (
    tester,
  ) async {
    await pumpApp(tester);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.notifications));
    await settle(tester);
    expect(find.text('No notifications'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
  });
}
