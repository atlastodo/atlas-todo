// DT-1…DT-3: export and import as atlas-todo bundles (ported from dataTransfer.test.ts).

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/data/transfer.dart';
import 'package:atlas/ui/file_io.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

AppStore newStore() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
);

class FakeFiles extends FileIo {
  String? saved, savedName, toOpen;
  bool canSave = true;
  @override
  Future<bool> saveText(String name, String text) async {
    if (!canSave) return false;
    savedName = name;
    saved = text;
    return true;
  }

  @override
  Future<String?> openText() async => toOpen;
}

AppStore seeded() {
  final s = newStore();
  final p = s.addProject('Work');
  final sec = s.addSection(p.id, 'Todo');
  final l = s.addLabel('urgent');
  s.addTask(
    title: 'First',
    projectId: p.id,
    sectionId: sec.id,
    priority: 2,
    labelIds: [l.id],
  );
  return s;
}

void main() {
  test('the bundle carries the portable kinds', () {
    final b = exportBundle(seeded());
    expect([b['app'], b['version']], ['atlas-todo', 1]);
    final e = b['entities'] as Map;
    expect((e['task'] as List).single['fields']['title'], 'First');
    expect(e['project'], hasLength(1));
    expect(e['label'], hasLength(1));
    expect(e['section'], hasLength(1));
  });

  test('round-trips into a fresh store', () {
    final src = seeded();
    final fresh = newStore();
    final n = importBundle(
      fresh,
      parseBundle(serializeBundle(exportBundle(src))),
    );
    expect(n, greaterThan(0));
    final t = fresh.tasks.single;
    expect([t.title, t.priority], ['First', 2]);
    expect(fresh.project(t.projectId!)!.name, 'Work');
    expect(fresh.sections.single.name, 'Todo');
    expect(fresh.labels.single.name, 'urgent');
  });

  test('merges: the import wins on a conflict, and nothing is deleted', () {
    final src = seeded();
    final bundle = parseBundle(serializeBundle(exportBundle(src)));
    final other = newStore()..replaceData({'version': 1});
    final mine = other.addTask(title: 'Mine');
    final copy = other.addTask(title: 'Stale local');
    // Give the device a task with the same id as the exported one.
    final id = src.tasks.single.id;
    other.tasks.remove(copy);
    other.replaceData({
      ...other.dataJson(),
      'tasks': [
        ...other.dataJson()['tasks'] as List,
        {...copy.toJson(), 'id': id},
      ],
    });
    importBundle(other, bundle);
    expect(other.task(id)!.title, 'First');
    expect(other.task(mine.id), isNotNull);
    expect(other.tasks, hasLength(2));
    expect(other.undo(), isTrue);
    expect(other.task(id)!.title, 'Stale local');
  });

  test(
    'parseBundle rejects junk and foreign payloads; reads the old format',
    () {
      expect(() => parseBundle('not json'), throwsA(isA<BundleError>()));
      expect(
        () => parseBundle('{"app": "other", "version": 1}'),
        throwsA(isA<BundleError>()),
      );
      expect(
        () => parseBundle('{"app": "atlas-todo"}'),
        throwsA(isA<BundleError>()),
      );
      final old = parseBundle(seeded().exportJson());
      expect(
        ((old['entities'] as Map)['task'] as List).single['fields']['title'],
        'First',
      );
    },
  );

  test('skips unknown kinds and ids that are not canonical uuids', () {
    const t1 = '0b6f2a1e-3c4d-4e5f-8a9b-0c1d2e3f4a5b';
    final fresh = newStore();
    final n = importBundle(fresh, {
      'app': 'atlas-todo',
      'version': 1,
      'entities': {
        'mystery': [
          {
            'id': t1,
            'fields': {'a': 1},
          },
        ],
        'task': [
          {
            'id': 't1',
            'fields': {'title': 'Not a uuid'},
          },
          {
            'id': t1.toUpperCase(),
            'fields': {'title': 'Not canonical'},
          },
          {
            'id': '{$t1}',
            'fields': {'title': 'Braced'},
          },
          {
            'id': t1,
            'fields': {'title': 'Kept', 'created_at': 1},
          },
        ],
      },
    });
    expect(n, 1);
    expect(fresh.tasks.map((t) => [t.id, t.title]).toList(), [
      [t1, 'Kept'],
    ]);
  });

  test('bundleFilename embeds the UTC date', () {
    expect(
      bundleFilename(DateTime.utc(2026, 7, 12, 10).millisecondsSinceEpoch),
      'atlas-todo-export-2026-07-12.json',
    );
  });

  test('importBundle preserves existing store.members and converts malformed bundles to BundleError', () {
    final s = seeded();
    final p = s.projects.single;
    s.actorId = 'me';
    s.members = [
      ProjectMember(projectId: p.id, userId: 'me', role: 'owner'),
      ProjectMember(projectId: p.id, userId: 'bob', role: 'editor'),
    ];
    final incoming = seeded();
    importBundle(s, parseBundle(serializeBundle(exportBundle(incoming))));
    expect(s.members.map((m) => m.userId), ['me', 'bob']);

    // Malformed entity types throw BundleError and leave store untouched.
    final beforeCount = s.tasks.length;
    expect(() => parseBundle('{"tasks": [123]}'), throwsA(isA<BundleError>()));
    expect(
      () => importBundle(s, {
        'app': 'atlas-todo',
        'version': 1,
        'entities': {
          'task': [
            {
              'id': '0b6f2a1e-3c4d-4e5f-8a9b-0c1d2e3f4a5b',
              'fields': {'title': 42},
            },
          ],
        },
      }),
      throwsA(isA<BundleError>()),
    );
    expect(s.tasks.length, beforeCount);
  });

  test(
    'DT-3: an import keeps attachments with their keys, uploaded or not',
    () async {
      final s = seeded();
      final svc = AttachmentService(MemoryBlobCache());
      s.attachmentService = svc;
      final t = s.tasks.single;
      await svc.add(s, t, 'here.txt', [1, 2, 3]);
      final up = await svc.add(s, t, 'up.txt', [4, 5]);
      s.releaseAttachment(up, {'v': 2, 'kid': 'k', 'iv': 'i', 'ct': 'c'});
      importBundle(s, exportBundle(seeded()));
      // As after a restart: nothing opened is in memory any more.
      svc.clearMemory();
      expect(
        [for (final a in s.attachmentsOn(t.id)) await svc.load(a)],
        [
          [1, 2, 3],
          [4, 5],
        ],
      );
    },
  );

  test('DT-4: clearAll clears trash, reminders, comments, attachments, activities and focus sessions', () async {
    final s = seeded();
    final svc = AttachmentService(MemoryBlobCache());
    s.attachmentService = svc;
    final t = s.tasks.single;
    s.setReminder(t, at: s.now + 60000);
    s.addComment(t, 'Hello');
    await svc.add(s, t, 'a.txt', [1, 2, 3]);
    s.focusSessions.add(
      FocusSession(
        id: s.newId(),
        taskId: t.id,
        startedAt: 1,
        endedAt: 2,
        durationMs: 1,
        createdAt: 1,
      ),
    );
    final doomed = s.addProject('Trashed');
    s.deleteProject(doomed);
    expect(s.trashItems, isNotEmpty);

    await s.clearAll();
    expect(s.tasks, isEmpty);
    expect(s.projects, isEmpty);
    expect(s.trashItems, isEmpty);
    expect(s.reminders, isEmpty);
    expect(s.comments, isEmpty);
    expect(s.attachments, isEmpty);
    expect(s.activities, isEmpty);
    expect(s.focusSessions, isEmpty);

    expect(s.undo(), isTrue);
    expect(s.tasks, hasLength(1));
    expect(s.reminders, hasLength(1));
    expect(s.comments, hasLength(1));
    expect(s.attachments, hasLength(1));
  });

  testWidgets('Settings exports to a file and imports one, with Undo', (
    tester,
  ) async {
    final files = FakeFiles();
    fileIo = files;
    addTearDown(() => fileIo = const FileIo());
    final store = await pumpApp(tester, empty: true);
    store.addTask(title: 'Water plants');
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Data'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('export')));
    await settle(tester);
    expect(files.savedName, startsWith('atlas-todo-export-'));
    expect(files.saved, contains('Water plants'));

    final other = seeded();
    files.toOpen = serializeBundle(exportBundle(other));
    await tester.tap(find.byKey(const ValueKey('import')));
    await settle(tester);
    expect(
      store.tasks.map((t) => t.title),
      containsAll(['Water plants', 'First']),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.tasks.map((t) => t.title), ['Water plants']);
    await tester.pump(const Duration(seconds: 15));
  });

  Future<AppStore> openData(WidgetTester tester) async {
    final store = await pumpApp(tester, empty: true);
    store.addTask(title: 'Water plants');
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Data'));
    await settle(tester);
    await tester.tap(find.text('Delete all'));
    await settle(tester);
    return store;
  }

  final go = find.byKey(const ValueKey('delete-all-go'));
  bool armed(WidgetTester tester) =>
      tester.widget<FilledButton>(go).onPressed != null;

  testWidgets(
    'DT-4: Delete all saves an export first, needs DELETE typed, and undoes',
    (tester) async {
      final files = FakeFiles();
      fileIo = files;
      addTearDown(() => fileIo = const FileIo());
      final store = await openData(tester);
      expect(find.textContaining('1 task, '), findsOneWidget);
      expect(armed(tester), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('delete-all-confirm')),
        'delete',
      );
      await tester.pump();
      expect(armed(tester), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('delete-all-confirm')),
        'DELETE',
      );
      await tester.pump();
      await tester.tap(go);
      await settle(tester);
      expect(files.saved, contains('Water plants'));
      expect(store.tasks, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(store.tasks.map((t) => t.title), ['Water plants']);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('DT-4: an export that is not saved deletes nothing', (
    tester,
  ) async {
    final files = FakeFiles()..canSave = false;
    fileIo = files;
    addTearDown(() => fileIo = const FileIo());
    final store = await openData(tester);
    await tester.enterText(
      find.byKey(const ValueKey('delete-all-confirm')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(go);
    await settle(tester);
    // The save was cancelled: nothing is deleted.
    expect(store.tasks.map((t) => t.title), ['Water plants']);
    await tester.pump(const Duration(seconds: 15));
  });
}
