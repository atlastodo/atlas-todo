// AT-2, AT-4 against a running atlas-server (skipped when none answers).

import 'dart:typed_data';

import 'package:atlas/data/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas_client/account.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas/sync/attachment_remote.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas/sync/todo_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_engine_test.dart' show emptyStore;
import 'sync_server_test.dart' show serverUp, server, uuid;

void main() async {
  final up = await serverUp();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'against atlas-server: an attachment’s blob and metadata reach a second device',
    () async {
      final email = 'att-${uuid().substring(0, 8)}@example.test';
      final s1 = (await signUp(
        AtlasApi(server),
        email: email,
        password: 'pw pw pw pw',
      )).session;
      final s2 = await signIn(
        AtlasApi(server),
        email: email,
        password: 'pw pw pw pw',
      );
      ({AppStore store, SyncEngine engine, AttachmentService service}) dev(
        AccountSession s,
      ) {
        final api = AtlasApi(server)..setTokens(s.accessToken, s.refreshToken);
        final store = emptyStore();
        final ring = s.keyring();
        final engine = SyncEngine(
          host: TodoSyncHost(store),
          api: api,
          keyring: ring,
          state: SyncState(userId: s.userId, node: s.deviceId),
        );
        final service = AttachmentService(MemoryBlobCache())
          ..remote = SyncAttachmentRemote(api, ring, engine);
        store.attachmentService = service;
        engine.beforeRound = () async => service.release(store);
        return (store: store, engine: engine, service: service);
      }

      final a = dev(s1), b = dev(s2);
      final t = a.store.addTask(title: 'With a file');
      final big = Uint8List.fromList(
        List.generate(150000, (i) => (i * 31) & 255),
      );
      final att = await a.service.add(a.store, t, 'photo.jpg', big);
      await a.engine.sync();
      final err = a.engine.lastError;
      if (err is ApiError && err.status == 500) {
        // A dev server started before devenv.nix set BLOB_DIR cannot write blobs: restart `devenv up`.
        markTestSkipped(
          'the server cannot store blobs (restart devenv up so it gets BLOB_DIR)',
        );
        return;
      }
      expect(a.engine.phase, SyncPhase.idle, reason: '$err');
      expect(att.released, isTrue);
      await b.engine.sync();
      expect(b.engine.phase, SyncPhase.idle, reason: '${b.engine.lastError}');
      final got = b.store.attachmentsOn(t.id).single;
      expect((await b.service.metaOf(got))!.filename, 'photo.jpg');
      expect(await b.service.load(got), big);
    },
    skip: up ? null : 'no atlas-server',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
