// SY-U-1, SY-U-1b, SY-U-3…8: what the sync badge and Sync details say about a slow or unreachable server,
// a fast clock, rejected changes, projects without a key, changes dropped for a left project,
// Resync, and a server that needs a newer app; signed in to an in-memory server. SY-S-12, SY-S-16:
// the data is saved before its sync state, and lost data is rebuilt, never pushed as deletes.

import 'dart:convert';

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:atlas/sync/todo_sync.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/sync_badge.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/wire.dart' show Keyring, Operation;
import 'package:atlas_client/crypto/keys.dart' show generateKey;
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/entity.dart' show MappedEntity;
import 'package:atlas_client/hlc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'sidebar_polish_test.dart' show fakeSession;
import 'support/app.dart';
import 'sync_engine_test.dart' show FakeApi, FakeServer, emptyStore;

void main() {
  /// The app, signed in to an in-memory server.
  Future<(AccountController, SyncEngine, FakeApi)> signedIn(
    WidgetTester tester,
  ) async {
    final store = await pumpApp(tester);
    final account = AccountScope.maybeOf(tester.element(find.byType(Sidebar)))!;
    final api = FakeApi(FakeServer());
    final engine = SyncEngine(
      host: TodoSyncHost(store),
      api: api,
      keyring: Keyring(dek: generateKey()),
      state: SyncState(userId: 'u1', node: 'd1'),
    );
    account
      ..session = fakeSession()
      ..engine = engine;
    engine.addListener(account.notifyListeners);
    account.notifyListeners();
    await settle(tester);
    return (account, engine, api);
  }

  String badgeWord(WidgetTester tester) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(SyncBadge),
          matching: find.byType(Text),
        ),
      )
      .first
      .data!;

  Future<void> openDetails(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('sync-badge')));
    await settle(tester);
  }

  testWidgets(
    'SY-U-1: a busy server reads Slow; no answer with a network reads Unreachable',
    (tester) async {
      final (account, engine, _) = await signedIn(tester);
      engine
        ..phase = SyncPhase.error
        ..lastError = ApiError(429, 'too many requests');
      account.notifyListeners();
      await settle(tester);
      expect(badgeWord(tester), 'Slow');
      // N-27: trouble is announced as it starts.
      expect([for (final a in tester.takeAnnouncements()) a.message], ['Slow']);

      engine
        ..phase = SyncPhase.offline
        ..lastError = NetworkError('connection refused');
      account.networkUp = false;
      account.notifyListeners();
      await settle(tester);
      expect(badgeWord(tester), 'Offline');

      account.networkUp = true;
      account.notifyListeners();
      await settle(tester);
      expect(badgeWord(tester), 'Unreachable');
      expect(
        [for (final a in tester.takeAnnouncements()) a.message],
        ['Offline', 'Unreachable'],
      );
      await openDetails(tester);
      expect(find.textContaining('can’t reach the server'), findsOneWidget);

      // N-27: the way back is said once; the routine rounds after it are not.
      engine
        ..phase = SyncPhase.idle
        ..lastError = null;
      account.notifyListeners();
      await settle(tester);
      engine.phase = SyncPhase.syncing;
      account.notifyListeners();
      await settle(tester);
      engine.phase = SyncPhase.idle;
      account.notifyListeners();
      await settle(tester);
      expect(
        [for (final a in tester.takeAnnouncements()) a.message],
        ['Synced'],
      );
    },
  );

  testWidgets(
    'SY-U-3/4/6: a fast clock, rejected changes and dropped changes, each dismissible',
    (tester) async {
      final (account, engine, _) = await signedIn(tester);
      final t = account.store.liveTasks.first;
      engine.clockSkewMs = 3 * 60000;
      engine.state.rejected.addAll([
        RejectedChange(
          opId: 'op1',
          kind: 'task',
          entityId: t.id,
          field: 'title',
          status: 403,
          message: 'forbidden: commenters cannot edit tasks',
          atMs: DateTime.now().millisecondsSinceEpoch,
        ),
        RejectedChange(
          opId: 'op2',
          kind: 'comment',
          entityId: 'c1',
          status: 413,
          message: 'payload too large',
          atMs: DateTime.now().millisecondsSinceEpoch,
        ),
      ]);
      engine.state.leftDiscarded = 2;
      await openDetails(tester);

      expect(find.text('This device’s clock is 3 min fast'), findsOneWidget);
      expect(find.text('2 rejected changes'), findsOneWidget);
      expect(find.text('Task · ${t.title}'), findsOneWidget);
      expect(
        find.textContaining('forbidden: commenters cannot edit tasks'),
        findsOneWidget,
      );
      expect(find.textContaining('Too large to sync'), findsOneWidget);
      expect(
        find.text('2 queued changes to projects you left were discarded'),
        findsOneWidget,
      );

      await tester.tap(
        find.byTooltip('Remove this rejected change from the list').first,
      );
      await settle(tester);
      expect(find.text('1 rejected change'), findsOneWidget);
      expect(engine.state.rejected.single.opId, 'op2');
      await tester.tap(find.text('Clear all'));
      await settle(tester);
      expect(find.byKey(const ValueKey('sync-rejected')), findsNothing);

      await tester.tap(find.byTooltip('Dismiss'));
      await settle(tester);
      expect(find.textContaining('projects you left'), findsNothing);
      expect(engine.state.leftDiscarded, 0);
    },
  );

  testWidgets(
    'SY-U-3/4: slow clock skew and saved_filter/other rejected entity kinds',
    (tester) async {
      final (account, engine, _) = await signedIn(tester);
      final now = DateTime.now().millisecondsSinceEpoch;
      engine.clockSkewMs = -4 * 60000;
      engine.state.rejected.addAll([
        RejectedChange(
          opId: 'r1',
          kind: 'saved_filter',
          entityId: 'f1',
          status: 422,
          message: 'bad query',
          atMs: now,
        ),
        RejectedChange(
          opId: 'r2',
          kind: 'reminder',
          entityId: 'rem1',
          status: 422,
          message: 'invalid',
          atMs: now,
        ),
        RejectedChange(
          opId: 'r3',
          kind: 'attachment',
          entityId: 'att1',
          status: 422,
          message: 'invalid',
          atMs: now,
        ),
        RejectedChange(
          opId: 'r4',
          kind: 'activity',
          entityId: 'act1',
          status: 422,
          message: 'invalid',
          atMs: now,
        ),
        RejectedChange(
          opId: 'r5',
          kind: 'focus_session',
          entityId: 'fs1',
          status: 422,
          message: 'invalid',
          atMs: now,
        ),
        RejectedChange(
          opId: 'r6',
          kind: 'habit_checkin',
          entityId: 'hc1',
          status: 422,
          message: 'invalid',
          atMs: now,
        ),
      ]);
      await openDetails(tester);

      expect(find.text('This device’s clock is 4 min slow'), findsOneWidget);
      for (final label in [
        'Filter',
        'Reminder',
        'Attachment',
        'Activity',
        'Focus session',
        'Habit check-in',
      ]) {
        expect(
          find.descendant(of: find.byType(Dialog), matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
    },
  );

  testWidgets('SY-U-5: a project without its key is listed and can be left', (
    tester,
  ) async {
    final (account, engine, api) = await signedIn(tester);
    final p = account.store.activeProjects.first;
    final m = engine.state.entities['member'] = SyncedEntity('project_member');
    for (final f in {
      'project_id': p.id,
      'user_id': 'u1',
      'state': 'active',
      'role': 'editor',
    }.entries) {
      m.lww.set(f.key, f.value, const Hlc(1, 0, 'server'));
    }
    await openDetails(tester);
    expect(find.text('Projects without a key'), findsOneWidget);
    expect(find.text(p.name), findsWidgets);

    await tester.tap(find.byKey(ValueKey('keyless-leave-${p.id}')));
    await settle(tester);
    expect(
      find.textContaining('You will no longer be a member of ${p.name}'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('keyless-leave-go')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(tester);
    expect(api.removed, [(p.id, 'u1')]);
  });

  testWidgets('SY-U-7: Resync asks first, then says it is done', (
    tester,
  ) async {
    final (account, engine, api) = await signedIn(tester);
    await openDetails(tester);
    await tester.tap(find.byKey(const ValueKey('sync-resync')));
    await settle(tester);
    expect(find.text('Resync this device?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('resync-go')));
    await tester.runAsync(() async {
      while (engine.phase == SyncPhase.syncing || engine.lastSynced == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await settle(tester);
    expect(
      find.text(
        'Resync complete. This device now has a fresh copy from the server.',
      ),
      findsOneWidget,
    );
    expect(api.server.log, isNotEmpty, reason: 'the queue went out');
  });

  testWidgets(
    'SY-U-8: a server that needs a newer app says so in the badge and a banner; Try again syncs',
    (tester) async {
      final (account, engine, _) = await signedIn(tester);
      expect(find.byKey(const Key('update-banner')), findsNothing);
      engine
        ..phase = SyncPhase.error
        ..lastError = UpgradeRequired(8, null);
      account.notifyListeners();
      await settle(tester);
      expect(badgeWord(tester), 'Update needed');
      expect(
        find.text('Atlas Todo needs an update to keep syncing'),
        findsOneWidget,
      );
      expect(
        find.text(
          'This server now needs a newer version of the app. Your changes stay on this device until you update.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Try again'));
      await tester.runAsync(() async {
        while (engine.phase != SyncPhase.idle) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await settle(tester);
      expect(find.byKey(const Key('update-banner')), findsNothing);
      // SY-U-1b: a round asked for spins for at least 0.6 s.
      expect(badgeWord(tester), 'Syncing…');
      await tester.pump(AccountController.spinMin);
      expect(badgeWord(tester), 'Synced');
    },
  );

  test(
    'SY-U-8: after a 426, edits and the timer start no round; Try again does',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        'atlas.account.v1': jsonEncode(fakeSession().toJson()),
      });
      final syncs = <String>[];
      await http.runWithClient(
        () async {
          final account = AccountController(emptyStore())
            ..stateStore = const PrefsStateStore();
          await account.load();
          Future<void> until(bool Function() done) async {
            for (var i = 0; i < 250 && !done(); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
          }

          await until(() => account.updateRequired);
          expect(account.syncStatus, SyncStatus.updateRequired);
          final after = syncs.length;
          expect(after, greaterThan(0));

          account.store.addTask(title: 'Written while refused');
          await Future<void>.delayed(const Duration(milliseconds: 2500));
          expect(syncs.length, after, reason: 'no round for the edit');

          await account.syncNow();
          expect(syncs.length, greaterThan(after));
          expect(account.updateRequired, isTrue);
          account.dispose();
        },
        () => MockClient((r) async {
          if (r.url.path.startsWith('/sync')) syncs.add(r.url.path);
          return http.Response(
            jsonEncode({'error': 'upgrade required', 'min_protocol': 8}),
            426,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
    },
  );

  /// A server that answers every sync call with nothing new, recording the paths asked and the ops
  /// pushed.
  MockClient quietServer(List<String> paths, [List<Map>? pushed]) =>
      MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path == '/sync/push') {
          pushed?.addAll(
            ((jsonDecode(r.body) as Map)['operations'] as List).cast<Map>(),
          );
        }
        final body = switch (r.url.path) {
          '/sync/snapshot' || '/sync/pull' => {'operations': [], 'cursor': 0},
          _ => <String, Object?>{},
        };
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('SY-U-1b: Syncing… shows for changes going out or coming in and for Sync now, never for a check', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'atlas.account.v1': jsonEncode(fakeSession().toJson()),
    });
    // The server's op log (the cursor is its length); down, it answers nothing.
    final log = <Object?>[];
    var down = false;
    await http.runWithClient(
      () async {
        final account = AccountController(emptyStore())
          ..stateStore = const PrefsStateStore();
        final seen = <SyncStatus>[];
        account.addListener(() => seen.add(account.syncStatus));
        await account.load();
        final engine = account.engine!;
        // The first round pushes the new account's own records; let it end.
        await until(() => engine.lastSynced != null);
        await until(() => account.syncStatus == SyncStatus.synced);

        // An edit goes out.
        seen.clear();
        final before = log.length;
        account.store.addTask(title: 'Milk');
        await until(
          () => log.length > before && engine.phase == SyncPhase.idle,
        );
        expect(seen, contains(SyncStatus.syncing));
        await until(() => account.syncStatus == SyncStatus.synced);

        // Its own op coming back, and nothing new: checks.
        seen.clear();
        await account.syncInBackground();
        await account.syncInBackground();
        expect(seen, isNot(contains(SyncStatus.syncing)));
        expect(account.syncStatus, SyncStatus.synced);

        // A change from another device comes in.
        final op = Operation.set(
          id: 'op-b1',
          entity: 'task',
          entityId: 'task-b1',
          field: 'title',
          value: 'From the phone',
          ts: Hlc(DateTime.now().millisecondsSinceEpoch, 0, 'd2'),
        );
        log.add(
          await engine.codec.encode(
            op,
            // The personal key, as for the task written here.
            engine.keyForEntity('task', account.store.tasks.first.id)!,
            engine.keyring,
          ),
        );
        seen.clear();
        await account.syncInBackground();
        expect(
          account.store.tasks.map((t) => t.title),
          contains('From the phone'),
        );
        expect(seen, contains(SyncStatus.syncing));

        // Sync now spins even with nothing to move, and for at least 0.6 s.
        await until(() => account.syncStatus == SyncStatus.synced);
        seen.clear();
        await account.syncNow();
        expect(account.syncStatus, SyncStatus.syncing);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(account.syncStatus, SyncStatus.synced);

        // A check after a failed round keeps its word until a round succeeds.
        down = true;
        await account.syncInBackground();
        final trouble = account.syncStatus;
        expect(trouble, isIn([SyncStatus.offline, SyncStatus.unreachable]));
        seen.clear();
        await account.syncInBackground();
        expect(seen.toSet(), {trouble});
        down = false;
        await account.syncInBackground();
        expect(seen, isNot(contains(SyncStatus.syncing)));
        expect(account.syncStatus, SyncStatus.synced);
        account.dispose();
      },
      () => MockClient((r) async {
        if (down) throw http.ClientException('connection refused', r.url);
        if (r.url.path == '/sync/push') {
          log.addAll((jsonDecode(r.body) as Map)['operations'] as List);
        }
        final since = int.tryParse(r.url.queryParameters['since'] ?? '');
        final body = switch (r.url.path) {
          '/sync/snapshot' => {'operations': log, 'cursor': log.length},
          '/sync/pull' => {
            'operations': log.sublist(since ?? 0),
            'cursor': log.length,
          },
          _ => <String, Object?>{},
        };
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  test(
    'SY-S-12: the data is saved before the sync state that matches it',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        'atlas.account.v1': jsonEncode(fakeSession().toJson()),
      });
      final writes = <(String, String)>[];
      final paths = <String>[];
      await http.runWithClient(() async {
        final store = emptyStore()..dataFile = _Recorded('data', writes);
        final account = AccountController(store)
          ..stateStore = _Recorded('state', writes);
        await account.load();
        store.addTask(title: 'Saved first');
        await account.syncNow();
        final stateIndex = writes.indexWhere(
          (w) => w.$1 == 'state' && w.$2.contains('Saved first'),
        );
        expect(stateIndex, isNot(-1));
        expect(
          writes
              .take(stateIndex)
              .any((w) => w.$1 == 'data' && w.$2.contains('Saved first')),
          isTrue,
        );
        account.dispose();
      }, () => quietServer(paths));
    },
  );

  test('SY-S-16: a data file that does not read is kept aside before anything is saved over it', () async {
    SharedPreferences.setMockInitialValues({'atlas.v1': '{"tasks": [trunc'});
    final store = emptyStore();
    await store.load();
    expect(store.dataMissing, isTrue);
    expect(store.tasks, isEmpty);
    store.addTask(title: 'After');
    await store.saveNow();
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('atlas.v1.unreadable'), '{"tasks": [trunc');
    expect(sp.getString('atlas.v1'), contains('After'));
  });

  test('SY-S-16: data gone while its sync state is not is rebuilt from the server, never deleted there', () async {
    final state = SyncState(userId: 'u1', node: 'd1');
    state.entities['t1'] = SyncedEntity('task')
      ..lww.set('title', 'Kept', const Hlc(1, 0, 'd1'));
    state.baseline['t1'] = const MappedEntity('task', {'title': 'Kept'});
    SharedPreferences.setMockInitialValues({
      PrefsStateStore.stateKey: jsonEncode(state.toJson()),
    });
    FlutterSecureStorage.setMockInitialValues({
      'atlas.account.v1': jsonEncode(fakeSession().toJson()),
    });
    final paths = <String>[];
    final pushed = <Map>[];
    await http.runWithClient(() async {
      final store = emptyStore();
      await store.load(); // as at launch: no data found
      final account = AccountController(store)
        ..stateStore = const PrefsStateStore();
      await account.load();
      await until(() => paths.contains('/sync/snapshot'));
      expect(paths, contains('/sync/snapshot'));
      expect(pushed.where((o) => o['op'] == 'delete'), isEmpty);
      account.dispose();
    }, () => quietServer(paths, pushed));
  });
}

class _Recorded implements SyncStateStore {
  _Recorded(this.name, this.log);
  final String name;
  final List<(String, String)> log;
  String? _doc;

  @override
  Future<String?> read() async => _doc;

  @override
  Future<void> write(String json) async {
    _doc = json;
    log.add((name, json));
  }

  @override
  Future<void> clear() async => _doc = null;

  @override
  Future<void> aside(String raw) async => log.add(('$name.unreadable', raw));
}
