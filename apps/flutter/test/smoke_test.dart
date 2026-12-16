// Renders every destination on the demo data at desktop and phone width, opens a task, and drives
// the gestures the specs call for (swipe, menu, plan day, selection). Any framework error (an
// overflow, a bad layout) fails the test.

import 'dart:io';

import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/strings.dart';
import 'package:atlas/core/swipe.dart';
import 'package:atlas/data/seed.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/main.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/common.dart' show PageHeader;
import 'package:material_ui/material_ui.dart';
import 'package:atlas/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<AppStore> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(
      QuickAddLexicons.fromJson(
        File('assets/quick_add_lexicons.json').readAsStringSync(),
      ),
    );
    seedDemo(store); // SE-7b: a new install is empty; these run on the samples
    await tester.runAsync(store.load);
    store.firstRun = false; // no setup wizard over the tests
    await tester.pumpWidget(StoreScope(store: store, child: const AtlasApp()));
    await tester.pump(const Duration(milliseconds: 500));
    return store;
  }

  /// Two frames: the first starts an animation, the second sees it through.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> goTo(WidgetTester tester, String label, bool phone) async {
    if (phone) {
      await tester.tap(find.text(tr('Menu')));
      await settle(tester);
      final sheet = find.byKey(const ValueKey('menu-sheet'));
      final matches = find.descendant(of: sheet, matching: find.text(label));
      for (var i = 0; i < 40 && matches.evaluate().isEmpty; i++) {
        await tester.drag(sheet, const Offset(0, -100));
        await tester.pump();
      }
      final item = matches.last;
      await tester.ensureVisible(item);
      await tester.pump();
      await tester.tap(item);
    } else {
      final item = find.descendant(
        of: find.byType(Sidebar),
        matching: find.text(label),
      );
      if (item.hitTestable().evaluate().isEmpty) {
        final list = find
            .descendant(
              of: find.byType(Sidebar),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.drag(list, const Offset(0, 3000)); // back to the top
        await tester.pump();
        await tester.scrollUntilVisible(item, 100, scrollable: list);
      }
      // To the top of the list: near its end the pinned footer covers it.
      await tester.ensureVisible(item);
      await tester.pump();
      await tester.tap(item);
    }
    await settle(tester);
  }

  for (final (name, size) in [
    ('desktop', const Size(1440, 1000)),
    ('phone', const Size(400, 860)),
    // N-15: tablets rotate, so every screen fits both ways.
    ('tablet portrait', const Size(800, 1280)),
    ('tablet landscape', const Size(1280, 800)),
    ('small tablet portrait', const Size(768, 1024)),
    ('small tablet landscape', const Size(1024, 768)),
  ]) {
    final phone = size.width < 900;
    testWidgets('every screen renders ($name)', (tester) async {
      final store = await pumpApp(tester, size);
      // N-2b: under 1200 px the sidebar starts as icons; open it to walk it by name.
      if (!phone && size.width < 1200) {
        await tester.tap(find.byTooltip('Expand sidebar'));
        await settle(tester);
      }
      expect(find.text('Today'), findsWidgets);

      for (final d in [
        'Upcoming',
        'Inbox',
        'All tasks',
        'Projects',
        'Calendar',
        'Filters',
        'Habits',
        'Stats',
        'Completed',
        'Recently deleted',
        'Settings',
        'Search',
      ]) {
        await goTo(tester, d, phone);
      }
      if (phone) {
        // N-9: on phones Search is a sheet over the view.
        await settle(tester);
        expect(find.byKey(const ValueKey('search-sheet')), findsOneWidget);
        await tester.tapAt(const Offset(10, 10)); // the barrier closes it
        await settle(tester);
      }
      await goTo(tester, store.activeProjects.first.name, phone);
      await tester.tap(find.text('Review mobile mockups with the team').first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.scrollUntilVisible(
        find.text('Subtasks'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Subtasks'), findsOneWidget);
    });
  }

  // N-15: nothing overflows in the longer languages or with larger text (the system's font size).
  for (final (name, size, lang, scale) in [
    ('phone, text at 130%', const Size(400, 860), 'en', 1.3),
    ('phone, text at 200%', const Size(400, 860), 'en', 2.0),
    ('desktop, text at 200%', const Size(1440, 1000), 'en', 2.0),
    for (final l in ['fr', 'de', 'es', 'pl'])
      ('phone, $l', const Size(400, 860), l, 1.0),
  ]) {
    final phone = size.width < 900;
    testWidgets('N-15: every screen fits ($name)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      Future<String> read(String path) => File(path).readAsString();
      await tester.runAsync(() => Strings.load(lang, read));
      addTearDown(() => tester.runAsync(() => Strings.load('en', read)));
      await pumpApp(tester, size);
      for (final d in [
        'Upcoming',
        'Inbox',
        'All tasks',
        'Projects',
        'Calendar',
        'Filters',
        'Habits',
        'Stats',
        'Completed',
        'Recently deleted',
        'Settings',
      ]) {
        await goTo(tester, tr(d), phone);
      }
      await goTo(tester, tr('Today'), phone);
      await tester.pump(const Duration(seconds: 15));
    });
  }

  // N-15: the narrowest phone, the largest text, the longest words.
  for (final lang in ['de', 'pl']) {
    testWidgets(
      'N-15: the lists, a project, its tasks and Trash fit 320 points at 200% ($lang)',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        Future<String> read(String path) => File(path).readAsString();
        await tester.runAsync(() => Strings.load(lang, read));
        addTearDown(() => tester.runAsync(() => Strings.load('en', read)));
        // The app's own font (N-21): the test one is much wider.
        await tester.runAsync(() {
          final inter = FontLoader('Inter');
          for (final f in Directory('assets/fonts/inter').listSync()) {
            if (f is File && f.path.endsWith('.ttf')) {
              inter.addFont(
                Future.value(ByteData.sublistView(f.readAsBytesSync())),
              );
            }
          }
          return inter.load();
        });
        final store = await pumpApp(tester, const Size(320, 640));
        store.deleteTask(store.openTasks.first);
        Future<void> go(DestKind kind, [String? id]) async {
          Nav.of(tester.element(find.byType(PageHeader).first))
              .go(Destination(kind, id));
          await settle(tester);
        }

        for (final k in [DestKind.today, DestKind.trash, DestKind.habits]) {
          await go(k);
        }
        final p = store.activeProjects.first;
        await go(DestKind.project, p.id);
        final t = store.openTasks.firstWhere((t) => t.projectId == p.id);
        Nav.of(tester.element(find.byType(PageHeader).first)).openTask(t);
        await settle(tester);
        expect(find.text(p.name), findsWidgets);
        expect(find.byTooltip(tr('More')), findsOneWidget);
        await tester.pump(const Duration(seconds: 15));
      },
    );
  }

  testWidgets('swiping a row left opens the quick reschedule sheet (T-SW-7)', (
    tester,
  ) async {
    await pumpApp(tester, const Size(400, 860));
    await tester.drag(
      find.text('Pay the electricity bill').first,
      const Offset(-150, 0),
    );
    await settle(tester);
    expect(find.text('This weekend'), findsOneWidget);
    expect(find.text('No date'), findsOneWidget);
    await tester.tap(find.text('Tomorrow'));
    await settle(tester);
    expect(find.textContaining('Moved'), findsOneWidget);
  });

  testWidgets(
    'T-SW-5, T-SW-6: a swipe shows its action\'s icon and colour, ticks at the threshold, and is never a tap',
    (tester) async {
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      final store = await pumpApp(tester, const Size(400, 860));
      const row = 'Pay the electricity bill';
      for (final (action, icon, color) in [
        (TaskSwipeAction.complete, Icons.check, const Color(0xFF059669)),
        (
          TaskSwipeAction.schedule,
          Icons.edit_calendar_outlined,
          const Color(0xFFD97706),
        ),
        (TaskSwipeAction.delete, Icons.delete_outline, const Color(0xFFDC2626)),
      ]) {
        store.setPrefs((p) => p.swipeLeft = action);
        await settle(tester);
        haptics.clear();
        final g = await tester.startGesture(
          tester.getCenter(find.text(row).first),
        );
        for (var i = 0; i < 10; i++) {
          await g.moveBy(const Offset(-15, 0));
          await tester.pump();
        }
        expect(
          find.byWidgetPredicate(
            (w) => w is Icon && w.icon == icon && w.color == color,
          ),
          findsOneWidget,
          reason: '$action',
        );
        expect(haptics, contains('HapticFeedbackType.selectionClick'));
        // Back under the threshold and let go: nothing happens, and it was not a tap.
        for (var i = 0; i < 10; i++) {
          await g.moveBy(const Offset(15, 0));
          await tester.pump();
        }
        await g.up();
        await settle(tester);
        expect(find.byType(Dialog), findsNothing, reason: 'not a tap');
        expect(store.liveTasks.any((t) => t.title == row), isTrue);
      }
    },
  );

  testWidgets('T-SW-9: in selection mode a swipe does nothing', (tester) async {
    await pumpApp(tester, const Size(400, 860));
    const row = 'Pay the electricity bill';
    await tester.longPress(find.text(row).first);
    await settle(tester);
    await tester.tap(find.text('Select').last);
    await settle(tester);
    await tester.drag(find.text(row).first, const Offset(-150, 0));
    await settle(tester);
    expect(find.text('This weekend'), findsNothing);
  });

  testWidgets('swiping right indents under the row above (T-SW-3, T-ST-1)', (
    tester,
  ) async {
    final store = await pumpApp(tester, const Size(1440, 1000));
    await goTo(tester, 'Website relaunch', false);
    final t = store.liveTasks.firstWhere(
      (t) => t.title == 'Migrate blog posts',
    );
    expect(store.canIndent(t), isTrue);
    await tester.drag(
      find.text('Migrate blog posts').first,
      const Offset(150, 0),
    );
    await settle(tester);
    expect(t.parentId, isNotNull);
  });

  testWidgets('a short drag does nothing (T-SW-2)', (tester) async {
    await pumpApp(tester, const Size(400, 860));
    await tester.drag(
      find.text('Pay the electricity bill').first,
      const Offset(-40, 0),
    );
    await settle(tester);
    expect(find.text('This weekend'), findsNothing);
  });

  testWidgets(
    'swipe left can be set to delete, with its subtasks and Undo (SE-3, T-SW-8)',
    (tester) async {
      final store = await pumpApp(tester, const Size(400, 860));
      store.setPrefs((p) => p.swipeLeft = TaskSwipeAction.delete);
      final bill = store.liveTasks.firstWhere(
        (t) => t.title == 'Pay the electricity bill',
      );
      store.addTask(title: 'Find the meter number', parentId: bill.id);
      await settle(tester);
      await tester.drag(
        find.text('Pay the electricity bill').first,
        const Offset(-150, 0),
      );
      await settle(tester);
      expect(
        store.liveTasks.where((t) => t.title == 'Pay the electricity bill'),
        isEmpty,
      );
      // T-SW-8: its subtasks go with it, and Undo brings them all back.
      expect(
        store.liveTasks.where((t) => t.title == 'Find the meter number'),
        isEmpty,
      );
      expect(find.textContaining('Deleted'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(
        store.liveTasks.where(
          (t) =>
              t.title == 'Pay the electricity bill' ||
              t.title == 'Find the meter number',
        ),
        hasLength(2),
      );
    },
  );

  testWidgets('plan day pulls a task in and applies (L-PD-*)', (tester) async {
    final store = await pumpApp(tester, const Size(1440, 1000));
    await tester.tap(find.text('Plan day'));
    await settle(tester);
    expect(find.text('Plan your day'), findsOneWidget);
    await tester.tap(find.text('Later').first);
    await settle(tester);
    expect(
      find.text('Apply changes'),
      findsOneWidget,
    ); // "later" changes nothing
    await tester.scrollUntilVisible(
      find.text('Add from upcoming'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Add from upcoming'));
    await settle(tester);
    final before = store.today.length;
    await tester.scrollUntilVisible(
      find.text('Add').first,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Add').first);
    await settle(tester);
    await tester.tap(find.textContaining('Apply changes ('));
    await settle(tester);
    expect(store.today.length, before + 1);
  });

  testWidgets(
    'L-PD-2b, SE-1b: a postponed task says where it moves, in the accent colour',
    (tester) async {
      await pumpApp(tester, const Size(1440, 1000));
      await tester.tap(find.text('Plan day'));
      await settle(tester);
      await tester.tap(find.text('Postpone').first);
      await settle(tester);
      await tester.tap(find.text('Tomorrow').last);
      await settle(tester);
      final moves = find.text('Moves to Tomorrow');
      expect(moves, findsOneWidget);
      final c = Theme.of(tester.element(moves)).extension<AtlasColors>()!;
      final style = tester.widget<Text>(moves).style!;
      expect(style.color, c.accentText);
      expect(find.text('Apply changes (1)'), findsOneWidget);
    },
  );

  testWidgets('select mode completes several tasks at once (L-S-*)', (
    tester,
  ) async {
    final store = await pumpApp(tester, const Size(1440, 1000));
    await tester.tap(find.text('Select'));
    await settle(tester);
    await tester.tap(find.text('Pay the electricity bill').first);
    await tester.tap(find.text('Water the plants').first);
    await settle(tester);
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Complete').last);
    await settle(tester);
    // A recurring task spawns its next occurrence, so look for the completed one.
    expect(
      store.liveTasks
          .where((t) => t.title == 'Pay the electricity bill')
          .any((t) => t.isCompleted),
      isTrue,
    );
    expect(find.text('2 selected'), findsNothing);
  });

  testWidgets('sets an estimate from the task detail (T-D-3)', (tester) async {
    final store = await pumpApp(tester, const Size(1440, 1000));
    final t = store.today.first;
    await tester.tap(find.text(t.title).first);
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('30 min'),
      150,
      scrollable: find
          .ancestor(
            of: find.byKey(const ValueKey('reminder-box')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('30 min')),
      alignment: 0.5,
    );
    await settle(tester);
    await tester.tap(find.text('30 min'));
    await settle(tester);
    expect(store.task(t.id)!.estimateMin, 30);
  });
}
