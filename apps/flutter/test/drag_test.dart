// Drag and drop in a project list (spec/projects.md P-3, T-DD-1…3) and paint selection
// (spec/lists.md L-S-4).

import 'package:atlas/data/store.dart';
import 'package:atlas/ui/selection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

/// The row of the task titled [title] (its hit-test tag, the row without its subtasks).
Rect rowOf(WidgetTester tester, String title) => tester.getRect(
  find.ancestor(of: find.text(title), matching: find.byType(MetaData)).first,
);

/// Holds the row titled [from] and drops it at [fraction] of the height of the row titled [onto].
Future<void> dragOnto(
  WidgetTester tester,
  String from,
  String onto,
  double fraction,
) async {
  final start = rowOf(tester, from).centerLeft + const Offset(80, 0);
  final g = await tester.startGesture(start);
  await tester.pump(
    const Duration(milliseconds: 400),
  ); // past the long-press delay
  final r = rowOf(tester, onto);
  final to = Offset(r.left + 120, r.top + r.height * fraction);
  // A few steps, as a finger would, so the target sees the drag move.
  for (var i = 1; i <= 4; i++) {
    await g.moveTo(Offset.lerp(start, to, i / 4)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await settle(tester);
}

Future<AppStore> openWebsite(WidgetTester tester) async {
  final store = await pumpApp(tester);
  await openSidebar(tester, 'Website relaunch');
  return store;
}

void main() {
  testWidgets(
    'dragging a subtask moves the subtask, not its parent, and the middle of a row nests (P-3, T-DD-2)',
    (tester) async {
      final store = await openWebsite(tester);
      final review = store.liveTasks.firstWhere(
        (t) => t.title.startsWith('Review mobile'),
      );
      final hero = store.liveTasks.firstWhere(
        (t) => t.title == 'Hero illustration',
      );
      final onboarding = store.liveTasks.firstWhere(
        (t) => t.title == 'Onboarding screens',
      );
      final reviewOrder = review.sortOrder;

      await dragOnto(tester, 'Onboarding screens', 'Hero illustration', 0.5);

      expect(onboarding.parentId, hero.id);
      expect(review.parentId, isNull);
      expect(review.sortOrder, reviewOrder);
      expect(
        store.subtasks(review.id).map((t) => t.title),
        isNot(contains('Onboarding screens')),
      );
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('the top edge of a row drops before it (T-DD-1)', (tester) async {
    final store = await openWebsite(tester);
    final finalize = store.liveTasks.firstWhere(
      (t) => t.title == 'Finalize the color palette',
    );
    final hero = store.liveTasks.firstWhere(
      (t) => t.title == 'Hero illustration',
    );

    await dragOnto(
      tester,
      'Hero illustration',
      'Finalize the color palette',
      0.1,
    );

    expect(hero.parentId, isNull);
    expect(hero.sectionId, finalize.sectionId);
    expect(hero.sortOrder, lessThan(finalize.sortOrder));
    expect(
      rowOf(tester, 'Hero illustration').top,
      lessThan(rowOf(tester, 'Finalize the color palette').top),
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'a subtask dropped on the bottom edge of a top-level row becomes top-level after it (T-DD-1)',
    (tester) async {
      final store = await openWebsite(tester);
      final finalize = store.liveTasks.firstWhere(
        (t) => t.title == 'Finalize the color palette',
      );
      final hero = store.liveTasks.firstWhere(
        (t) => t.title == 'Hero illustration',
      );
      final checkout = store.liveTasks.firstWhere(
        (t) => t.title == 'Checkout flow',
      );

      await dragOnto(
        tester,
        'Checkout flow',
        'Finalize the color palette',
        0.9,
      );

      expect(checkout.parentId, isNull);
      expect(checkout.sectionId, finalize.sectionId);
      expect(checkout.sortOrder, greaterThan(finalize.sortOrder));
      expect(checkout.sortOrder, lessThan(hero.sortOrder));
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('a task cannot be dropped inside its own subtree (T-DD-3)', (
    tester,
  ) async {
    final store = await openWebsite(tester);
    final review = store.liveTasks.firstWhere(
      (t) => t.title.startsWith('Review mobile'),
    );

    await dragOnto(
      tester,
      'Review mobile mockups with the team',
      'Onboarding screens',
      0.5,
    );

    expect(review.parentId, isNull);
    expect(
      find.text('A task can’t go inside its own subtasks'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  group('paint selection (L-S-4)', () {
    const a = 'Finalize the color palette',
        b = 'Hero illustration',
        c = 'Review mobile mockups with the team';

    Future<SelectionController> startSelecting(WidgetTester tester) async {
      await openWebsite(tester);
      await tester.tap(find.text('Select'));
      await settle(tester);
      return SelectionScope.read(tester.element(find.text(a)))!;
    }

    testWidgets(
      'a mouse drag across rows selects the run, and dragging back shrinks it',
      (tester) async {
        final sel = await startSelecting(tester);
        final ids = sel.visible;
        final g = await tester.startGesture(
          rowOf(tester, a).center,
          kind: PointerDeviceKind.mouse,
        );
        await g.moveTo(rowOf(tester, b).center);
        await tester.pump();
        await g.moveTo(rowOf(tester, c).center);
        await tester.pump();
        expect(sel.ids, {ids[0], ids[1], ids[2]});
        await g.moveTo(rowOf(tester, b).center);
        await tester.pump();
        expect(sel.ids, {ids[0], ids[1]});
        await g.up();
        await settle(tester);
        // The release was not also a tap on the first row.
        expect(sel.ids, {ids[0], ids[1]});
      },
    );

    testWidgets('starting on a selected row deselects the run', (tester) async {
      final sel = await startSelecting(tester);
      sel.selectAll(sel.visible);
      await tester.pump();
      final g = await tester.startGesture(
        rowOf(tester, a).center,
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(rowOf(tester, b).center);
      await tester.pump();
      await g.up();
      await settle(tester);
      expect(sel.contains(sel.visible[0]), isFalse);
      expect(sel.contains(sel.visible[1]), isFalse);
      expect(sel.contains(sel.visible[2]), isTrue);
    });

    testWidgets('on touch, dragging along the selection marks paints', (
      tester,
    ) async {
      final sel = await startSelecting(tester);
      final ids = sel.visible;
      final markX = rowOf(tester, a).left + 18;
      final start = Offset(markX, rowOf(tester, a).center.dy);
      final g = await tester.startGesture(start);
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(
          Offset(
            markX,
            start.dy + (rowOf(tester, c).center.dy - start.dy) * i / 6,
          ),
        );
        await tester.pump();
      }
      await g.up();
      await settle(tester);
      expect(sel.ids, {ids[0], ids[1], ids[2]});
    });

    testWidgets('a plain tap still toggles one row', (tester) async {
      final sel = await startSelecting(tester);
      await tester.tap(find.text(b));
      await tester.pump();
      expect(sel.ids, {sel.visible[1]});
    });
  });
}
