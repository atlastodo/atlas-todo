// HV-1: what a hover or press lights up is the thing itself; menus open from it.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart' show PageHeader, TapTarget;
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'HV-1: Postpone opens its days from the chip, with no tooltip repeating it',
    (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Plan day'));
      await settle(tester);
      expect(find.byTooltip('Postpone'), findsNothing);
      await tester.tap(find.text('Postpone').first);
      await settle(tester);
      expect(find.text('Tomorrow'), findsWidgets);
      await tester.tap(find.text('Tomorrow').last);
      await settle(tester);
      expect(find.text('Moves to Tomorrow'), findsOneWidget);
    },
  );

  testWidgets(
    'HV-1: a menu icon opens against itself; disabled, it does nothing',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Pack bags');
      await openSidebar(tester, 'Inbox');
      await tester.tap(find.text('Select'));
      await settle(tester);
      // Nothing selected: Priority is off.
      await tester.tap(find.byTooltip('Priority'), warnIfMissed: false);
      await settle(tester);
      expect(find.text('Priority 1'), findsNothing);

      await tester.tap(find.text('Pack bags').first);
      await settle(tester);
      final icon = tester.getRect(find.byTooltip('Priority'));
      await tester.tap(find.byTooltip('Priority'));
      await settle(tester);
      final item = find.text('Priority 1');
      expect(item, findsOneWidget);
      // Against the icon: under it, or above it when there is no room below (a bottom toolbar).
      final at = tester.getRect(item);
      expect(at.top >= icon.bottom - 1 || at.bottom <= icon.top + 1, isTrue);
      await tester.tap(item);
      await settle(tester);
      expect(store.tasks.single.priority, 1);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-22: an icon button is a named button, reached with Tab and pressed with Enter',
    (tester) async {
      final handle = tester.ensureSemantics();
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Pack bags');
      await openSidebar(tester, 'Inbox');
      await tester.tap(find.text('Select'));
      await settle(tester);
      SemanticsNode button() => find.semantics
          .byPredicate((n) => n.tooltip == 'Priority')
          .evaluate()
          .single;
      expect(
        button(),
        isSemantics(tooltip: 'Priority', isButton: true, isEnabled: false),
      );
      await tester.tap(find.text('Pack bags').first);
      await settle(tester);
      expect(
        button(),
        isSemantics(tooltip: 'Priority', isButton: true, isEnabled: true),
      );

      // Tab until the keyboard focus is on it, then Enter opens its menu.
      bool focused() {
        final f = FocusManager.instance.primaryFocus?.context;
        return f != null &&
            find
                .descendant(
                  of: find.byTooltip('Priority'),
                  matching: find.byWidgetPredicate(
                    (w) => identical(w, f.widget),
                  ),
                )
                .evaluate()
                .isNotEmpty;
      }

      for (var i = 0; i < 80 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Priority 1'), findsOneWidget);
      handle.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-22: a sidebar item is a named button that says it is shown, reached with Tab',
    (tester) async {
      final handle = tester.ensureSemantics();
      final store = await pumpApp(
        tester,
        size: const Size(1400, 800),
        empty: true,
      );
      store.addTask(title: 'Pack bags');
      await settle(tester);
      SemanticsNode inbox() => find.semantics
          .byPredicate(
            (n) => n.flagsCollection.isButton && n.label.startsWith('Inbox'),
          )
          .evaluate()
          .single;
      expect(inbox(), isSemantics(isButton: true, isSelected: false));

      bool focused() {
        final f = FocusManager.instance.primaryFocus?.context;
        return f != null &&
            find
                .descendant(
                  of: find.ancestor(
                    of: find.text('Inbox'),
                    matching: find.byType(TapTarget),
                  ),
                  matching: find.byWidgetPredicate(
                    (w) => identical(w, f.widget),
                  ),
                )
                .evaluate()
                .isNotEmpty;
      }

      for (var i = 0; i < 80 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(inbox(), isSemantics(isButton: true, isSelected: true));

      // The task's checkbox says whether it is done.
      final check = find.semantics.byPredicate((n) => n.label == 'Complete');
      expect(
        check.evaluate().first,
        isSemantics(isButton: true, hasCheckedState: true, isChecked: false),
      );
      handle.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-22: a control is one named stop for a screen reader: the Add buttons, calendar days, List / Board',
    (tester) async {
      final handle = tester.ensureSemantics();
      final store = await pumpApp(tester, size: const Size(1280, 800));
      Future<void> go(DestKind kind, [String? id]) async {
        Nav.of(tester.element(find.byType(PageHeader).first))
            .go(Destination(kind, id));
        await settle(tester);
      }

      await go(DestKind.habits);
      expect(
        find.semantics.byLabel('New group'),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await go(DestKind.calendar);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      tester.view.physicalSize = const Size(390, 844);
      await settle(tester);
      await go(DestKind.project, store.activeProjects.first.id);
      for (final (name, shown) in [('List', true), ('Board', false)]) {
        expect(
          find.semantics.byLabel(name),
          isSemantics(isButton: true, isSelected: shown, hasTapAction: true),
        );
      }
      handle.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'N-23: a menu dims the page behind it, and a tap outside closes it',
    (tester) async {
      await pumpApp(tester);
      await openSidebar(tester, 'Inbox');
      bool dimmed() => find
          .byWidgetPredicate(
            (w) => w is ModalBarrier && w.color != null && w.color!.a > 0.1,
          )
          .evaluate()
          .isNotEmpty;
      expect(dimmed(), isFalse);
      await tester.tap(find.byTooltip('View options').first);
      await settle(tester);
      expect(
        find.textContaining(RegExp('group by', caseSensitive: false)),
        findsWidgets,
      );
      expect(dimmed(), isTrue);
      await tester.tapAt(const Offset(5, 700));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.textContaining(RegExp('group by', caseSensitive: false)),
        findsNothing,
      );
      expect(dimmed(), isFalse);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
