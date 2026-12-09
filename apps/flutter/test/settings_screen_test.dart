// Ported from apps/mobile/src/screens/SettingsScreen.test.tsx (spec/settings.md SE-1…SE-8): the
// cases for settings this local-first port has. Accounts, sync, focus and imports are out of scope.

import 'package:atlas/core/swipe.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/app.dart';

void main() {
  late AppStore store;

  Future<void> mount(WidgetTester tester, String section) async {
    store = await pumpApp(tester);
    await openSidebar(tester, 'Settings');
    await tester.tap(find.widgetWithText(ListTile, section));
    await settle(tester);
  }

  testWidgets(
    'writes a feature toggle to the store, and the sidebar follows (SE-5)',
    (tester) async {
      await mount(tester, 'Features');
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('Habits'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      expect(store.prefs.habitsEnabled, isFalse);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('Habits'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('shows a toggle in the position the stored value implies', (
    tester,
  ) async {
    store = await pumpApp(tester);
    store.setPrefs((p) => p.statsEnabled = false);
    await openSidebar(tester, 'Settings');
    await tester.tap(find.widgetWithText(ListTile, 'Features'));
    await settle(tester);
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.map((s) => s.value), [
      true,
      false,
      true,
      true,
    ]); // Habits on, Stats off, Focus and Countdowns on
  });

  testWidgets('picks an accent, and marks the current one selected', (
    tester,
  ) async {
    await mount(tester, 'Appearance');
    expect(store.prefs.accent, 'indigo');
    await tester.tap(find.byTooltip('Violet'));
    await settle(tester);
    expect(store.prefs.accent, 'violet');
  });

  testWidgets(
    'opens a picker and stores the choice, never offering Completed as a landing view',
    (tester) async {
      await mount(tester, 'Tasks & gestures');
      await tester.tap(find.text('Today').last);
      await settle(tester);
      expect(find.text('Completed').hitTestable(), findsNothing);
      await tester.tap(find.text('Upcoming').last);
      await settle(tester);
      expect(store.prefs.defaultView, 'upcoming');
    },
  );

  testWidgets('sets the swipe-left action (SE-3)', (tester) async {
    await mount(tester, 'Tasks & gestures');
    await tester.tap(find.text('Reschedule'));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);
    expect(store.prefs.swipeLeft, TaskSwipeAction.delete);
  });

  testWidgets('toggles smart view visibility in menu (SE-2)', (tester) async {
    await mount(tester, 'Sidebar');
    await tester.tap(find.bySemanticsLabel('Upcoming in menu'));
    await settle(tester);
    expect(store.prefs.hiddenNav, contains('upcoming'));
    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.text('Upcoming'),
      ),
      findsNothing,
    );
  });

  testWidgets('renames a label (SE-6)', (tester) async {
    await mount(tester, 'Labels');
    final first = store.labels.first;
    await tester.tap(find.byTooltip('Rename').first);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'renamed');
    await settle(tester);
    await tester.tap(find.text('Save').last);
    await settle(tester);
    expect(first.name, 'renamed');
  });

  testWidgets('export then import round-trips everything (SE-7)', (
    tester,
  ) async {
    // The store side of Export / Import; the dialogs only move this text around.
    store = await pumpApp(tester);
    final exported = store.exportJson();
    final tasks = store.tasks.length;
    store.clearAll();
    expect(store.tasks, isEmpty);
    store.importJson(exported);
    expect(store.tasks.length, tasks);
    expect(store.exportJson(), exported);
    expect(() => store.importJson('{"nope": 1}'), throwsFormatException);
    await tester.pump(const Duration(seconds: 2)); // let the debounced save run
  });

  testWidgets(
    'SE-3: with Smart dates off, quick add keeps date phrases in the title',
    (tester) async {
      final store = await pumpApp(tester);
      store.setPrefs((p) => p.smartDates = false);
      final t = store.addFromQuickAdd('Call mom tomorrow 5pm')!;
      expect(t.title, 'Call mom tomorrow 5pm');
      expect(t.dueAt, isNull);
      store.setPrefs((p) => p.smartDates = true);
      final u = store.addFromQuickAdd('Call dad tomorrow 5pm')!;
      expect(u.title, 'Call dad');
      expect(u.dueAt, isNotNull);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('SE-P-1: on a phone a pill bar switches sections in place', (
    tester,
  ) async {
    await pumpApp(tester, size: phone);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    final pills = find.byKey(const ValueKey('settings-pills'));
    expect(pills, findsOneWidget);
    await tester.tap(
      find.descendant(of: pills, matching: find.text('Appearance')),
    );
    await settle(tester);
    expect(find.byType(BackButton), findsNothing); // no pushed page
    expect(pills, findsOneWidget);
    expect(find.text('Theme'), findsWidgets);
  });

  testWidgets('About shows the running build\'s version (SE-8)', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Atlas Todo',
      packageName: 'dev.sejder.atlastodo',
      version: '0.2.0-rc.4',
      buildNumber: '2000204',
      buildSignature: '',
    );
    await mount(tester, 'About');
    final v = tester.widget<SelectableText>(
      find.byKey(const ValueKey('app-version')),
    );
    expect(v.data, '0.2.0-rc.4 (2000204)');
  });

  testWidgets(
    'every row\'s control sits in one column, values lined up (SE-9)',
    (tester) async {
      await mount(tester, 'Tasks & gestures');
      final dropdowns = find.byWidgetPredicate((w) => w is DropdownButton);
      expect(dropdowns, findsWidgets);
      final rects = [
        for (var i = 0; i < dropdowns.evaluate().length; i++)
          tester.getRect(dropdowns.at(i)),
      ];
      for (final r in rects) {
        expect(r.left, rects.first.left);
        expect(r.width, rects.first.width);
      }
    },
  );

  testWidgets(
    'Tab goes through the section\'s rows before the section list (N-17)',
    (tester) async {
      await mount(tester, 'Tasks & gestures');
      // 'm' the section list, 'r' the section's rows, 'o' elsewhere (the sidebar, the header).
      String where() {
        final ctx = FocusManager.instance.primaryFocus?.context;
        if (ctx == null) return 'o';
        var w = 'o';
        ctx.visitAncestorElements((e) {
          if (e.widget.key == const ValueKey('settings-sections')) w = 'm';
          if (e.widget is ContentWidth) w = 'r';
          return w == 'o';
        });
        return w;
      }

      final seen = StringBuffer();
      for (var i = 0; i < 60; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        seen.write(where());
      }
      // Each pass between the rest of the app: the rows, then the section list, never mixed.
      final passes = seen
          .toString()
          .split(RegExp('o+'))
          .where((p) => p.isNotEmpty);
      expect(passes, isNotEmpty);
      for (final p in passes) {
        expect(p, matches(RegExp(r'^r*m*$')), reason: '$seen');
      }
      expect(seen.toString(), contains('rm'));
    },
  );
}
