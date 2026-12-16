// SH-1…7 against a running atlas-server (skipped when none answers): an owner shares a project,
// the invitee sees the invite's name, accepts, and both edit; removing the member rotates the key,
// so what is written after reaches only the remaining members.

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/hlc.dart';
import 'package:atlas_client/wire.dart';

import 'sync_engine_test.dart' show emptyStore, device, FakeApi, FakeServer;
import 'sync_server_test.dart' show serverUp, server;

void main() async {
  final up = await serverUp();
  final skip = up ? null : 'no atlas-server at $server';
  const pw = 'correct horse battery staple';

  Future<AccountController> account(String tag) async {
    final a = AccountController(emptyStore());
    await a.setServer(server);
    await a.signUp(
      email: '$tag-${bytesToHex(randomBytes(4))}@example.test',
      password: pw,
    );
    await a.syncNow();
    return a;
  }

  test('SH-1, SH-3: values under a key not held yet are kept, and open once it arrives', () async {
    SharedPreferences.setMockInitialValues({});
    final srv = FakeServer();
    final dek = generateKey();
    final a = emptyStore(), b = emptyStore();
    final ea = device(a, FakeApi(srv), Keyring(dek: dek));
    final eb = device(b, FakeApi(srv), Keyring(dek: dek));
    final p = a.addProject('Shared');
    final before = a.addTask(title: 'Before sharing', projectId: p.id);
    await ea.sync();
    await eb.sync();
    expect(b.task(before.id)?.title, 'Before sharing');

    // A shares: the membership row (the server's), the project key, then everything in the
    // project is re-written under it.
    final pek = generateKey(), kid = projectKeyId(pek);
    ea.keyring.addProjectKey(p.id, kid, pek);
    ea.keyring.setCanonical(p.id, kid);
    final m = ea.state.entities['member-1'] = SyncedEntity('project_member');
    for (final f in {
      'project_id': p.id,
      'user_id': 'other',
      'state': 'active',
      'role': 'editor',
    }.entries) {
      m.lww.set(f.key, f.value, const Hlc(1, 0, 'server'));
    }
    expect(ea.rescopeProject(p.id), greaterThan(0));
    a.updateTask(a.task(before.id)!, (t) => t.title = 'Renamed after sharing');
    a.addTask(title: 'After sharing', projectId: p.id);
    await ea.sync();

    await eb.sync();
    expect(eb.locked, greaterThan(0), reason: 'B has no project key yet');
    expect(b.task(before.id)?.title, 'Before sharing');
    expect(b.tasks.any((t) => t.title == 'After sharing'), isFalse);

    var delivered = false;
    eb.hydrateKeys = () async {
      if (delivered) return false;
      delivered = true;
      eb.keyring.addProjectKey(p.id, kid, pek);
      eb.keyring.setCanonical(p.id, kid);
      return true;
    };
    await eb.sync();
    expect(eb.locked, 0);
    expect(b.task(before.id)?.title, 'Renamed after sharing');
    expect(b.tasks.any((t) => t.title == 'After sharing'), isTrue);
  });

  test(
    'SH: share, accept, edit both ways, remove and rotate',
    () async {
      SharedPreferences.setMockInitialValues({});
      final owner = await account('owner');
      final guest = await account('guest');
      final project = owner.store.addProject('Website relaunch');
      final task = owner.store.addTask(
        title: 'Draft the plan',
        projectId: project.id,
      );
      final private = owner.store.addTask(title: 'Private errand');
      await owner.syncNow();

      final member = await owner.sharing!.invite(
        project.id,
        guest.session!.email,
        'editor',
        preview: {'name': 'Website relaunch'},
      );
      expect(member.state, 'pending');
      expect(owner.engine!.isShared(project.id), isTrue);
      expect(owner.engine!.keyring.canonicalKeyId(project.id), isNotNull);

      // The invitee sees who invited them and the project's name before accepting.
      final invites = await guest.sharing!.invites();
      expect(invites.single.projectId, project.id);
      expect(invites.single.name, 'Website relaunch');
      await guest.sharing!.accept(project.id);
      await guest.syncNow();
      expect(guest.store.project(project.id)?.name, 'Website relaunch');
      expect(
        {for (final t in guest.store.tasks) t.title},
        {'Draft the plan'},
        reason: 'only the shared project',
      );
      expect(guest.store.tasks.any((t) => t.id == private.id), isFalse);

      // Both edit.
      guest.store.updateTask(
        guest.store.task(task.id)!,
        (t) => t.title = 'Draft the plan (guest)',
      );
      await guest.syncNow();
      await owner.syncNow();
      expect(owner.store.task(task.id)!.title, 'Draft the plan (guest)');
      owner.store.addTask(title: 'Owner adds', projectId: project.id);
      await owner.syncNow();
      await guest.syncNow();
      expect({
        for (final t in guest.store.tasks) t.title,
      }, contains('Owner adds'));

      // SH-3: a task moved into the shared project is re-written under its key, title and all.
      final moved = owner.store.addTask(title: 'Moved in later');
      await owner.syncNow();
      owner.store.moveTask(owner.store.task(moved.id)!, projectId: project.id);
      await owner.syncNow();
      await guest.syncNow();
      expect(guest.store.task(moved.id)?.title, 'Moved in later');

      // SH-9: comments and assignment cross; names come from the membership rows.
      final guestId = guest.session!.userId;
      expect(owner.store.isShared(project.id), isTrue);
      expect(
        {for (final m in owner.store.membersOf(project.id)) m.userId},
        {owner.session!.userId, guestId},
      );
      owner.store.updateTask(
        owner.store.task(task.id)!,
        (t) => t.assigneeId = guestId,
      );
      await owner.syncNow();
      guest.store.addComment(guest.store.task(task.id)!, 'On it');
      await guest.syncNow();
      await owner.syncNow();
      expect(guest.store.assignedToMe.map((t) => t.id), [task.id]);
      final comment = owner.store.commentsOn(task.id).single;
      expect(comment.body, 'On it');
      expect(owner.store.memberName(comment.authorId), guest.session!.email);
      expect(owner.store.canEdit(project.id), isTrue);
      expect(guest.store.roleIn(project.id), 'editor');
      await owner.sharing!.setRole(project.id, guestId, 'commenter');
      await guest.syncNow();
      expect(guest.store.canEdit(project.id), isFalse);

      // SH-8b: the server holds the role. The commenter's comment arrives; an edit of the task
      // that went around the app's read-only view is refused and reaches nobody.
      final theirs = guest.store.tasks.firstWhere((t) => t.id == task.id);
      guest.store.addComment(theirs, 'Still watching');
      guest.store.updateTask(theirs, (t) => t.title = 'Renamed by a commenter');
      await guest.syncNow();
      await owner.syncNow();
      expect(
        owner.store.commentsOn(task.id).map((c) => c.body),
        contains('Still watching'),
      );
      expect(
        owner.store.tasks.firstWhere((t) => t.id == task.id).title,
        isNot('Renamed by a commenter'),
      );
      expect(guest.engine!.state.rejected, isNotEmpty);

      final members = await owner.sharing!.members(project.id);
      expect({for (final m in members) m.role}, {'owner', 'commenter'});
      expect(
        members.firstWhere((m) => m.userId == guest.session!.userId).hasKey,
        isTrue,
      );
      final number = await owner.sharing!.safetyNumberWith(
        members.firstWhere((m) => m.userId == guest.session!.userId).raw,
      );
      final guestSide = await guest.sharing!.safetyNumberWith(
        (await guest.sharing!.members(project.id))
            .firstWhere((m) => m.userId == owner.session!.userId)
            .raw,
      );
      expect(number, isNotNull);
      expect(number, guestSide, reason: 'both sides compute the same number');

      // Removing the guest rotates the key: the owner writes under a new one.
      final oldKey = owner.engine!.keyring.canonicalKeyId(project.id);
      await owner.sharing!.remove(project.id, guest.session!.userId);
      expect(owner.engine!.keyring.canonicalKeyId(project.id), isNot(oldKey));
      owner.store.addTask(title: 'After removal', projectId: project.id);
      await owner.syncNow();
      await guest.syncNow();
      expect(guest.store.tasks.any((t) => t.title == 'After removal'), isFalse);

      // A second owner device (with storage of its own) reads everything, old key and new.
      final again = AccountController(emptyStore())
        ..stateStore = const PrefsStateStore('second.device');
      await again.setServer(server);
      await again.signIn(email: owner.session!.email, password: pw);
      await again.syncNow();
      await again.syncNow();
      expect(
        {for (final t in again.store.tasks) t.title},
        containsAll([
          'Draft the plan (guest)',
          'Owner adds',
          'After removal',
          'Private errand',
        ]),
      );
      for (final c in [owner, guest, again]) {
        await c.signOut();
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test(
    'SH-1: a key delivered for an invite not accepted is not used',
    () async {
      SharedPreferences.setMockInitialValues({});
      final owner = await account('owner2');
      final guest = await account('guest2');
      final project = owner.store.addProject('Not yet');
      await owner.syncNow();
      await owner.sharing!.invite(
        project.id,
        guest.session!.email,
        'commenter',
      );
      // The guest's account has recorded nothing yet: key trust initialises with its first own key.
      guest.engine!.writeTrust('keys_initialized', true);
      await guest.sharing!.hydrate();
      expect(
        guest.engine!.keyring.projectKey(
          project.id,
          owner.engine!.keyring.canonicalKeyId(project.id)!,
        ),
        isNull,
      );
      expect(guest.sharing!.refused.join(), contains('invite not accepted'));
      await owner.signOut();
      await guest.signOut();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
