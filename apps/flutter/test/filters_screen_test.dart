// Ported from apps/mobile/src/screens/FilterScreen.test.tsx and FiltersScreen.test.tsx
// (spec/filters.md F-2…F-5). "Soft delete" is a delete with Undo here.

import 'package:atlas/data/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  late AppStore store;

  Future<void> openFilters(
    WidgetTester tester, {
    bool withFilters = false,
  }) async {
    store = await pumpApp(tester, empty: true);
    store.addTask(title: 'Urgent thing', priority: 1);
    store.addTask(title: 'Someday thing', priority: 4);
    if (withFilters) {
      store.addFilter('Hot', 'p1', '#ef4444');
      store.addFilter('Low', 'p4', '#3b82f6');
    }
    store.changed();
    await openSidebar(tester, 'Filters');
  }

  Future<void> compose(WidgetTester tester) async {
    await tester.tap(find.text('New filter').last);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.widgetWithText(TextField, field), text);
    await settle(tester);
  }

  testWidgets('previews only the tasks matching the query', (tester) async {
    await openFilters(tester);
    await compose(tester);
    await type(tester, 'Filter query', 'p1');
    expect(find.text('Urgent thing'), findsOneWidget);
    expect(find.text('Someday thing'), findsNothing);
    expect(find.text('1 matching'), findsOneWidget);
  });

  testWidgets('shows a parse error and previews nothing for an invalid query', (
    tester,
  ) async {
    await openFilters(tester);
    await compose(tester);
    await type(tester, 'Filter query', 'p1 &');
    expect(find.text('Enter a valid query to preview'), findsOneWidget);
    expect(find.text('Urgent thing'), findsNothing);
    // F-3: the caret line points into the query, and Create stays off.
    expect(find.textContaining('^'), findsOneWidget);
    await type(tester, 'Filter name', 'Broken');
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('creates a new filter from the composer', (tester) async {
    await openFilters(tester);
    await compose(tester);
    await type(tester, 'Filter name', 'Hot');
    await type(tester, 'Filter query', 'p1');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);
    expect(store.filters, hasLength(1));
    expect(store.filters.single.name, 'Hot');
    expect(store.filters.single.query, 'p1');
    // F-5: it shows in the sidebar.
    expect(find.text('Hot'), findsWidgets);
  });

  testWidgets("toggles a filter's favorite status", (tester) async {
    await openFilters(tester, withFilters: true);
    await tester.tap(find.byTooltip('Favorite').first);
    await settle(tester);
    expect(store.isFavoriteFilter(store.filters.first), isTrue);
    // The sidebar now lists only the favourite.
    expect(store.sidebarFilters.map((f) => f.name), ['Hot']);
  });

  testWidgets('deletes a filter, and Undo puts it back in place', (
    tester,
  ) async {
    await openFilters(tester, withFilters: true);
    await tester.tap(find.byTooltip('Delete filter').first);
    await settle(tester);
    expect(store.filters.map((f) => f.name), ['Low']);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.filters.map((f) => f.name), ['Hot', 'Low']);
  });

  testWidgets('offers New filter inside the empty state', (tester) async {
    await openFilters(tester);
    expect(find.text('No saved filters yet'), findsOneWidget);
    await compose(tester);
    expect(find.widgetWithText(TextField, 'Filter query'), findsOneWidget);
  });

  testWidgets('edits a filter from its result screen (F-4)', (tester) async {
    await openFilters(tester, withFilters: true);
    await tester.tap(find.text('Hot').last);
    await settle(tester);
    expect(find.text('Urgent thing'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit filter'));
    await settle(tester);
    await type(tester, 'Filter query', 'p4');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(store.filters.first.query, 'p4');
    expect(find.text('Someday thing'), findsOneWidget);
    expect(find.text('Urgent thing'), findsNothing);
  });
}
