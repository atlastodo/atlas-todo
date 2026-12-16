// L-S-8: selecting whole sections (and board columns) in select mode.

import 'package:atlas/data/models.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  Future<(Project, Section)> openDesign(
    WidgetTester tester,
    AppStore store,
  ) async {
    final p = store.activeProjects.firstWhere(
      (p) => p.name == 'Website relaunch',
    );
    final s = store.sectionsOf(p.id).firstWhere((s) => s.name == 'Design');
    Nav.of(tester.element(find.byType(Sidebar)))
        .go(Destination(DestKind.project, p.id));
    await settle(tester);
    await tester.tap(find.text('Select'));
    await settle(tester);
    return (p, s);
  }

  testWidgets('a section mark selects the section and its tasks; '
      'clearing one of them takes the section out (L-S-8)', (tester) async {
    final store = await pumpApp(tester);
    final (_, s) = await openDesign(tester, store);
    final open = store.liveTasks
        .where((t) => t.sectionId == s.id && !t.isCompleted)
        .toList();

    await tester.tap(find.byKey(ValueKey('section-select-${s.id}')));
    await settle(tester);
    expect(find.text('1 section · ${open.length} selected'), findsOneWidget);
    // Only what applies to sections and tasks alike.
    expect(find.byTooltip('Complete'), findsNothing);
    expect(find.byTooltip('Move to…'), findsOneWidget);
    expect(find.byTooltip('Archive'), findsOneWidget);

    await tester.tap(find.text(open.first.title).first);
    await settle(tester);
    expect(find.text('${open.length - 1} selected'), findsOneWidget);
    expect(find.byTooltip('Complete'), findsOneWidget);
  });

  testWidgets(
    'deleting a selected section takes its tasks; Undo puts it all back (L-S-8)',
    (tester) async {
      final store = await pumpApp(tester);
      final (_, s) = await openDesign(tester, store);
      final ids = store.liveTasks
          .where((t) => t.sectionId == s.id)
          .map((t) => t.id)
          .toSet();
      await tester.tap(find.byKey(ValueKey('section-select-${s.id}')));
      await settle(tester);
      await tester.tap(find.byTooltip('Delete'));
      await settle(tester);
      expect(store.section(s.id), isNull);
      expect(store.liveTasks.where((t) => ids.contains(t.id)), isEmpty);
      expect(find.text('Deleted 1 section'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(store.section(s.id), isNotNull);
      expect(
        store.liveTasks.where((t) => ids.contains(t.id)),
        hasLength(ids.length),
      );
    },
  );

  testWidgets('a board column has a section mark too (L-S-8)', (tester) async {
    final store = await pumpApp(tester);
    final p = store.activeProjects.firstWhere(
      (p) => p.name == 'Website relaunch',
    );
    final s = store.sectionsOf(p.id).firstWhere((s) => s.name == 'Design');
    Nav.of(tester.element(find.byType(Sidebar)))
        .go(Destination(DestKind.project, p.id));
    await settle(tester);
    await tester.tap(find.text('Board'));
    await settle(tester);
    await tester.tap(find.text('Select'));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('section-select-${s.id}')));
    await settle(tester);
    expect(find.textContaining('1 section ·'), findsOneWidget);
  });

  testWidgets(
    'Select in a section\'s ⋯ menu starts select mode with the section (L-S-8)',
    (tester) async {
      final store = await pumpApp(tester);
      final p = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      final s = store.sectionsOf(p.id).firstWhere((s) => s.name == 'Design');
      final open = store.liveTasks
          .where((t) => t.sectionId == s.id && !t.isCompleted)
          .length;
      Nav.of(tester.element(find.byType(Sidebar)))
          .go(Destination(DestKind.project, p.id));
      await settle(tester);
      await tester.tap(find.byTooltip('Section actions').first);
      await settle(tester);
      await tester.tap(find.text('Select').last);
      await settle(tester);
      expect(find.text('1 section · $open selected'), findsOneWidget);
    },
  );
}
