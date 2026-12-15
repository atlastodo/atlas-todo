// PF-*: folders and nested projects (partly ported from projectTree.test.ts).

import 'dart:io';

import 'package:atlas/core/project_tree.dart';
import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

Project p(
  String id, {
  String? parent,
  double sort = 0,
  bool folder = false,
  int? archivedAt,
}) => Project(
  id: id,
  name: id,
  color: '#000000',
  parentId: parent,
  sortOrder: sort,
  kind: folder ? 'folder' : 'project',
  archivedAt: archivedAt,
);

AppStore newTestStore() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
)..replaceData({'version': 1});

List<String> ids(List<FlatProjectRow> rows) => [
  for (final r in rows) '${'  ' * r.depth}${r.project.id}',
];

void main() {
  final forest = [
    p('work', folder: true, sort: 1),
    p('clients', folder: true, parent: 'work', sort: 2),
    p('acme', parent: 'clients'),
    p('internal', parent: 'work', sort: 1),
    p('home', sort: 2),
  ];
  test(
    'nests under folders arbitrarily deep, siblings by sort order then name',
    () {
      expect(ids(flattenProjectTree(forest)), [
        'work',
        '  internal',
        '  clients',
        '    acme',
        'home',
      ]);
      expect(flattenProjectTree(forest).first.childCount, 2);
      expect(
        buildProjectTree(forest).first.children.last.children.single.project.id,
        'acme',
      );
    },
  );
  test('an orphan is a root; a collapsed folder keeps its row', () {
    expect(ids(flattenProjectTree([p('lost', parent: 'gone')])), ['lost']);
    expect(ids(flattenProjectTree(forest, {'clients'})), [
      'work',
      '  internal',
      '  clients',
      'home',
    ]);
  });
  test('ancestors, descendants and a cycle in the data', () {
    expect(projectAncestors(forest, 'acme').map((x) => x.id), [
      'clients',
      'work',
    ]);
    expect(projectDescendantIds(forest, 'work'), {
      'clients',
      'acme',
      'internal',
    });
    final loop = [p('a', parent: 'b'), p('b', parent: 'a')];
    expect(projectAncestors(loop, 'a').map((x) => x.id), ['b']);
    expect(projectDescendantIds(loop, 'a'), {'b'});
    // PF-1: cyclic folders promote deterministically to top level instead of vanishing.
    expect(flattenProjectTree(loop).map((r) => r.project.id).toSet(), {
      'a',
      'b',
    });
    expect(hiddenProjectIds(loop), isEmpty);
  });
  test('wouldCycleProject', () {
    expect(wouldCycleProject(forest, 'work', 'work'), isTrue);
    expect(wouldCycleProject(forest, 'work', 'clients'), isTrue);
    expect(wouldCycleProject(forest, 'clients', null), isFalse);
    expect(wouldCycleProject(forest, 'acme', 'work'), isFalse);
    expect(
      wouldCycleProject([p('a', parent: 'b'), p('b', parent: 'a')], 'x', 'a'),
      isFalse,
    );
  });
  test('hiddenProjectIds: an archived folder hides its subtree', () {
    final archived = [
      for (final x in forest)
        x.id == 'work' ? p('work', folder: true, archivedAt: 1) : x,
    ];
    expect(hiddenProjectIds(archived), {'work', 'clients', 'acme', 'internal'});
    expect(hiddenProjectIds(forest), isEmpty);
  });
  test('a 100,000-deep chain flattens without overflowing', () {
    final chain = [
      for (var i = 0; i < 100000; i++)
        p('f$i', folder: true, parent: i == 0 ? null : 'f${i - 1}'),
    ];
    expect(flattenProjectTree(chain).last.depth, 99999);
  });

  test('the store: folders hold projects, moves refuse cycles, archive and delete take the subtree', () {
    final store = newTestStore();
    final work = store.addProject('Work', folder: true);
    final sub = store.addProject('Clients', folder: true, parentId: work.id);
    final acme = store.addProject('Acme', parentId: sub.id);
    final t = store.addTask(title: 'Invoice', projectId: acme.id);
    expect(store.activeProjects.map((x) => x.name), contains('Acme'));
    expect(store.activeProjects.map((x) => x.name), isNot(contains('Work')));
    expect(store.projectPath(acme), 'Work / Clients / Acme');
    expect(store.moveProject(work, sub.id), isFalse);
    expect(
      store.addProject('Stray', parentId: acme.id).parentId,
      isNull,
      reason: 'only a folder holds projects',
    );
    store.updateProject(work, (x) => x.archivedAt = store.now);
    expect(store.activeProjects.map((x) => x.name), isNot(contains('Acme')));
    expect(store.liveTasks.map((x) => x.id), isNot(contains(t.id)));
    store.updateProject(work, (x) => x.archivedAt = null);
    expect(store.liveTasks.map((x) => x.id), contains(t.id));
    // L-6: the folder goes to the trash with what is in it, and comes back with it.
    store.deleteProject(work);
    expect(store.projects.map((x) => x.name), isNot(contains('Clients')));
    expect(store.projects.map((x) => x.name), isNot(contains('Acme')));
    expect(store.liveTasks.map((x) => x.id), isNot(contains(t.id)));
    expect(store.trashItems.map((i) => i.name), ['Work']);
    store.restoreItem(TrashKind.folder, work.id);
    expect(store.projectPath(acme), 'Work / Clients / Acme');
    expect(store.liveTasks.map((x) => x.id), contains(t.id));
  });

  testWidgets('Projects: new folder, move a project in, collapse it', (
    tester,
  ) async {
    final store = await pumpApp(tester, empty: true);
    final garden = store.addProject('Garden');
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.projects));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('new-folder')));
    await settle(tester);
    expect(find.text('New folder'), findsWidgets);
    await tester.enterText(find.byType(TextField).last, 'Home');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);
    final home = store.projects.singleWhere((x) => x.name == 'Home');
    expect(home.isFolder, isTrue);

    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(Destination(DestKind.project, garden.id));
    await settle(tester);
    await tester.tap(find.byTooltip('Project actions').first);
    await settle(tester);
    await tester.tap(find.text('Move to folder…'));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('folder-picker')),
        matching: find.text('Home'),
      ),
    );
    await settle(tester);
    expect(garden.parentId, home.id);
    expect(find.text('Moved to “Home”'), findsOneWidget);

    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.projects));
    await settle(tester);
    expect(find.byKey(ValueKey('nav-project-${garden.id}')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('folder-${home.id}')));
    await settle(tester);
    expect(store.prefs.folderCollapsed, contains(home.id));
    expect(find.byKey(ValueKey('nav-project-${garden.id}')), findsNothing);
    await tester.pump(const Duration(seconds: 15));
  });
}
