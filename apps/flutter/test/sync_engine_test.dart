// The sync engine between two devices (spec/sync.md SY-S-*, SY-M-*): against an in-memory server
// that keeps the sealed wire ops, and once against a running atlas-server when one answers.

import 'dart:convert';
import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas_client/crypto/field.dart';
import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/hlc.dart';
import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/sync/mapping.dart';
import 'package:atlas/sync/session_vault.dart';
import 'package:atlas/sync/state_store.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/wire.dart';
import 'package:atlas_client/crypto/primitives.dart';
import 'package:atlas_client/policy.dart';
import 'package:atlas/core/swipe.dart';
import 'package:atlas/sync/todo_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_server_test.dart' show serverUp, server, uuid;

/// A server that stores wire ops in order, each with a sequence number; the cursor is the last
/// one seen, so purging entries does not move anyone's place.
class FakeServer {
  final log = <Map<String, Object?>>[];
  int _seq = 0;
  void add(Iterable<Map<String, Object?>> ops) => log.addAll([
    for (final o in ops) {...o, '_seq': ++_seq},
  ]);
  int get cursor => _seq;
  List<Map<String, Object?>> since(int c) => [
    for (final o in log)
      if ((o['_seq'] as int) > c) o,
  ];
}

class FakeApi extends AtlasApi {
  FakeApi(this.server) : super('http://fake');
  final FakeServer server;
  bool offline = false;

  /// Answers the next pull with 410 (the cursor's ops were purged).
  bool expired = false;

  /// When set, a push delivers only the ops this keeps and then fails, as a connection cut off
  /// partway through an upload does: other devices see part of an entity.
  bool Function(Map<String, Object?> op)? deliverOnly;

  /// The server's clock, when a test sets one: ops stamped more than five minutes past it are
  /// refused with `clock_skew`, as atlas-server does.
  int? serverNow;

  /// SY-S-13: refuses a push holding an op this answers for, with the error it returns, as
  /// atlas-server refuses a whole batch for one op at fault.
  ApiError? Function(Map<String, Object?> op)? refuse;

  /// Members removed through the API: (project, user).
  final removed = <(String, String)>[];

  @override
  Future<void> removeMember(String projectId, String userId) async {
    if (offline) throw NetworkError('offline');
    removed.add((projectId, userId));
  }

  @override
  Future<Map> push(List<Map<String, Object?>> operations) async {
    if (offline) throw NetworkError('offline');
    final refuse = this.refuse;
    if (refuse != null) {
      for (final o in operations) {
        final e = refuse(o);
        if (e != null) throw e;
      }
    }
    final now = serverNow;
    if (now != null &&
        operations.any(
          (o) => ((o['ts'] as Map)['wall_ms'] as int) > now + 5 * 60 * 1000,
        )) {
      throw ApiError(400, 'clock skew', {
        'code': 'clock_skew',
        'server_time': now,
      });
    }
    final keep = deliverOnly;
    if (keep != null) {
      server.add(operations.where(keep).toList());
      throw NetworkError('cut off');
    }
    server.add(operations);
    return {'cursor': server.cursor, 'applied': operations.length};
  }

  final dropped = <String>{};

  @override
  Future<Map> legacyKeys({String? next}) async {
    if (offline) throw NetworkError('offline');
    final legacy = <String, String>{}, current = <String>{};
    for (final o in server.log) {
      final id = o['entity_id'] as String, kind = o['entity'] as String;
      if (FieldPolicy().isLegacyWireKind(kind)) {
        if (!dropped.contains(id)) legacy[id] = kind;
      } else {
        current.add(id);
      }
    }
    return {
      'entities': [
        for (final e in legacy.entries)
          {'entity': e.value, 'entity_id': e.key, 'covered': false},
      ],
    };
  }

  @override
  Future<int> dropLegacy(List<Map<String, String>> keys) async {
    for (final k in keys) {
      dropped.add(k['entity_id']!);
    }
    server.log.removeWhere(
      (o) =>
          dropped.contains(o['entity_id']) &&
          FieldPolicy().isLegacyWireKind(o['entity'] as String),
    );
    return keys.length;
  }

  @override
  Future<Map> pull(int since) async {
    if (offline) throw NetworkError('offline');
    if (expired) {
      expired = false;
      throw ApiError(410, 'cursor expired', {'code': 'cursor_expired'});
    }
    return {'operations': server.since(since), 'cursor': server.cursor};
  }

  @override
  Future<Map> snapshot({String? next, int limit = 500}) async {
    if (offline) throw NetworkError('offline');
    return {'operations': server.log.toList(), 'cursor': server.cursor};
  }
}

class _MemStateStore implements SyncStateStore {
  _MemStateStore([this.value]);
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String json) async => value = json;
  @override
  Future<void> clear() async => value = null;
  @override
  Future<void> aside(String raw) async {}
}

class _MemVault implements SessionVault {
  final _map = <String, String>{};
  @override
  Future<String?> read(String name) async => _map[name];
  @override
  Future<void> write(String name, String value) async => _map[name] = value;
  @override
  Future<void> delete(String name) async => _map.remove(name);
  @override
  Future<bool> get durable async => true;
}

final lexicons = QuickAddLexicons.fromJson(
  File('assets/quick_add_lexicons.json').readAsStringSync(),
);

AppStore emptyStore() => AppStore(lexicons);

SyncEngine device(AppStore store, AtlasApi api, Keyring ring) => SyncEngine(
  host: TodoSyncHost(store),
  api: api,
  keyring: ring,
  state: SyncState(userId: 'u', node: uuid()),
);

void main() async {
  final up = await serverUp();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('two devices through a server', () {
    late FakeServer srv;
    late AppStore a, b;
    late SyncEngine ea, eb;
    setUp(() {
      srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      a = emptyStore();
      b = emptyStore();
      ea = device(a, FakeApi(srv), ring);
      eb = device(b, FakeApi(srv), ring);
    });

    test(
      'SY-S-2/5: a task, its edit and its deletion reach the other device',
      () async {
        final p = a.addProject('Home');
        final t = a.addTask(title: 'Buy milk', projectId: p.id, priority: 2);
        await ea.sync();
        expect(
          srv.log.every(
            (w) =>
                w['entity'] == 'todo.sealed' || w['entity'] == 'todo.project',
          ),
          isTrue,
        );
        expect(
          srv.log.any((w) => '${w['value']}'.contains('Buy milk')),
          isFalse,
          reason: 'values are sealed',
        );

        await eb.sync();
        expect(b.tasks.single.title, 'Buy milk');
        expect(b.tasks.single.projectId, p.id);
        expect(b.tasks.single.priority, 2);
        expect(b.projects.single.name, 'Home');

        b.tasks.single.title = 'Buy oat milk';
        b.changed();
        await eb.sync();
        await ea.sync();
        expect(a.tasks.single.title, 'Buy oat milk');

        a.purge(a.tasks.single);
        await ea.sync();
        await eb.sync();
        expect(b.tasks, isEmpty);
        expect(t.id, isNotEmpty);
      },
    );

    test('SY-S-5b: a device that sees part of a task never writes back the defaults it filled in', () async {
      final t = a.addTask(title: 'Make the bed');
      a.toggleTask(t);
      final created = t.createdAt;
      final api = ea.api as FakeApi;
      // Every other field gets through; the rest is still on its way.
      var n = 0;
      api.deliverOnly = (_) => (n++).isEven;
      await ea.sync();
      api.deliverOnly = null;

      await eb.sync(); // B shows the task, filled in with defaults
      await eb.sync(); // and must not take those defaults for its own edits
      await ea.sync(); // the rest arrives
      await eb.sync();
      await ea.sync();
      for (final s in [a, b]) {
        expect(s.tasks.single.isCompleted, isTrue);
        expect(s.tasks.single.createdAt, created);
      }
    });

    test('SY-S-3: concurrent edits of different fields both survive', () async {
      a.addTask(title: 'Report');
      await ea.sync();
      await eb.sync();
      a.tasks.single.title = 'Quarterly report';
      a.changed();
      b.tasks.single.priority = 1;
      b.changed();
      await ea.sync();
      await eb.sync();
      await ea.sync();
      for (final s in [a, b]) {
        expect(s.tasks.single.title, 'Quarterly report');
        expect(s.tasks.single.priority, 1);
      }
    });

    test('SY-S-4: edits made offline are kept and pushed later', () async {
      final api = ea.api as FakeApi;
      api.offline = true;
      a.addTask(title: 'Offline');
      await ea.sync();
      expect(ea.phase, SyncPhase.offline);
      expect(ea.pending, greaterThan(0));
      api.offline = false;
      await ea.sync();
      expect(ea.pending, 0);
      await eb.sync();
      expect(b.tasks.single.title, 'Offline');
    });

    test(
      'SY-M-2: labels, filters, sections, habits and check-ins round-trip',
      () async {
        final p = a.addProject('Work');
        a.addSection(p.id, 'Doing');
        final l = a.addLabel('urgent');
        a.addFilter('Urgent', '@urgent', '#ef4444');
        final h = a.addHabit('Read', '#22c55e');
        a.setCheckin(h, a.todayKey, CheckinState.done);
        await ea.sync();
        await eb.sync();
        expect(b.sections.single.name, 'Doing');
        expect(b.labels.single.id, l.id);
        expect(b.filters.single.query, '@urgent');
        expect(b.habits.single.name, 'Read');
        expect(b.checkins.single.date, a.todayKey);
        expect(
          srv.log.where((w) => w['entity_id'] == checkinId(h.id, a.todayKey)),
          isNotEmpty,
        );

        // Unchecking deletes the check-in on the other device too.
        b.setCheckin(b.habits.single, b.todayKey, null);
        await eb.sync();
        await ea.sync();
        expect(a.checkins, isEmpty);
      },
    );

    test('SY-M-3: fields the port does not model are kept', () async {
      final p = a.addProject('Icons');
      await ea.sync();
      // Another client sets an icon the port has no field for.
      final ring = ea.keyring;
      final op = Operation.set(
        id: uuid(),
        entity: 'project',
        entityId: p.id,
        field: 'icon',
        value: 'rocket',
        ts: Hlc(ea.state.clock!.wallMs + 1, 0, uuid()),
      );
      srv.add([
        await ea.codec.encode(
          op,
          ScopeKey(ring.dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
      ]);
      await ea.sync();
      a.projects.single.name = 'Renamed';
      a.changed();
      await ea.sync();
      expect(ea.state.entities[p.id]!.lww.visible['icon'], 'rocket');
      expect(ea.state.entities[p.id]!.lww.visible['name'], 'Renamed');
      expect(srv.log.where((w) => w['op'] == 'delete'), isEmpty);
    });

    test('PF-1, SY-M-3: a folder and the project inside it reach the other device and stay', () async {
      final f = a.addProject('Work', folder: true);
      a.addProject('Clients', parentId: f.id);
      await ea.sync();
      await eb.sync();
      await ea.sync();
      for (final s in [a, b]) {
        expect(s.activeFolders.map((x) => x.name), ['Work']);
        expect(
          s.projects.singleWhere((x) => x.name == 'Clients').parentId,
          f.id,
        );
      }
    });

    test('P-7, SE-2: favourites and projects in the menu reach the other device, never written to the project', () async {
      await eb.sync(); // the second device is in, as after its sign-in
      final p = a.addProject('Shared');
      await ea.sync();
      final before = srv.log.length;
      a.toggleFavoriteProject(p);
      a.setPrefs((x) => x.projectPinned[p.id] = false);
      await ea.sync();
      expect(
        srv.log.skip(before).where((w) => w['entity_id'] == p.id),
        isEmpty,
      );
      await eb.sync();
      expect(b.isFavoriteProject(b.project(p.id)!), isTrue);
      expect(b.prefs.inMenu(p.id), isFalse);
    });

    test('L-6, SY-M-3: a trashed project is in the other device\'s trash, and a restore comes back', () async {
      final p = a.addProject('Garden');
      a.addTask(title: 'Weed', projectId: p.id);
      await ea.sync();
      await eb.sync();
      a.deleteProject(a.project(p.id)!);
      await ea.sync();
      await eb.sync();
      expect(b.projects, isEmpty);
      expect(b.liveTasks, isEmpty);
      expect(b.trashItems.map((i) => i.name), ['Garden']);
      b.restoreItem(TrashKind.project, p.id);
      await eb.sync();
      await ea.sync();
      expect(a.projects.single.name, 'Garden');
      expect(a.liveTasks.single.title, 'Weed');
      expect(srv.log.where((w) => w['op'] == 'delete'), isEmpty);
    });

    test('SY-S-8: a purged delete never received is not left behind', () async {
      a.addTask(title: 'Gone');
      a.addTask(title: 'Stays');
      await ea.sync();
      await eb.sync();
      expect(b.tasks, hasLength(2));
      final gone = a.tasks.firstWhere((t) => t.title == 'Gone');
      a.purge(gone);
      await ea.sync();
      // The server purges the deleted entity's history; B's cursor is past what is left.
      srv.log.removeWhere((w) => w['entity_id'] == gone.id);
      b.addTask(title: 'Offline edit on B');
      (eb.api as FakeApi).expired = true;
      await eb.sync();
      expect(eb.phase, SyncPhase.idle, reason: '${eb.lastError}');
      expect(b.tasks.map((t) => t.title).toSet(), {
        'Stays',
        'Offline edit on B',
      });
      await ea.sync();
      expect(a.tasks.map((t) => t.title).toSet(), {
        'Stays',
        'Offline edit on B',
      });
    });

    test('sync state survives a restart', () async {
      a.addTask(title: 'Persisted');
      await ea.sync();
      final restored = SyncState.fromJson(ea.state.toJson());
      expect(restored.cursor, ea.state.cursor);
      expect(restored.entities.length, ea.state.entities.length);
      expect(restored.baseline.keys, ea.state.baseline.keys);
      final again = SyncEngine(
        host: TodoSyncHost(a),
        api: ea.api,
        keyring: ea.keyring,
        state: restored,
      );
      expect(again.diffLocal(), 0, reason: 'nothing changed since');
    });

    test('SY-S-12: stamps are kept against a node table; the older form still reads', () async {
      for (var i = 0; i < 20; i++) {
        a.addTask(title: 'Task $i', notes: 'n$i');
      }
      await ea.sync();
      await eb.sync();
      final j = eb.state.toJson();
      expect(j['v'], 2);
      expect(j['nodes'], hasLength(2), reason: 'two devices wrote');
      final restored = SyncState.fromJson(jsonDecode(jsonEncode(j)) as Map);
      for (final e in eb.state.entities.entries) {
        final r = restored.entities[e.key]!;
        expect(r.kind, e.value.kind);
        expect(r.lww.deletedAt, e.value.lww.deletedAt);
        for (final f in e.value.lww.fields.entries) {
          expect(r.lww.fields[f.key]!.ts, f.value.ts);
          expect(jsonEqual(r.lww.fields[f.key]!.value, f.value.value), isTrue);
        }
      }
      // Version 1 wrote each stamp as a map.
      final v1 = {
        ...j,
        'v': null,
        'nodes': null,
        'entities': {
          for (final e in eb.state.entities.entries) e.key: e.value.toJson(),
        },
      };
      final old = SyncState.fromJson(jsonDecode(jsonEncode(v1)) as Map);
      expect(old.entities.keys, eb.state.entities.keys);
      final anyTs = eb.state.entities.values.first.lww.fields.values.first.ts;
      expect(old.entities.values.first.lww.fields.values.first.ts, anyTs);
      // The stamps, against the node table, take far less room than v1's maps.
      expect(
        jsonEncode([j['entities'], j['nodes']]).length,
        lessThan(jsonEncode(v1['entities']).length * 0.6),
      );
    });
  });

  group('refused, left and keyless changes', () {
    late FakeServer srv;
    late FakeApi apiA, apiB;
    late Keyring ring;
    late AppStore a, b;
    late SyncEngine ea, eb;
    setUp(() {
      srv = FakeServer();
      ring = Keyring(dek: generateKey());
      apiA = FakeApi(srv);
      apiB = FakeApi(srv);
      a = emptyStore();
      b = emptyStore();
      ea = device(a, apiA, ring);
      eb = device(b, apiB, ring);
    });

    /// This account's membership of [projectId], as the server writes it.
    void member(SyncEngine e, String projectId, String state, {int at = 1}) {
      final m = e.state.entities['member-$projectId'] ??= SyncedEntity(
        'project_member',
      );
      for (final f in {
        'project_id': projectId,
        'user_id': 'u',
        'state': state,
        'role': 'editor',
      }.entries) {
        m.lww.set(f.key, f.value, Hlc(at, 0, 'server'));
      }
    }

    test('SY-S-13: a change refused for good is undone and listed; the rest still sync', () async {
      final p = a.addProject('Home');
      final t = a.addTask(title: 'Buy milk', projectId: p.id);
      await ea.sync();

      a.updateTask(a.task(t.id)!, (x) => x.title = 'Buy oat milk');
      final other = a.addTask(title: 'Call mum', projectId: p.id);
      apiA.refuse = (o) => o['entity_id'] == t.id
          ? ApiError(403, 'forbidden: commenters cannot edit tasks')
          : null;
      await ea.sync();

      expect(ea.phase, SyncPhase.idle);
      expect(ea.pending, 0);
      expect(a.task(t.id)?.title, 'Buy milk', reason: 'undone on this device');
      expect(ea.state.rejected.single.entityId, t.id);
      expect(ea.state.rejected.single.status, 403);
      expect(
        ea.state.rejected.single.message,
        'forbidden: commenters cannot edit tasks',
      );

      await eb.sync();
      expect(b.task(other.id)?.title, 'Call mum');
      expect(b.task(t.id)?.title, 'Buy milk');

      // Kept across a restart, until dismissed.
      final restored = SyncState.fromJson(
        jsonDecode(jsonEncode(ea.state.toJson())) as Map,
      );
      expect(restored.rejected.single.opId, ea.state.rejected.single.opId);
      await ea.dismissRejected(ea.state.rejected.single.opId);
      expect(ea.state.rejected, isEmpty);
    });

    test('SY-S-13: a 413 is rejected too; an account-wide 403 and a busy server keep the queue', () async {
      final p = a.addProject('Home');
      final big = a.addTask(title: 'x' * 50, projectId: p.id);
      apiA.refuse = (o) =>
          o['entity_id'] == big.id ? ApiError(413, 'payload too large') : null;
      await ea.sync();
      expect(ea.state.rejected.single.status, 413);
      expect(
        a.task(big.id),
        isNull,
        reason: 'never on the server, so gone here',
      );
      apiA.refuse = null;

      a.addTask(title: 'Waits', projectId: p.id);
      for (final e in [
        ApiError(403, 'account_scheduled_deletion', {
          'error': 'account_scheduled_deletion',
          'days_remaining': 20,
        }),
        ApiError(403, 'app not enabled', {
          'error': 'app not enabled',
          'code': 'app_not_enabled',
        }),
        ApiError(429, 'too many requests'),
        ApiError(503, 'busy'),
      ]) {
        apiA.refuse = (_) => e;
        await ea.sync();
        expect(ea.phase, SyncPhase.error, reason: e.message);
        expect(ea.pending, greaterThan(0), reason: e.message);
        expect(ea.state.rejected, hasLength(1), reason: e.message);
      }
      apiA.refuse = null;
      await ea.sync();
      expect(ea.pending, 0);
      expect(a.tasks.any((t) => t.title == 'Waits'), isTrue);
    });

    test('SY-S-13/14, SY-U-5: a project without its key holds back only its own changes; leaving drops them', () async {
      final p = a.addProject('Shared');
      await ea.sync();
      member(ea, p.id, 'active');
      expect(ea.keylessProjects(), [p.id]);

      a.addTask(title: 'In the shared project', projectId: p.id);
      final inbox = a.addTask(title: 'In the inbox');
      await ea.sync();
      expect(ea.pending, greaterThan(0), reason: 'waits for the key');
      await eb.sync();
      expect(
        b.task(inbox.id)?.title,
        'In the inbox',
        reason: 'not held back by the keyless ones',
      );

      await ea.leaveProject(p.id);
      expect(apiA.removed, [(p.id, 'u')]);
      expect(ea.pending, 0);
    });

    test('SY-S-14: queued changes to a project left elsewhere are dropped and counted', () async {
      final p = a.addProject('Shared');
      await ea.sync();
      member(ea, p.id, 'active');
      a.addTask(title: 'Never sent', projectId: p.id);
      await ea.sync();
      expect(ea.pending, greaterThan(0));

      member(ea, p.id, 'removed', at: 2);
      await ea.sync();
      expect(ea.pending, 0);
      expect(ea.state.leftDiscarded, greaterThan(0));
      expect(ea.state.rejected, isEmpty);
      await ea.dismissLeftDiscarded();
      expect(ea.state.leftDiscarded, 0);
    });

    test('SY-S-15: resync takes a fresh copy and keeps the queue', () async {
      final p = a.addProject('Home');
      final ghost = a.addTask(title: 'Gone from the server', projectId: p.id);
      await ea.sync();
      await eb.sync();
      expect(b.task(ghost.id), isNotNull);
      srv.log.removeWhere((o) => o['entity_id'] == ghost.id);

      apiB.offline = true;
      final queued = b.addTask(title: 'Made offline', projectId: p.id);
      await expectLater(eb.resync(), throwsA(isA<NetworkError>()));
      apiB.offline = false;

      await eb.resync();
      expect(b.task(ghost.id), isNull);
      expect(b.task(queued.id)?.title, 'Made offline');
      await ea.sync();
      expect(a.task(queued.id)?.title, 'Made offline');
    });
  });

  test('SY-S-11: a clock running an hour fast is aligned, its ops re-stamped, and they still win as before', () async {
    final srv = FakeServer();
    final ring = Keyring(dek: generateKey());
    const real = 1800000000000;
    var fastBy = 0;
    final a = emptyStore(), b = emptyStore();
    final apiA = FakeApi(srv)..serverNow = real;
    final apiB = FakeApi(srv)..serverNow = real;
    SyncEngine at(AppStore s, FakeApi api, int Function() ms) => SyncEngine(
      host: TodoSyncHost(s),
      api: api,
      keyring: ring,
      state: SyncState(userId: 'u', node: uuid()),
      clockMs: ms,
    );
    final ea = at(a, apiA, () => real + fastBy), eb = at(b, apiB, () => real);
    final t = a.addTask(title: 'Shared');
    await ea.sync();
    await eb.sync();
    expect(b.tasks.single.title, 'Shared');

    fastBy = 60 * 60 * 1000; // A's clock jumps an hour ahead
    a.updateTask(a.tasks.single, (x) => x.title = 'Renamed on A');
    a.updateTask(a.tasks.single, (x) => x.notes = 'notes');
    await ea.sync();
    expect(ea.clockSkewMs, isNull, reason: 'the retried push went through');
    expect(ea.state.clockOffset, -fastBy);
    expect(ea.pending, 0);
    for (final o in srv.log) {
      expect(
        ((o['ts'] as Map)['wall_ms'] as int) <= real + 5 * 60 * 1000,
        isTrue,
      );
    }
    await eb.sync();
    expect(b.task(t.id)!.title, 'Renamed on A');
    expect(b.task(t.id)!.notes, 'notes');

    // Later edits on B still beat A's re-stamped ones, and A's next edits are stamped right.
    b.updateTask(b.task(t.id)!, (x) => x.title = 'Renamed on B');
    await eb.sync();
    await ea.sync();
    expect(a.task(t.id)!.title, 'Renamed on B');
    a.updateTask(a.task(t.id)!, (x) => x.priority = 1);
    await ea.sync();
    expect(ea.clockSkewMs, isNull);
    expect(SyncState.fromJson(ea.state.toJson()).clockOffset, -fastBy);
  });

  group('SY-L: protocol 6 rows', () {
    const node = '11111111-2222-4333-8444-555555555555';
    var seq = 0;
    Map<String, Object?> row(
      String kind,
      String id,
      String field,
      Object? value,
    ) => {
      'id': uuid(),
      'entity': kind,
      'entity_id': id,
      'field': field,
      'value': value,
      'op': 'set',
      'ts': Hlc(1700000000000 + ++seq, 0, node).toJson(),
    };
    Future<Map<String, Object?>> v2(
      Keyring ring,
      String kind,
      String id,
      String field,
      Object? value,
    ) async => row(
      kind,
      id,
      field,
      (await encryptFieldV2(
        ring.dek,
        dekKeyId,
        const KeyScope.personal(),
        WireLocation(entity: kind, entityId: id, field: field),
        value,
      )).toJson(),
    );
    Future<Map<String, Object?>> v1(
      Keyring ring,
      String kind,
      String id,
      String field,
      Object? value,
    ) async {
      final p = await encryptAesGcm(ring.dek, utf8.encode(jsonEncode(value)));
      return row(kind, id, field, {'__enc': 1, 'iv': p.iv, 'ct': p.ct});
    }

    test('SY-L-1/2: old rows read (v2, v1 and plaintext), are re-encoded with their stamps and dropped', () async {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      final t1 = uuid(), t2 = uuid(), t3 = uuid(), gone = uuid();
      srv.add([
        await v2(ring, 'task', t1, 'title', 'Sealed v2'),
        row('task', t1, 'project_id', null),
        await v1(ring, 'task', t2, 'title', 'Sealed v1'),
        row('task', t3, 'title', 'Plain, from before encryption'),
        await v2(ring, 'task', gone, 'title', 'Deleted'),
        {
          ...row('task', gone, '', null),
          'op': 'delete',
          'field': null,
          'value': null,
        },
      ]);
      final api = FakeApi(srv);
      final a = emptyStore();
      final ea = device(a, api, ring);
      await ea.sync();
      expect(
        {for (final t in a.tasks) t.title},
        {'Sealed v2', 'Sealed v1', 'Plain, from before encryption'},
      );
      // The legacy rows are gone; what replaced them is current and carries the old stamps.
      expect(
        srv.log.where(
          (o) => FieldPolicy().isLegacyWireKind(o['entity'] as String),
        ),
        isEmpty,
      );
      expect(srv.log.every((o) => o['entity'] == 'todo.sealed'), isTrue);
      final titleTs = ea.state.entities[t1]!.lww.fields['title']!.ts;
      expect(titleTs.node, node);

      // A device that never saw the legacy rows gets the same tasks.
      final b = emptyStore();
      await device(b, FakeApi(srv), ring).sync();
      expect(
        {for (final t in b.tasks) t.title},
        {'Sealed v2', 'Sealed v1', 'Plain, from before encryption'},
      );
      expect(b.task(gone), isNull);
    });

    test('SY-L-1: once the account says the migration is done, plaintext in an encrypted field is dropped', () async {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      final codec = WireCodec(FieldPolicy());
      final trust = Operation.set(
        id: uuid(),
        entity: 'preference',
        entityId: keyTrustId,
        field: 'legacy_migrated',
        value: true,
        ts: Hlc(1700000000000, 0, node),
      );
      final t = uuid();
      srv.add([
        await codec.encode(
          trust,
          ScopeKey(ring.dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
        row('task', t, 'title', 'Forged'),
      ]);
      final a = emptyStore();
      final ea = device(a, FakeApi(srv), ring);
      await ea.sync();
      expect(a.tasks, isEmpty);
      expect(ea.legacyOpen, isFalse);
      // Nor is it re-encoded: it stays for its owner's client.
      expect(srv.log.where((o) => o['entity'] == 'task'), hasLength(1));
    });
  });

  group('SY-M-6: preferences', () {
    test('the shared settings reach the other device under atlas-todo’s field names; local ones stay', () async {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      final a = emptyStore(), b = emptyStore();
      final ea = device(a, FakeApi(srv), ring),
          eb = device(b, FakeApi(srv), ring);
      await ea.sync();
      await eb.sync();
      a.setPrefs((p) {
        p.accent = 'rose';
        p.weekStartsOn = 1;
        p.swipeRight = TaskSwipeAction.complete;
        p.toastSeconds = 9;
        p.lastView = 'calendar';
        p.sidebarCollapsed = true;
      });
      await ea.sync();
      final wire = ea.state.entities[preferencesId]!.lww.visible;
      expect(wire['swipe_right_action'], 'complete');
      expect(wire['toast_duration'], 9);
      expect(wire.containsKey('last_view'), isFalse);
      expect(wire.containsKey('sidebar_collapsed'), isFalse);

      await eb.sync();
      expect(b.prefs.accent, 'rose');
      expect(b.prefs.swipeRight, TaskSwipeAction.complete);
      expect(b.prefs.toastSeconds, 9);
      expect(b.prefs.lastView, isNot('calendar'));
      expect(b.prefs.sidebarCollapsed, isFalse);
    });

    test('different settings changed on each device both survive', () async {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      final a = emptyStore(), b = emptyStore();
      final ea = device(a, FakeApi(srv), ring),
          eb = device(b, FakeApi(srv), ring);
      await ea.sync();
      await eb.sync();
      a.setPrefs((p) => p.accent = 'emerald');
      b.setPrefs((p) => p.habitsEnabled = false);
      await ea.sync();
      await eb.sync();
      await ea.sync();
      expect(a.prefs.accent, 'emerald');
      expect(a.prefs.habitsEnabled, isFalse);
      expect(b.prefs.accent, 'emerald');
      expect(b.prefs.habitsEnabled, isFalse);
    });

    test('atlas-todo’s own fields read back; an empty language keeps this device’s', () {
      final prefs = prefsFromWire({
        'smart_dates_enabled': false,
        'language': '',
        'theme': 'dark',
        'habits_scope': 'all',
      });
      expect(prefs, {'smart_dates': false, 'theme': 'dark'});
    });

    test('default_countdowns syncs between devices', () async {
      final srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      final a = emptyStore(), b = emptyStore();
      final ea = device(a, FakeApi(srv), ring);
      final eb = device(b, FakeApi(srv), ring);
      await ea.sync();
      await eb.sync();
      a.setPrefs((p) => p.countdownPresets = ['year', 'month']);
      await ea.sync();
      await eb.sync();
      expect(b.prefs.countdownPresets, ['year', 'month']);
    });

    test(
      'signing out while keeping local data does not lock user into commenter',
      () {
        final s = emptyStore();
        final p = s.addProject('Shared');
        s.actorId = 'me';
        s.members = [
          ProjectMember(projectId: p.id, userId: 'owner', role: 'owner'),
          ProjectMember(projectId: p.id, userId: 'me', role: 'commenter'),
        ];
        expect(s.roleIn(p.id), 'commenter');
        expect(s.canEdit(p.id), isFalse);

        // Signed out (keepState: true): actorId becomes null.
        s.actorId = null;
        expect(s.membersOf(p.id), isEmpty);
        expect(s.roleIn(p.id), 'owner');
        expect(s.canEdit(p.id), isTrue);
      },
    );

    test('empty project_id in Task.fromJson normalizes to null', () {
      final t = Task.fromJson({
        'id': 't1',
        'title': 'Inbox task',
        'project_id': '',
      });
      expect(t.projectId, isNull);
    });
  });

  group('sync & sharing regressions', () {
    late FakeServer srv;
    late AppStore a, b;
    late SyncEngine ea, eb;
    setUp(() {
      srv = FakeServer();
      final ring = Keyring(dek: generateKey());
      a = emptyStore();
      b = emptyStore();
      ea = device(a, FakeApi(srv), ring);
      eb = device(b, FakeApi(srv), ring);
    });

    test('SH-8: clearing assigneeId on unassign or project move syncs to other devices', () async {
      final p = a.addProject('Shared');
      final t = a.addTask(title: 'Assigned task', projectId: p.id);
      a.updateTask(t, (x) => x.assigneeId = 'bob');
      await ea.sync();
      await eb.sync();
      expect(b.task(t.id)?.assigneeId, 'bob');

      // Unassign directly.
      a.updateTask(a.task(t.id)!, (x) => x.assigneeId = null);
      await ea.sync();
      await eb.sync();
      expect(b.task(t.id)?.assigneeId, isNull);

      // Re-assign, then move to inbox (which clears assigneeId via _clearInvalidAssignee).
      a.updateTask(a.task(t.id)!, (x) => x.assigneeId = 'bob');
      await ea.sync();
      await eb.sync();
      expect(b.task(t.id)?.assigneeId, 'bob');

      a.moveTask(a.task(t.id)!, projectId: null);
      await ea.sync();
      await eb.sync();
      expect(b.task(t.id)?.projectId, isNull);
      expect(b.task(t.id)?.assigneeId, isNull);
    });

    test('SY-S-4 / SH-3: offline edit on task concurrently moved to shared project seals under project key', () async {
      final pek = generateKey(), kid = projectKeyId(pek);
      final p = a.addProject('Shared');
      final t = a.addTask(title: 'Draft');
      await ea.sync();
      await eb.sync();

      // Share p on both devices and give both the project key.
      for (final e in [ea, eb]) {
        e.keyring.addProjectKey(p.id, kid, pek);
        e.keyring.setCanonical(p.id, kid);
        final m = e.state.entities['pm-1'] = SyncedEntity('project_member');
        m.lww.set('project_id', p.id, const Hlc(1, 0, 'srv'));
        m.lww.set('user_id', 'u', const Hlc(1, 0, 'srv'));
        m.lww.set('role', 'owner', const Hlc(1, 0, 'srv'));
        m.lww.set('state', 'active', const Hlc(1, 0, 'srv'));
      }
      ea.rescopeProject(p.id);
      await ea.sync();
      await eb.sync();

      // Device B goes offline; Device A moves the task into Shared and syncs; then Device B
      // edits notes offline before reconnecting (so B's edit has a newer stamp than A's move).
      final apiB = eb.api as FakeApi;
      apiB.offline = true;

      a.moveTask(a.task(t.id)!, projectId: p.id);
      await ea.sync();

      await Future<void>.delayed(const Duration(milliseconds: 5));
      b.updateTask(b.task(t.id)!, (x) => x.notes = 'Edited offline');
      await eb.sync();
      expect(eb.pending, greaterThan(0));

      final beforeLen = srv.log.length;
      apiB.offline = false;
      await eb.sync();
      await ea.sync();

      final pushedByB = srv.log
          .skip(beforeLen)
          .where((o) => o['entity_id'] == t.id)
          .toList();
      expect(pushedByB, isNotEmpty);
      expect(pushedByB.every((o) => o['scope'] == p.id), isTrue);
      expect(a.task(t.id)?.notes, 'Edited offline');
      expect(b.task(t.id)?.projectId, p.id);
    });

    test('SY-S-14: offline task and comment on a tombstoned shared project are dropped and undone', () async {
      final pek = generateKey(), kid = projectKeyId(pek);
      final p = a.addProject('Team');
      final t = a.addTask(title: 'Shared task', projectId: p.id);
      ea.keyring.addProjectKey(p.id, kid, pek);
      ea.keyring.setCanonical(p.id, kid);
      final pmId = uuid();
      srv.add([
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'project_id',
          'value': p.id,
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'user_id',
          'value': 'u',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'role',
          'value': 'editor',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'state',
          'value': 'active',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
      ]);
      await ea.sync();
      ea.rescopeProject(p.id);
      await ea.sync();

      // Device A goes offline, edits the task and adds a comment while membership is revoked.
      final apiA = ea.api as FakeApi;
      apiA.offline = true;
      a.updateTask(a.task(t.id)!, (x) => x.title = 'Offline edit');
      final c = a.addComment(a.task(t.id)!, 'Offline comment');
      await ea.sync();
      expect(ea.pending, greaterThan(0));

      final revokeTs = Hlc(
        DateTime.now().millisecondsSinceEpoch + 5000,
        0,
        'srv',
      );
      srv.add([
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'delete',
          'ts': revokeTs.toJson(),
        },
        {
          'id': uuid(),
          'entity': 'todo.project',
          'entity_id': p.id,
          'scope': null,
          'op': 'delete',
          'ts': revokeTs.toJson(),
        },
        {
          'id': uuid(),
          'entity': 'todo.sealed',
          'entity_id': t.id,
          'scope': null,
          'op': 'delete',
          'ts': revokeTs.toJson(),
        },
      ]);

      apiA.offline = false;
      await ea.sync();

      expect(ea.phase, SyncPhase.idle);
      expect(ea.pending, 0);
      expect(ea.state.leftDiscarded, greaterThan(0));
      expect(a.task(t.id), isNull);
      expect(a.comments.any((x) => x.id == c.id), isFalse);
    });

    test('SY-S-13: 403-rejected new task in a shared project also drops its created activity', () async {
      final pek = generateKey(), kid = projectKeyId(pek);
      final p = a.addProject('Team');
      ea.keyring.addProjectKey(p.id, kid, pek);
      ea.keyring.setCanonical(p.id, kid);
      final pmId = uuid();
      srv.add([
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'project_id',
          'value': p.id,
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'user_id',
          'value': 'u',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'role',
          'value': 'commenter',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
        {
          'id': uuid(),
          'entity': 'project_member',
          'entity_id': pmId,
          'scope': null,
          'op': 'set',
          'field': 'state',
          'value': 'active',
          'ts': const Hlc(1, 0, 'srv').toJson(),
        },
      ]);
      await ea.sync();
      ea.rescopeProject(p.id);
      await ea.sync();

      final apiA = ea.api as FakeApi;
      final forbidden = a.addTask(title: 'Forbidden task', projectId: p.id);
      final createdActivity = a.activities
          .where((x) => x.taskId == forbidden.id)
          .single;
      apiA.refuse = (op) => op['entity_id'] == forbidden.id
          ? ApiError(403, 'requires editor role')
          : null;

      await ea.sync();

      expect(ea.phase, SyncPhase.idle);
      expect(ea.pending, 0);
      expect(ea.state.rejected, isNotEmpty);
      expect(a.task(forbidden.id), isNull);
      expect(a.activities.any((x) => x.id == createdActivity.id), isFalse);
    });
  });

  group('AccountController recovery & key maintenance', () {
    test('SY-S-16 / SH-5: load sets resetPending before first sync on corrupt data.json and runs key rotation + missing key delivery', () async {
      final dek = generateKey();
      final ownerKp = await generateUserKeypair();
      final ownerSigning = randomBytes(32);
      final guestKp = await generateUserKeypair();
      final k1 = generateKey(), k1Id = projectKeyId(k1);
      final pid = uuid();
      final tid = uuid();
      final userId = uuid();
      final deviceId = uuid();

      final ring =
          Keyring(
              dek: dek,
              privateKey: ownerKp.secretKey,
              publicKey: ownerKp.publicKey,
              signingKey: ownerSigning,
            )
            ..addProjectKey(pid, k1Id, k1)
            ..setCanonical(pid, k1Id);
      final codec = WireCodec(FieldPolicy());
      final snapshotOps = [
        await codec.encode(
          Operation.set(
            id: uuid(),
            entity: 'task',
            entityId: tid,
            field: 'title',
            value: 'From server snapshot',
            ts: const Hlc(10, 0, 'srv'),
          ),
          ScopeKey(dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
        await codec.encode(
          Operation.set(
            id: uuid(),
            entity: 'task',
            entityId: tid,
            field: 'created_at',
            value: 1000,
            ts: const Hlc(10, 0, 'srv'),
          ),
          ScopeKey(dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
        await codec.encode(
          Operation.set(
            id: uuid(),
            entity: 'task',
            entityId: tid,
            field: 'updated_at',
            value: 1000,
            ts: const Hlc(10, 0, 'srv'),
          ),
          ScopeKey(dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
        await codec.encode(
          Operation.set(
            id: uuid(),
            entity: 'preference',
            entityId: keyTrustId,
            field: 'pin:$pid:guest',
            value: guestKp.publicKey,
            ts: const Hlc(10, 0, 'srv'),
          ),
          ScopeKey(dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
        await codec.encode(
          Operation.set(
            id: uuid(),
            entity: 'preference',
            entityId: keyTrustId,
            field: 'minted:$pid',
            value: k1Id,
            ts: const Hlc(10, 0, 'srv'),
          ),
          ScopeKey(dek, dekKeyId, const KeyScope.personal()),
          ring,
        ),
      ];

      var snapshotRequested = false;
      var rotationsChecked = false;
      var missingChecked = false;
      final delivered = <(String, String)>[];

      final httpSrv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => httpSrv.close(force: true));
      httpSrv.listen((req) async {
        final path = req.uri.path;
        Future<void> reply(Object body, [int status = 200]) async {
          req.response.statusCode = status;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(body));
          await req.response.close();
        }

        if (path == '/sync/snapshot') {
          snapshotRequested = true;
          await reply({'cursor': 5, 'operations': snapshotOps});
        } else if (path == '/sync/pull') {
          await reply({'cursor': 5, 'operations': <Object?>[]});
        } else if (path == '/sync/push') {
          await reply({'cursor': 5, 'applied': 0});
        } else if (path == '/project-keys') {
          final wrappedK1 = await wrapProjectKey(k1, dek, pid);
          await reply({
            'keys': [
              {
                'project_id': pid,
                'key_id': k1Id,
                'kind': 'wrapped',
                'encrypted_pek': wrappedK1,
              },
            ],
            'canonical': {pid: k1Id},
            'retired': <String, Object?>{},
          });
        } else if (path == '/project-keys/rotations') {
          rotationsChecked = true;
          await reply(<Object?>[]);
        } else if (path == '/project-keys/missing') {
          missingChecked = true;
          await reply(
            delivered.isEmpty
                ? [
                    {
                      'project_id': pid,
                      'user_id': 'guest',
                      'key_id': k1Id,
                      'public_key': guestKp.publicKey,
                    },
                  ]
                : <Object?>[],
          );
        } else if (req.method == 'PUT' &&
            path.startsWith('/projects/$pid/member-keys/')) {
          final uid = path.split('/').last;
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          delivered.add((uid, body['key_id'] as String));
          await reply({'ok': true});
        } else if (path == '/sync/legacy/keys' ||
            path == '/ws/ticket' ||
            path == '/instance/policy' ||
            path == '/auth/me') {
          await reply({'error': 'not found'}, 404);
        } else {
          await reply({});
        }
      });

      final baseUrl = 'http://127.0.0.1:${httpSrv.port}';
      final dataDisk = _MemStateStore('{not valid json');
      final syncDisk = _MemStateStore();
      final vault = _MemVault();

      final session = AccountSession(
        server: baseUrl,
        userId: userId,
        email: 'owner@example.test',
        displayName: 'Owner',
        deviceId: deviceId,
        accessToken: 'tok',
        refreshToken: 'ref',
        dek: dek,
        privateKey: ownerKp.secretKey,
        publicKey: ownerKp.publicKey,
        signingKey: ownerSigning,
      );
      await vault.write('atlas.account.v1', jsonEncode(session.toJson()));

      final savedState = SyncState(userId: userId, node: deviceId)
        ..cursor = 5
        ..baseline = {
          tid: MappedEntity('task', {'title': 'From server snapshot'}),
        };
      savedState.entities[keyTrustId] = SyncedEntity('preference')
        ..lww.set('pin:$pid:guest', guestKp.publicKey, Hlc(1, 0, deviceId))
        ..lww.set('minted:$pid', k1Id, Hlc(1, 0, deviceId));
      await syncDisk.write(jsonEncode(savedState.toJson()));

      final store = emptyStore()..dataFile = dataDisk;
      await store.load();
      expect(store.dataMissing, isTrue);

      final ac = AccountController(store)
        ..stateStore = syncDisk
        ..vault = vault;
      addTearDown(ac.dispose);
      await ac.load();
      await ac.syncNow();

      expect(
        snapshotRequested,
        isTrue,
        reason: 'SY-S-16 rebuilds via snapshot',
      );
      expect(store.task(tid)?.title, 'From server snapshot');
      expect(rotationsChecked, isTrue, reason: 'SH-5 checks pending rotations');
      expect(missingChecked, isTrue, reason: 'SH-5 checks missing keys');
      expect(delivered, [('guest', k1Id)]);
    });
  });

  test(
    'against atlas-server: two signed-in devices',
    () async {
      final email = 'engine-${uuid().substring(0, 8)}@example.test';
      final s1 = (await signUp(
        AtlasApi(server),
        email: email,
        password: 'pw pw pw pw',
      )).session;
      final api1 = AtlasApi(server)..setTokens(s1.accessToken, s1.refreshToken);
      final s2 = await signIn(
        AtlasApi(server),
        email: email,
        password: 'pw pw pw pw',
      );
      final api2 = AtlasApi(server)..setTokens(s2.accessToken, s2.refreshToken);
      final a = emptyStore(), b = emptyStore();
      final ea = SyncEngine(
        host: TodoSyncHost(a),
        api: api1,
        keyring: s1.keyring(),
        state: SyncState(userId: s1.userId, node: s1.deviceId),
      );
      final eb = SyncEngine(
        host: TodoSyncHost(b),
        api: api2,
        keyring: s2.keyring(),
        state: SyncState(userId: s2.userId, node: s2.deviceId),
      );
      a.addTask(title: 'From A');
      await ea.sync();
      expect(ea.phase, SyncPhase.idle, reason: '${ea.lastError}');
      await eb.sync();
      expect(eb.phase, SyncPhase.idle, reason: '${eb.lastError}');
      expect(b.tasks.map((t) => t.title), ['From A']);
      b.tasks.single.isCompleted = true;
      b.changed();
      await eb.sync();
      await ea.sync();
      expect(a.tasks.single.isCompleted, isTrue);
    },
    skip: up ? null : 'no atlas-server',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
