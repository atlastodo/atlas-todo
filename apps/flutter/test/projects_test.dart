// Project and section operations through the store and the menus (spec/projects.md P-2, P-5).

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons, Size;
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/screens/lists.dart';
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

  testWidgets(
    'P-6: Projects lists the active ones, then Archived (unarchive or delete), then Labels',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addProject('Alpha');
      final bravo = store.addProject('Bravo');
      final charlie = store.addProject('Charlie');
      for (final p in [bravo, charlie]) {
        store.updateProject(p, (x) => x.archivedAt = store.now);
      }
      final home = store.addLabel('home');
      store.addTask(title: 'Fix shelf', labelIds: [home.id]);
      await openSidebar(tester, 'Projects');
      double y(Finder f) => tester.getTopLeft(f).dy;
      final archivedHead = find.textContaining(RegExp('^ARCHIVED'));
      final labelsHead = find.textContaining(RegExp('^LABELS'));
      final page = find.byType(ListPage);
      Finder onPage(String t) =>
          find.descendant(of: page, matching: find.text(t));
      expect(y(onPage('Alpha')), lessThan(y(archivedHead)));
      expect(y(onPage('Bravo')), greaterThan(y(archivedHead)));
      expect(y(onPage('Bravo')), lessThan(y(labelsHead)));
      expect(y(onPage('home')), greaterThan(y(labelsHead)));
      expect(
        find.descendant(
          of: find
              .ancestor(of: onPage('home'), matching: find.byType(Row))
              .first,
          matching: find.text('1'),
        ),
        findsOneWidget,
        reason: 'its open tasks',
      );

      await tester.tap(find.text('Unarchive').first);
      await settle(tester);
      expect(store.project(bravo.id)!.archivedAt, isNull);
      expect(y(onPage('Bravo')), lessThan(y(archivedHead)));

      await tester.tap(find.byTooltip('Delete'));
      await settle(tester);
      expect(find.text('Delete project?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      expect(store.project(charlie.id), isNull);
      expect(archivedHead, findsNothing);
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
    'hovering a row shows its buttons without changing its height or covering its title (T-R-6)',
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
        final text = tester.getRect(find.text(title));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(before.center);
        await tester.pump();
        expect(find.byTooltip('More'), findsOneWidget, reason: title);
        expect(row().height, before.height, reason: title);
        expect(tester.getRect(find.text(title)), text, reason: title);
        for (final button in ['Add subtask', 'More']) {
          expect(
            tester.getRect(find.byTooltip(button)).overlaps(text),
            isFalse,
            reason: '$button over $title',
          );
        }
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

  testWidgets('P-6: each row shows its counts whole, the arrows in line', (
    tester,
  ) async {
    final store = await pumpApp(
      tester,
      empty: true,
      size: const Size(1000, 800),
    );
    for (final (name, late) in [
      ('Website relaunch', 12),
      ('A project with a name far too long to fit in one row of the list', 1),
      ('Home', 0),
    ]) {
      final p = store.addProject(name);
      for (var i = 0; i < late; i++) {
        store.addTask(title: 'T$i', projectId: p.id, dueAt: 100000);
      }
    }
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.projects));
    await settle(tester);
    for (final text in ['12 overdue  ·  12 open', '1 overdue  ·  1 open']) {
      final counts = tester.renderObject<RenderParagraph>(
        find.text(text, findRichText: true),
      );
      expect(counts.didExceedMaxLines, isFalse, reason: text);
    }
    final arrows = find.byIcon(Icons.chevron_right);
    expect({
      for (final e in arrows.evaluate())
        tester.getCenter(find.byWidget(e.widget)).dx,
    }, hasLength(1));
    await tester.pump(const Duration(seconds: 15));
  });
}
