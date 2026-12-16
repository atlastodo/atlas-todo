// SH-6, SH-8, SH-9 on screen, offline: membership rows as a sync would leave them in the store.

import 'package:atlas/data/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/screens/activity.dart' show actorName;
import 'package:atlas/ui/task_detail.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas/ui/widgets/habits_fab.dart';
import 'package:atlas/ui/widgets/task_row.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:atlas/sync/todo_sync.dart';
import 'package:atlas/ui/screens/account.dart' show AccountScope;
import 'package:atlas/ui/screens/sharing.dart' show showShareDialog;
import 'package:atlas/ui/shell.dart';
import 'package:atlas_client/crypto/keys.dart' show generateKey;
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/sharing.dart';
import 'package:atlas_client/wire.dart' show Keyring;

import 'sidebar_polish_test.dart' show fakeSession;
import 'support/app.dart';
import 'sync_engine_test.dart' show emptyStore, FakeApi, FakeServer;

/// SH-10: members as the server lists them; the owner's account scheduled for deletion until
/// someone claims the project.
class _OwnerLeavingApi extends FakeApi {
  _OwnerLeavingApi() : super(FakeServer());
  String owner = 'ana';
  final claimed = <String>[];

  @override
  Future<List<Map>> listMembers(String projectId) async => [
    for (final (id, email) in [
      ('ana', 'ana@example.test'),
      ('u1', 'me@example.com'),
    ])
      {
        'user_id': id,
        'email': email,
        'display_name': '',
        'role': id == owner ? 'owner' : 'editor',
        'state': 'active',
        'deletion_scheduled': id == 'ana',
        'has_key': true,
      },
  ];

  @override
  Future<Map> claimOwnership(String projectId) async {
    claimed.add(projectId);
    owner = 'u1';
    return {};
  }
}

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

  testWidgets(
    'SH-10: when the owner is leaving, a member is told and can become owner',
    (tester) async {
      final store = await pumpApp(tester);
      final p = store.activeProjects.first;
      final account = AccountScope.maybeOf(
        tester.element(find.byType(Sidebar)),
      )!;
      final api = _OwnerLeavingApi();
      final engine = SyncEngine(
        host: TodoSyncHost(store),
        api: api,
        keyring: Keyring(dek: generateKey()),
        state: SyncState(userId: 'u1', node: 'd1'),
      );
      account
        ..session = fakeSession()
        ..engine = engine
        ..sharing = SharingService(
          api: api,
          engine: engine,
          session: fakeSession(),
        );
      showShareDialog(tester.element(find.byType(Sidebar)), p);
      await settle(tester);
      expect(
        find.text('The project owner’s account is scheduled for deletion.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('share-claim')));
      await settle(tester);
      expect(
        find.text(
          'Are you sure you want to take over ownership of this project?',
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Become owner'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(tester);
      expect(api.claimed, [p.id]);
      expect(
        find.text('You are now the owner of this project'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('share-claim')), findsNothing);
    },
  );

  testWidgets(
    'SH-8: a commenter sees the task read only, can open attachments and comment',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addProject('Shared');
      final s = store.addSection(p.id, 'Backlog');
      final t = store.addTask(
        title: 'Review spec',
        projectId: p.id,
        sectionId: s.id,
      );
      final sub = store.addTask(
        title: 'Check edge cases',
        projectId: p.id,
        sectionId: s.id,
        parentId: t.id,
      );
      final service = AttachmentService(MemoryBlobCache());
      store.attachmentService = service;
      // A valid 1x1 transparent PNG.
      const png = <int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ];
      final att = await tester.runAsync(
        () => service.add(store, t, 'shot.png', png, mime: 'image/png'),
      );
      share(store, p, myRole: 'commenter');
      await settle(tester);

      // Navigate to the shared project.
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.project, p.id));
      await settle(tester);

      // Project screen hides Add task, Add section, and section edit controls.
      expect(find.text('Add task'), findsNothing);
      expect(find.text('Add section'), findsNothing);
      expect(find.byTooltip('Rename section'), findsNothing);
      expect(find.byTooltip('Section actions'), findsNothing);

      // Project ⋯ menu hides mutating project actions.
      await tester.tap(find.byKey(const ValueKey('project-actions')));
      await settle(tester);
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Edit project'),
        findsNothing,
      );
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Add section'),
        findsNothing,
      );
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Archive'),
        findsNothing,
      );
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Delete'),
        findsNothing,
      );
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Members'),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);

      // Task checkbox cannot complete the task.
      await tester.tap(find.byType(TaskCheckbox).first);
      await settle(tester);
      expect(store.task(t.id)!.isCompleted, isFalse);

      // Keyboard shortcuts do not mutate commenter tasks or open quick add on the project.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await settle(tester);
      for (final key in [
        LogicalKeyboardKey.keyC,
        LogicalKeyboardKey.keyT,
        LogicalKeyboardKey.f2,
        LogicalKeyboardKey.delete,
        LogicalKeyboardKey.keyQ,
      ]) {
        await tester.sendKeyEvent(key);
        await settle(tester);
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      expect(store.task(t.id)!.isCompleted, isFalse);
      expect(store.task(t.id)!.deletedAt, isNull);
      expect(store.liveTasks.where((x) => x.projectId == p.id), hasLength(2));
      expect(find.byKey(const ValueKey('rename-field')), findsNothing);

      // Open task detail: read-only banner, read-only fields, no Add a subtask, read-only ⋯ menu.
      showTaskDetail(tester.element(find.byType(PageHeader).first), t);
      await settle(tester);
      expect(find.byKey(const Key('commenter-banner')), findsOneWidget);
      final title = tester
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere((f) => f.controller?.text == t.title);
      expect(title.readOnly, isTrue);
      expect(find.text('Add a subtask'), findsNothing);

      // Header ⋯ menu shows Copy but hides Complete and Delete.
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byTooltip('More'),
        ),
      );
      await settle(tester);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Complete'), findsNothing);
      expect(find.text('Delete'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);

      // Attachment is still openable by a commenter.
      await tester.ensureVisible(find.byKey(ValueKey('attachment-${att!.id}')));
      await tester.tap(find.byKey(ValueKey('attachment-${att.id}')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('attachment-viewer')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('attachment-viewer')),
          matching: find.byTooltip('Close'),
        ),
      );
      await settle(tester);

      // Commenter can still post a comment.
      final commentField = find.widgetWithText(TextField, 'Write a comment…');
      await tester.ensureVisible(commentField);
      await tester.enterText(commentField, 'Looks good to me');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(
        store.comments.where(
          (c) => c.taskId == t.id && c.body == 'Looks good to me',
        ),
        hasLength(1),
      );

      // Commenter can still open a subtask from the Subtasks card.
      await tester.ensureVisible(find.text(sub.title).last);
      await tester.tap(find.text(sub.title).last);
      await settle(tester);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .any((f) => f.controller?.text == sub.title && f.readOnly),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('SH-8: phone hides + FAB on a commenter shared project', (
    tester,
  ) async {
    final store = await pumpApp(
      tester,
      size: const Size(390, 844),
      empty: true,
    );
    final p = store.addProject('Shared phone');
    store.addTask(title: 'Read me', projectId: p.id);
    share(store, p, myRole: 'commenter');
    await settle(tester);
    expect(find.byType(HabitsFab), findsOneWidget);

    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(Destination(DestKind.project, p.id));
    await settle(tester);
    expect(find.byType(HabitsFab), findsNothing);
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
