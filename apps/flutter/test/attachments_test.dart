// AT-1…4: task attachments: the blob format, release through sync, and the detail section.

import 'dart:typed_data';

import 'package:atlas/core/attachments.dart';
import 'package:atlas/data/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas_client/api.dart';
import 'package:atlas/sync/attachment_remote.dart';
import 'package:atlas_client/crypto/blob.dart';
import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/hash.dart';
import 'package:atlas_client/crypto/keys.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas/sync/mapping.dart';
import 'package:atlas_client/hlc.dart';
import 'package:atlas_client/wire.dart';
import 'package:atlas/ui/file_io.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app.dart';
import 'sync_engine_test.dart' show FakeApi, FakeServer, device, emptyStore;

/// Written by client-core's BlobSealer: key 0..31, prefix a0..a7, 100-byte chunks, 250 bytes (i*7).
const vector =
    '41544c53424c4f420200000064a0a1a2a3a4a5a6a7fe5ee0bd4d115814ef409cd4d82d57c3d6e21079371cc73f652bfad50c8606890c0f996d8370750609194e06c8680acf2e3aeaa3214eacbd5a0fcc6db20f227b09cac0cb1bb76fb265e32f9824916b083d626a4a0791000910826b6fc6eec17acf23d815e78c74f81603d2a70519176c66c3ffb08f409df5ac8f8e3c374bb3307a9a1087f827172187c6fe17c08412ecbfba90fa30bf289eda827d150aec1cddce7c029897601f1ec70b8d75a6fb4b4a26544ac532de21ee219a1e3e6ee61c6cec2f259303ac0e06bcc4716e8f3adf297db7633f2ccdf993d2a2af0d7ca26ef66146fe70c8e390d0aeef230c32ffa32b894dd9e42d081c8d941487787136cd988b413fefd0a499a80df1fa9e1bc45cc4c7dfe0ac955dcde95c10d9d4da48e718ef97b296f0dbcb9337f5';

final key = Uint8List.fromList(List.generate(32, (i) => i));
final file = Uint8List.fromList(List.generate(250, (i) => (i * 7) & 255));

/// FakeApi plus a blob store.
class BlobApi extends FakeApi {
  BlobApi(super.server, this.blobs);
  final Map<String, Uint8List> blobs;
  int puts = 0;
  @override
  Future<bool> putBlob(String sha, Uint8List blob) async {
    if (offline) throw NetworkError('offline');
    if (bytesToHex(sha256(blob)) != sha) throw ApiError(409, 'sha mismatch');
    puts++;
    return blobs.putIfAbsent(sha, () => blob) == blob;
  }

  @override
  Future<Uint8List> getBlob(String sha) async {
    if (offline) throw NetworkError('offline');
    return blobs[sha] ?? (throw ApiError(404, 'gone'));
  }
}

class FakeFiles extends FileIo {
  ({String name, List<int> bytes, String? mime})? toOpen;
  String? savedName;
  List<int>? saved;
  bool saveResult = true;
  Object? saveError;
  @override
  Future<({String name, List<int> bytes, String? mime})?> openAny() async =>
      toOpen;
  @override
  Future<bool> saveBytes(String name, List<int> bytes, String mime) async {
    if (saveError != null) throw saveError!;
    savedName = name;
    saved = bytes;
    return saveResult;
  }
}

({AppStore store, SyncEngine engine, AttachmentService service, BlobApi api})
signedIn(FakeServer srv, Map<String, Uint8List> blobs, Keyring ring) {
  final store = emptyStore();
  final api = BlobApi(srv, blobs);
  final engine = device(store, api, ring);
  final service = AttachmentService(MemoryBlobCache())
    ..remote = SyncAttachmentRemote(api, ring, engine);
  store.attachmentService = service;
  engine.beforeRound = () async => service.release(store);
  return (store: store, engine: engine, service: service, api: api);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the blob format', () {
    test(
      'seals byte for byte as client-core does, and opens its blobs',
      () async {
        final sealed = await sealBlob(
          key,
          file,
          noncePrefix: List.generate(8, (i) => 0xa0 + i),
          chunkSize: 100,
        );
        expect(bytesToHex(sealed), vector);
        expect(await openBlob(key, hexToBytes(vector)), file);
        expect(sealed.length, sealedBlobSize(250, 100));
      },
    );

    test('round-trips; refuses tamper, reorder, truncation, appending and the wrong key', () async {
      final blob = await sealBlob(key, file, chunkSize: 100);
      expect(
        await openBlob(key, blob, expectedPlainSha: bytesToHex(sha256(file))),
        file,
      );
      expect(await openBlob(key, await sealBlob(key, const [])), isEmpty);
      final big = Uint8List.fromList(List.generate(200000, (i) => i & 255));
      expect(await openBlob(key, await sealBlob(key, big)), big);

      Future<void> refused(List<int> b, [List<int>? k]) => expectLater(
        openBlob(k ?? key, b),
        throwsA(isA<BlobIntegrityError>()),
      );
      await refused([...blob]..[30] ^= 1);
      const c = 116;
      final h = blobHeaderLength;
      await refused([
        ...blob.sublist(0, h),
        ...blob.sublist(h + c, h + 2 * c),
        ...blob.sublist(h, h + c),
        ...blob.sublist(h + 2 * c),
      ]);
      await refused(blob.sublist(0, h + 2 * c));
      await refused(blob.sublist(0, blob.length - 1));
      await refused(blob.sublist(0, h));
      await refused([...blob, ...blob.sublist(h, h + c)]);
      await refused(blob, List.filled(32, 8));
      await expectLater(
        openBlob(key, blob, expectedPlainSha: '00' * 32),
        throwsA(isA<BlobIntegrityError>()),
      );
      final version = [...blob]..[8] = 3;
      await expectLater(
        openBlob(key, version),
        throwsA(isA<BlobIntegrityError>()),
      );
    });

    test('sizes blobs and the largest file a cap allows', () {
      expect(sealedBlobSize(0), 21 + 16);
      expect(sealedBlobSize(blobChunkSize), 21 + blobChunkSize + 16);
      expect(sealedBlobSize(blobChunkSize + 1), 21 + blobChunkSize + 1 + 32);
      for (final cap in [100, 1000, defaultMaxBlobBytes]) {
        final max = maxPlainSize(cap);
        if (max > 0) expect(sealedBlobSize(max), lessThanOrEqualTo(cap));
        expect(sealedBlobSize(max + 1), greaterThan(cap));
      }
    });
  });

  group('attachments through sync', () {
    test('AT-1/2: one stays on the device until its blob is up, then reaches the other device', () async {
      final srv = FakeServer();
      final blobs = <String, Uint8List>{};
      final ring = Keyring(dek: generateKey());
      final a = signedIn(srv, blobs, ring), b = signedIn(srv, blobs, ring);
      final t = a.store.addTask(title: 'Passport scan');
      await a.engine.sync();
      await b.engine.sync();

      a.api.offline = true;
      final att = await a.service.add(
        a.store,
        a.store.task(t.id)!,
        'scan.png',
        file,
      );
      expect(att.released, isFalse);
      expect(
        entitiesOfData(a.store.dataJson()).containsKey(att.id),
        isFalse,
        reason: 'not out before its blob',
      );
      await a.engine.sync();
      expect(blobs, isEmpty);

      a.api.offline = false;
      await a.engine.sync();
      expect(blobs.keys.single, att.blobSha);
      expect(att.released, isTrue);
      expect(
        srv.log.any(
          (w) => '$w'.contains('scan.png') || '$w'.contains(att.localKey!),
        ),
        isFalse,
        reason: 'name and key stay sealed',
      );

      await b.engine.sync();
      final got = b.store.attachmentsOn(t.id).single;
      expect(got.localKey, isNull);
      expect((await b.service.metaOf(got))!.filename, 'scan.png');
      expect((await b.service.metaOf(got))!.mime, 'image/png');
      expect(await b.service.load(got), file);

      // AT-3: a delete reaches the other device.
      b.store.deleteAttachment(got);
      await b.engine.sync();
      await a.engine.sync();
      expect(a.store.attachmentsOn(t.id), isEmpty);
    });

    test('a rebuild from sync keeps attachments not out yet, and this device’s keys', () async {
      final store = emptyStore();
      final service = AttachmentService(MemoryBlobCache());
      store.attachmentService = service;
      final t = store.addTask(title: 'Receipt');
      final local = await service.add(store, t, 'r.pdf', file);
      final shared = await service.add(store, t, 's.pdf', file);
      store.releaseAttachment(shared, {
        'v': 2,
        'kid': 'dek',
        'iv': 'x',
        'ct': 'y',
      });
      final data = dataOfEntities(entitiesOfData(store.dataJson()).entries);
      expect((data['attachments'] as List).single['local_key'], isNull);
      store.applySynced(data);
      expect(store.attachments.map((x) => x.id).toSet(), {local.id, shared.id});
      expect(
        store.attachments.firstWhere((x) => x.id == shared.id).localKey,
        shared.localKey,
      );
    });

    test(
      'a trashed task hides its attachments; too large a file is refused',
      () async {
        final store = emptyStore();
        final service = AttachmentService(MemoryBlobCache())
          ..maxBlobBytes = 1000;
        store.attachmentService = service;
        final t = store.addTask(title: 'Contract');
        await service.add(store, t, 'a.txt', file);
        expect(store.attachmentsOn(t.id), hasLength(1));
        store.deleteTask(t);
        expect(store.attachmentsOn(t.id), isEmpty);
        await expectLater(
          service.add(store, t, 'big.bin', List.filled(2000, 1)),
          throwsA(isA<AttachmentTooLarge>()),
        );
        expect(mimeOfName('Photo.JPG'), 'image/jpeg');
        expect(formatBytes(1536), '2 KB');
        expect(formatBytes(3 * 1024 * 1024 + 400000), '3.4 MB');
      },
    );

    test('signed out, a file kept nowhere is unavailable', () async {
      final store = emptyStore();
      final service = AttachmentService(MemoryBlobCache());
      store.attachmentService = service;
      final t = store.addTask(title: 'x');
      final a = await service.add(store, t, 'a.txt', file);
      await service.cache.remove(a.blobSha);
      await expectLater(service.load(a), throwsA(isA<AttachmentUnavailable>()));
    });

    test('AT-4, SH-1: moving a task into or between shared projects re-wraps its released attachment for collaborators', () async {
      final srv = FakeServer();
      final blobs = <String, Uint8List>{};
      final ownerRing = Keyring(dek: generateKey());
      final collabRing = Keyring(dek: generateKey());
      final owner = signedIn(srv, blobs, ownerRing);
      final collab = signedIn(srv, blobs, collabRing);

      // Two shared projects with distinct project keys; collaborator holds both PEKs, NOT owner's DEK.
      final p1 = owner.store.addProject('Team A');
      final p2 = owner.store.addProject('Team B');
      final pek1 = generateKey(), kid1 = projectKeyId(pek1);
      final pek2 = generateKey(), kid2 = projectKeyId(pek2);
      for (final r in [ownerRing, collabRing]) {
        r
          ..addProjectKey(p1.id, kid1, pek1)
          ..setCanonical(p1.id, kid1)
          ..addProjectKey(p2.id, kid2, pek2)
          ..setCanonical(p2.id, kid2);
      }
      void shareProject(SyncEngine e, String pid, String mid) {
        final m = e.state.entities[mid] = SyncedEntity('project_member');
        for (final f in {
          'project_id': pid,
          'user_id': 'collab',
          'state': 'active',
          'role': 'editor',
        }.entries) {
          m.lww.set(f.key, f.value, const Hlc(1, 0, 'server'));
        }
      }

      shareProject(owner.engine, p1.id, 'm-p1');
      shareProject(owner.engine, p2.id, 'm-p2');
      shareProject(collab.engine, p1.id, 'm-p1');
      shareProject(collab.engine, p2.id, 'm-p2');

      // Create and release an attachment in personal Inbox (wrapped under owner's DEK).
      final t = owner.store.addTask(title: 'Design spec');
      final att = await owner.service.add(owner.store, t, 'spec.bin', file);
      await owner.engine.sync();
      expect(att.wrappedKey?['kid'], 'dek');

      // Move into shared project p1 -> re-wrapped under kid1 so collaborator can open it.
      owner.store.moveTask(owner.store.task(t.id)!, projectId: p1.id);
      await owner.engine.sync();
      expect(owner.store.attachmentsOn(t.id).single.wrappedKey?['kid'], kid1);
      await collab.engine.sync();
      final got1 = collab.store.attachmentsOn(t.id).single;
      expect(got1.wrappedKey?['kid'], kid1);
      expect(await collab.service.load(got1), file);

      // Move between shared projects p1 -> p2 -> re-wrapped under kid2.
      owner.store.moveTask(owner.store.task(t.id)!, projectId: p2.id);
      await owner.engine.sync();
      expect(owner.store.attachmentsOn(t.id).single.wrappedKey?['kid'], kid2);
      await collab.engine.sync();
      final got2 = collab.store.attachmentsOn(t.id).single;
      expect(got2.wrappedKey?['kid'], kid2);
      expect(await collab.service.load(got2), file);
    });

    test('AT-3: deleted for good, a file stays while Undo can bring it back, then goes', () async {
      SharedPreferences.setMockInitialValues({});
      final cache = MemoryBlobCache();
      final service = AttachmentService(cache);
      final store = emptyStore()
        ..historyCoalesce = Duration.zero
        ..attachmentService = service;
      final t = store.addTask(title: 'A');
      final a = await service.add(store, t, 'one.txt', file);
      store.deleteTask(t);
      store.emptyTrash();
      await Future<void>.delayed(Duration.zero);
      store.undo();
      store.undo();
      expect(await service.load(store.attachmentsOn(t.id).single), file);
      store.redo();
      store.redo();
      for (var i = 0; i <= AppStore.historyDepth; i++) {
        store.addTask(title: '$i');
      }
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get(a.blobSha), isNull);

      // Closed before that: it goes at the next start.
      final u = store.addTask(title: 'B');
      final b = await service.add(store, u, 'two.txt', file);
      store.deleteTask(u);
      store.emptyTrash();
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get(b.blobSha), isNotNull);
      await (emptyStore()..attachmentService = service).load();
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get(b.blobSha), isNull);
    });

    test('purging a task drops unreferenced blobs once undo is past; forgetAccountData clears memory and project prefs', () async {
      final store = emptyStore();
      final cache = MemoryBlobCache();
      final service = AttachmentService(cache);
      store.attachmentService = service;
      final p = store.addProject('Work');
      store.setPrefs((x) {
        x.projectPinned[p.id] = false;
        x.projectShowDone[p.id] = true;
        x.folderCollapsed[p.id] = true;
      });
      final t1 = store.addTask(title: 'A', projectId: p.id);
      final t2 = store.addTask(title: 'B', projectId: p.id);
      final a1 = await service.add(store, t1, 'one.txt', file);
      final a2 = await service.add(store, t2, 'two.txt', file);
      expect(await cache.get(a1.blobSha), isNotNull);

      store.deleteTask(t1);
      store.purge(t1);
      store.applySynced(store.dataJson()); // the history restarts (SY-S-5)
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get(a1.blobSha), isNull);
      expect(await cache.get(a2.blobSha), isNotNull);

      expect(service.cachedMeta(a2), isNotNull);
      await store.forgetAccountData();
      expect(service.cachedMeta(a2), isNull);
      expect(await cache.get(a2.blobSha), isNull);
      expect(store.prefs.projectPinned, isEmpty);
      expect(store.prefs.projectShowDone, isEmpty);
      expect(store.prefs.folderCollapsed, isEmpty);
    });
  });

  testWidgets('AT-1/3/4: the detail adds, opens and deletes an attachment', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final files = FakeFiles()
      ..toOpen = (name: 'notes.txt', bytes: file, mime: null);
    fileIo = files;
    addTearDown(() => fileIo = const FileIo());
    final t = store.addTask(title: 'Tax return');
    Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
    await settle(tester);
    final add = find.byKey(const ValueKey('attachment-add'));
    await tester.ensureVisible(add);
    await tester.runAsync(() async {
      await tester.tap(add);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(tester);
    final a = store.attachmentsOn(t.id).single;
    expect(find.text('notes.txt'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(ValueKey('attachment-${a.id}')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(tester);
    expect(files.savedName, 'notes.txt');
    expect(files.saved, file);

    await Scrollable.ensureVisible(
      tester.element(find.byTooltip('Delete attachment')),
      alignment: 0.5,
    );
    await settle(tester);
    await tester.tap(find.byTooltip('Delete attachment'));
    await settle(tester);
    expect(store.attachmentsOn(t.id), isEmpty);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.attachmentsOn(t.id), hasLength(1));

    // AT-4: cancelling Save shows no error toast; a real failure does.
    files.saveResult = false;
    await tester.runAsync(() async {
      await tester.tap(find.byKey(ValueKey('attachment-${a.id}')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(tester);
    expect(find.text('Could not open the attachment.'), findsNothing);

    files.saveError = StateError('disk full');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(ValueKey('attachment-${a.id}')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(tester);
    expect(find.text('Could not open the attachment.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
  });
}
