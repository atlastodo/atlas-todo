// SY-E-4, SY-A-9…12 against a running atlas-server (skipped when none answers): a PBKDF2 account
// is refused; an older account gets a root key at sign-in; devices list, rename and sign out; a
// new recovery phrase replaces the old; deleting the account ends its sessions.

import 'package:atlas_client/wire.dart' show Keyring;
import 'package:atlas_client/engine.dart';
import 'package:atlas/sync/todo_sync.dart';

import 'dart:async';
import 'dart:convert';

import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/password.dart';
import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_engine_test.dart' show emptyStore;

import 'sync_server_test.dart' show serverUp, server;

void main() async {
  final up = await serverUp();
  final skip = up ? null : 'no atlas-server at $server';
  const pw = 'correct horse battery staple';
  String email(String tag) => '$tag-${bytesToHex(randomBytes(4))}@example.test';
  AtlasApi authed(AccountSession s) =>
      AtlasApi(server)..setTokens(s.accessToken, s.refreshToken);

  test('SY-E-4: an account on PBKDF2 is refused, with nothing sent but the salt lookup', () async {
    final e = email('pbkdf2');
    await signUp(
      AtlasApi(server),
      email: e,
      password: pw,
      kdfOverride: PasswordKdf.legacy,
    );
    await expectLater(
      signIn(AtlasApi(server), email: e, password: pw),
      throwsA(isA<UnsupportedKdf>()),
    );
    expect((await AtlasApi(server).getSalt(e))['kdf_version'], 1);
  }, skip: skip);

  test(
    'SY-A-9: sign-in gives a rootless account its root key',
    () async {
      final e = email('older');
      final old = await signUp(
        AtlasApi(server),
        email: e,
        password: pw,
        withRootKey: false,
      );
      expect((await authed(old.session).getRootKey())['has_root_key'], isFalse);

      final s = await signIn(AtlasApi(server), email: e, password: pw);
      final root = await authed(s).getRootKey();
      expect(root['has_root_key'], isTrue);
      // The recovery slot is sealed to the recovery X-Wing key where the server takes a seal that
      // size (atlas-server 0.1.22 caps wraps at 1 KiB and refuses it: the slot then waits).
      expect(root['has_recovery_root_key'], isA<bool>());

      // The same keys open through the new KDF and the root key.
      final again = await signIn(AtlasApi(server), email: e, password: pw);
      expect(again.dek, old.session.dek);
      expect(again.privateKey, old.session.privateKey);
      // And the recovery phrase still recovers, through the sealed root.
      final rec = await recoverAccount(
        AtlasApi(server),
        email: e,
        phrase: old.recoveryPhrase,
        newPassword: 'another pw pw pw',
      );
      expect(rec.dek, old.session.dek);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-10: devices list with this one marked, rename, and sign out one or all others',
    () async {
      final e = email('devices');
      final a = (await signUp(
        AtlasApi(server),
        email: e,
        password: pw,
        deviceName: 'Laptop',
      )).session;
      final b = await signIn(
        AtlasApi(server),
        email: e,
        password: pw,
        deviceName: 'Phone',
      );
      final c = await signIn(
        AtlasApi(server),
        email: e,
        password: pw,
        deviceName: 'Tablet',
      );
      final api = authed(a);
      var list = await api.sessions();
      expect(list, hasLength(3));
      expect(
        list.where((s) => s['current'] == true).single['device_id'],
        a.deviceId,
      );
      await api.renameSession(b.deviceId, 'Work phone');
      list = await api.sessions();
      expect(
        list.firstWhere((s) => s['device_id'] == b.deviceId)['device_name'],
        'Work phone',
      );
      await api.revokeSession(b.deviceId);
      await expectLater(
        AtlasApi(server).getRootKey().then((_) {}),
        throwsA(isA<ApiError>()),
      );
      await expectLater(authed(b).me(), throwsA(isA<ApiError>()));
      await api.revokeOtherSessions();
      await expectLater(authed(c).me(), throwsA(isA<ApiError>()));
      expect(await api.sessions(), hasLength(1));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-11: a new recovery phrase recovers; the old one no longer does; a wrong password is refused',
    () async {
      final e = email('phrase');
      final r = await signUp(AtlasApi(server), email: e, password: pw);
      final api = authed(r.session);
      await expectLater(
        proveWithPassword(api, r.session, 'not the password'),
        throwsA(isA<WrongPassword>()),
      );
      final phrase = await replaceRecoveryPhrase(
        api,
        r.session,
        await proveWithPassword(api, r.session, pw),
      );
      expect(phrase.split(' '), hasLength(24));
      expect(phrase, isNot(r.recoveryPhrase));
      await expectLater(
        recoverAccount(
          AtlasApi(server),
          email: e,
          phrase: r.recoveryPhrase,
          newPassword: 'x x x x x x',
        ),
        throwsA(anything),
      );
      final rec = await recoverAccount(
        AtlasApi(server),
        email: e,
        phrase: phrase,
        newPassword: 'new password here',
      );
      expect(rec.dek, r.session.dek);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-12: deleting the account needs the password and ends its sessions',
    () async {
      final e = email('delete');
      final s = (await signUp(
        AtlasApi(server),
        email: e,
        password: pw,
      )).session;
      final api = authed(s);
      await expectLater(
        deleteAccount(
          api,
          s,
          const OwnerProof({'current_password': 'not the hash'}, null),
        ),
        throwsA(isA<ApiError>()),
      );
      await deleteAccount(api, s, await proveWithPassword(api, s, pw));
      await expectLater(authed(s).me(), throwsA(isA<ApiError>()));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  group('SY-S-9: signing in on a device that holds data', () {
    Future<(AccountController, String)> account(String tag) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final first = AccountController(emptyStore());
      await first.setServer(server);
      final e = email(tag);
      first.store.addTask(title: 'From the account');
      await first.signUp(email: e, password: pw);
      await first.syncNow();
      return (first, e);
    }

    for (final merge in [true, false]) {
      test(
        merge
            ? 'merging keeps the device’s items and adds the account’s'
            : 'discarding leaves only the account’s',
        () async {
          final (first, e) = await account(merge ? 'merge' : 'discard');
          // Another install: its own storage, so its own install key (SY-A-10b).
          SharedPreferences.setMockInitialValues({});
          FlutterSecureStorage.setMockInitialValues({});
          final store = emptyStore()
            ..dataFile = const PrefsStateStore('second.data')
            ..addTask(title: 'Made here');
          store.setPrefs((p) => p.accent = 'rose');
          final second = AccountController(store)
            ..stateStore = const PrefsStateStore('second.sync');
          await second.setServer(server);
          int? asked;
          await second.signIn(
            email: e,
            password: pw,
            askMerge: (n) async {
              asked = n;
              return merge;
            },
          );
          await second.syncNow();
          expect(asked, 1);
          final titles = {for (final t in store.tasks) t.title};
          expect(
            titles,
            merge ? {'From the account', 'Made here'} : {'From the account'},
          );
          if (merge) {
            await first.syncNow();
            expect({
              for (final t in first.store.tasks) t.title,
            }, contains('Made here'));
          }
          await first.signOut();
          await second.signOut();
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }

    test(
      'SY-A-4b: signing back in after keeping the data goes on from it, asking nothing',
      () async {
        final (first, e) = await account('resume');
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        final second = AccountController(
          emptyStore()..dataFile = const PrefsStateStore('second.data'),
        )..stateStore = const PrefsStateStore('second.sync');
        await second.setServer(server);
        await second.signIn(email: e, password: pw);
        await second.syncNow();
        expect(
          {for (final t in second.store.tasks) t.title},
          {'From the account'},
        );

        await second.signOut(keepState: true);
        second.store.addTask(title: 'Made while signed out');
        final shared = first.store.tasks.single;
        first.store.updateTask(shared, (t) => t.title = 'Renamed elsewhere');
        await first.syncNow();

        var asked = false;
        await second.signIn(
          email: e,
          password: pw,
          askMerge: (n) async {
            asked = true;
            return true;
          },
        );
        await second.syncNow();
        expect(asked, isFalse);
        expect(
          {for (final t in second.store.tasks) t.title},
          {'Renamed elsewhere', 'Made while signed out'},
        );
        await first.syncNow();
        expect(
          {for (final t in first.store.tasks) t.title},
          {'Renamed elsewhere', 'Made while signed out'},
        );
        await first.signOut();
        await second.signOut();
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'SY-A-4b: a session the server ends keeps the data and offers signing in again, email filled in',
      () async {
        final (first, e) = await account('ended');
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        final second = AccountController(
          emptyStore()..dataFile = const PrefsStateStore('ended.data'),
        )..stateStore = const PrefsStateStore('ended.sync');
        await second.setServer(server);
        await second.signIn(email: e, password: pw);
        await second.syncNow();
        second.store.addTask(title: 'Made here');

        await authed(first.session!).revokeSession(second.session!.deviceId);
        // The app signs itself out in the background after the refused round, and says so at the end.
        final signedOut = Completer<void>();
        second.addListener(() {
          if (!second.signedIn && !signedOut.isCompleted) signedOut.complete();
        });
        await second.syncNow();
        await signedOut.future.timeout(const Duration(seconds: 30));
        expect(second.signedIn, isFalse);
        expect(second.signedOutByServer, isTrue);
        expect(second.offerSignIn, isTrue);
        expect(second.signedOutEmail, e);
        expect(
          {for (final t in second.store.tasks) t.title},
          {'From the account', 'Made here'},
        );

        // A restart still knows whose session it was.
        final later = AccountController(second.store)
          ..stateStore = const PrefsStateStore('ended.sync');
        await later.load();
        expect(later.signedOutEmail, e);
        expect(later.offerSignIn, isFalse, reason: 'offered when it happens');

        await later.signIn(email: e, password: pw);
        expect(later.signedOutByServer, isFalse);
        expect(later.signedOutEmail, isNull);
        await later.syncNow();
        await first.syncNow();
        expect(
          {for (final t in first.store.tasks) t.title},
          {'From the account', 'Made here'},
        );
        await first.signOut();
        await later.signOut();
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  test(
    'SY-A-10b: signing out and in again from one install leaves one device, with its name',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final e = email('install');
      final other = (await signUp(
        AtlasApi(server),
        email: e,
        password: pw,
        deviceName: 'Phone',
      )).session;
      final c = AccountController(emptyStore());
      await c.setServer(server);
      await c.signIn(email: e, password: pw);
      // Signed out without reaching the server: its session stays live there.
      await c.signOut(serverToo: false);
      await c.signIn(email: e, password: pw);
      final list = await authed(other).sessions();
      expect(list, hasLength(2), reason: 'Phone, and this install once');
      final mine = list.firstWhere(
        (s) => s['device_id'] == c.session!.deviceId,
      );
      expect('${mine['device_name']}', isNotEmpty);
      await c.signOut();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'DT-2: offline, the export password is checked against the slot kept online',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final e = email('offline');
      final c = AccountController(emptyStore());
      await c.setServer(server);
      await c.signUp(email: e, password: pw);
      expect(await c.verifyPassword(pw), isTrue); // online; keeps the check
      // The same device, later, with its server out of reach.
      final saved =
          jsonDecode((await c.vault.read('atlas.account.v1'))!) as Map;
      await c.vault.write(
        'atlas.account.v1',
        jsonEncode({...saved, 'server': 'http://127.0.0.1:9'}),
      );
      final later = AccountController(emptyStore());
      await later.load();
      expect(await later.verifyPassword(pw), isTrue);
      expect(await later.verifyPassword('not the password'), isFalse);
      later.dispose();
      await c.signOut();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-S-16: signing back in after the data was lost deletes nothing and brings it back',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final e = email('lost');
      final c = AccountController(emptyStore());
      await c.setServer(server);
      await c.signUp(email: e, password: pw);
      c.store.addTask(title: 'Precious');
      c.store.prefs.weekStartsOn = 0;
      c.store.changed();
      await c.syncNow();
      // The server ended the session: the sync state is still there, the data is not.
      await c.vault.delete('atlas.account.v1');
      c.dispose();
      await (await SharedPreferences.getInstance()).remove('atlas.v1');
      final empty = emptyStore();
      await empty.load();
      expect(empty.dataMissing, isTrue);
      final back = AccountController(empty);
      await back.load();
      empty.addTask(title: 'Written meanwhile');
      await back.signIn(email: e, password: pw);
      await back.syncNow();
      expect(empty.liveTasks.map((t) => t.title).toSet(), {
        'Precious',
        'Written meanwhile',
      });
      expect(empty.prefs.weekStartsOn, 0);
      back.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SY-A-4: a round under way at sign-out neither fills the cleared store nor deletes on the server',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final e = email('midround');
      final c = AccountController(emptyStore());
      await c.setServer(server);
      await c.signUp(email: e, password: pw);
      c.store.addTask(title: 'Mine');
      await c.syncNow();
      final engine = c.engine!;
      // Held just before the round looks at the data again.
      final reached = Completer<void>(), go = Completer<void>();
      engine.hydrateKeys = () async {
        reached.complete();
        await go.future;
        return false;
      };
      final round = engine.sync();
      await reached.future;
      await c.signOut(serverToo: false);
      await c.store.forgetAccountData();
      go.complete();
      await round;
      expect(c.store.tasks, isEmpty);
      expect(engine.pending, 0);
      expect(await c.stateStore.read(), isNull);

      await c.signIn(email: e, password: pw);
      await c.syncNow();
      expect(c.store.liveTasks.single.title, 'Mine');
      c.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'L-6: what another device restored is not removed by a device that was away',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final e = email('sweep');
      final c = AccountController(emptyStore());
      await c.setServer(server);
      await c.signUp(email: e, password: pw);
      final t = c.store.addTask(title: 'Wanted after all');
      c.store.deleteTask(t);
      c.store.task(t.id)!.deletedAt = c.store.now - 31 * 86400000;
      c.store.changed();
      await c.syncNow();

      final other = await signIn(AtlasApi(server), email: e, password: pw);
      final b = emptyStore();
      final eb = SyncEngine(
        host: TodoSyncHost(b),
        api: authed(other),
        keyring: Keyring(dek: other.dek),
        state: SyncState(userId: other.userId, node: other.deviceId),
      );
      await eb.sync();
      b.restoreTasks([b.task(t.id)!]);
      await eb.sync();

      await c.sweepTrash();
      expect(c.store.liveTasks.single.title, 'Wanted after all');

      // Out of the server's reach it cannot know, and removes nothing.
      c.store.deleteTask(c.store.task(t.id)!);
      c.store.task(t.id)!.deletedAt = c.store.now - 31 * 86400000;
      c.store.changed();
      await c.syncNow();
      final saved =
          jsonDecode((await c.vault.read('atlas.account.v1'))!) as Map;
      await c.vault.write(
        'atlas.account.v1',
        jsonEncode({...saved, 'server': 'http://127.0.0.1:9'}),
      );
      c.dispose();
      final away = AccountController(c.store);
      await away.load();
      await away.sweepTrash();
      expect(c.store.trashItems.single.name, 'Wanted after all');
      away.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
