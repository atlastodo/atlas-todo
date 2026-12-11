// Project and section operations through the store and the menus (spec/projects.md P-2, P-5).

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'duplicates a project beside the original, with its sections and open tasks (P-5)',
    (tester) async {
      final store = await pumpApp(tester);
      final web = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      await openSidebar(tester, 'Website relaunch');
      await tester.tap(find.byTooltip('Project actions'));
      await settle(tester);
      await tester.tap(find.text('Duplicate'));
      await settle(tester);
      final copy = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch (copy)',
      );
      final ordered = store.activeProjects;
      expect(ordered.indexOf(copy), ordered.indexOf(web) + 1);
      expect(
        store.sectionsOf(copy.id).map((s) => s.name),
        store.sectionsOf(web.id).map((s) => s.name),
      );
      final open = store.liveTasks
          .where((t) => t.projectId == web.id && !t.isCompleted)
          .length;
      expect(store.liveTasks.where((t) => t.projectId == copy.id).length, open);
      // We land on the copy.
      expect(find.text('Website relaunch (copy)'), findsWidgets);
    },
  );

  testWidgets('duplicates, moves and reorders sections (P-2)', (tester) async {
    final store = await pumpApp(tester);
    final web = store.activeProjects.firstWhere(
      (p) => p.name == 'Website relaunch',
    );
    final home = store.activeProjects.firstWhere((p) => p.name == 'Home');
    final first = store.sectionsOf(web.id).first;
    final count = store.liveTasks
        .where((t) => t.sectionId == first.id && !t.isCompleted)
        .length;

    final copy = store.duplicateSection(first);
    expect(copy.name, '${first.name} (copy)');
    expect(store.sectionsOf(web.id)[1], copy);
    expect(store.liveTasks.where((t) => t.sectionId == copy.id).length, count);

    store.shiftSection(copy, -1);
    expect(store.sectionsOf(web.id).first, copy);

    store.moveSection(copy, home.id);
    expect(store.sectionsOf(home.id).last, copy);
    expect(
      store.liveTasks
          .where((t) => t.sectionId == copy.id)
          .every((t) => t.projectId == home.id),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the section menu offers move and duplicate', (tester) async {
    final store = await pumpApp(tester);
    await openSidebar(tester, 'Website relaunch');
    final web = store.activeProjects.firstWhere(
      (p) => p.name == 'Website relaunch',
    );
    final before = store.sectionsOf(web.id).length;
    await tester.tap(find.byTooltip('Section actions').first);
    await settle(tester);
    expect(find.text('Move to project…'), findsOneWidget);
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(store.sectionsOf(web.id).length, before + 1);
  });

  testWidgets(
    'hovering a row shows its buttons without changing its height (T-R-6)',
    (tester) async {
      await pumpApp(tester);
      await openSidebar(tester, 'Website relaunch');
      for (final title in [
        'Onboarding screens',
        'Hero illustration',
        'Review mobile mockups with the team',
      ]) {
        Rect row() => tester.getRect(
          find
              .ancestor(of: find.text(title), matching: find.byType(MetaData))
              .first,
        );
        final before = row();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(before.center);
        await tester.pump();
        expect(find.byTooltip('More'), findsOneWidget, reason: title);
        expect(row().height, before.height, reason: title);
        await mouse.removePointer();
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'P-H-1: on a narrow phone only List/Board stays in the header; the rest is in ⋯',
    (tester) async {
      final store = await pumpApp(tester, size: const Size(360, 800));
      final web = store.activeProjects.firstWhere(
        (p) => p.name == 'Website relaunch',
      );
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.project, web.id));
      await settle(tester);
      expect(find.byTooltip('Add to favourites'), findsNothing);
      expect(find.byTooltip('Remove from favourites'), findsNothing);
      expect(find.byTooltip('View options'), findsNothing);
      expect(find.text('☰'), findsOneWidget); // icons only below 400 px
      await tester.tap(find.byTooltip('Project actions'));
      await settle(tester);
      final wasFavorite = store.isFavoriteProject(web);
      await tester.tap(
        find.text(wasFavorite ? 'Remove from favourites' : 'Add to favourites'),
      );
      await settle(tester);
      expect(store.isFavoriteProject(store.project(web.id)!), !wasFavorite);
      await tester.tap(find.byTooltip('Project actions'));
      await settle(tester);
      await tester.tap(find.text('Group & sort…'));
      await settle(tester);
      expect(find.byKey(const ValueKey('view-options-sheet')), findsOneWidget);
    },
  );

  testWidgets(
    'P-8: an empty project says so above Add task, until it has one',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final p = store.addProject('Garden');
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(Destination(DestKind.project, p.id));
      await settle(tester);
      expect(find.text('No tasks here — enjoy the calm.'), findsOneWidget);
      store.addTask(title: 'Plant tulips', projectId: p.id);
      await settle(tester);
      expect(find.text('No tasks here — enjoy the calm.'), findsNothing);
      expect(find.text('Plant tulips'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
