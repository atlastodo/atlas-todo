// TO-1…4: toasts, after atlas-todo's ToastProvider.

import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

void main() {
  final card = find.byKey(const ValueKey('toast'));

  Future<void> addInToday(WidgetTester tester, String title) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'q');
    await settle(tester);
    await tester.enterText(find.byType(EditableText).first, title);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  testWidgets('adding says where it went, with Open and Undo (TO-2, TO-3)', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addInToday(tester, 'Pay rent');
    expect(find.text('Added to Inbox · Today'), findsOneWidget);
    // The second action shows first.
    final open = tester.getCenter(find.text('Open'));
    final undo = tester.getCenter(find.text('Undo'));
    expect(open.dx, lessThan(undo.dx));

    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
    expect(card, findsNothing);
    Navigator.of(tester.element(find.byType(Dialog))).pop();
    await settle(tester);

    await addInToday(tester, 'Call mum');
    expect(store.liveTasks.any((t) => t.title == 'Call mum'), isTrue);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(store.liveTasks.any((t) => t.title == 'Call mum'), isFalse);
  });

  testWidgets(
    'a toast is a bottom card, at most 384 px wide, in Inter, with ✕ (TO-1)',
    (tester) async {
      await pumpApp(tester);
      final ctx = tester.element(find.byType(Sidebar));
      toast(ctx, 'Copied 13 tasks');
      await settle(tester);
      final box = tester.getRect(card);
      expect(box.width, lessThanOrEqualTo(384));
      expect(box.bottom, greaterThan(desktop.height - 80));
      expect(
        (box.left + box.right) / 2,
        moreOrLessEquals(desktop.width / 2, epsilon: 1),
      );
      final text = tester.widget<RichText>(
        find.descendant(of: card, matching: find.byType(RichText)).first,
      );
      expect(text.text.style?.fontFamily, 'Inter');

      // A new toast replaces the shown one.
      toast(ctx, 'Copied');
      await settle(tester);
      expect(find.text('Copied 13 tasks'), findsNothing);
      expect(card, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('toast-close')));
      await settle(tester);
      expect(card, findsNothing);
    },
  );

  testWidgets(
    'on phones it spans the width and lifts + (with its tip and focus bar) above it (TO-1, H-13, FO-2)',
    (tester) async {
      final store = await pumpApp(tester, size: phone);
      final plus = find.byKey(const ValueKey('fab-add'));
      final tip = find.byKey(const ValueKey('fab-tip'));
      final focusBar = find.byKey(const ValueKey('focus-bar'));
      final restingFab = tester.getRect(plus);
      final restingTip = tester.getRect(tip);
      // H-13: the tip sits directly above + (12 px gap).
      expect(
        restingFab.top - restingTip.bottom,
        moreOrLessEquals(12, epsilon: 1),
      );

      // Start a focus run so the floating focus bar is also on screen (FO-2).
      store.focus.start(null);
      await settle(tester);
      final restingFocus = tester.getRect(focusBar);
      expect(restingFocus.bottom, lessThan(restingFab.top));

      toast(tester.element(plus), 'Deleted 2 tasks');
      await settle(tester);
      final shortCard = tester.getRect(card);
      expect(shortCard.width, phone.width - 32);
      final liftedFab = tester.getRect(plus);
      final liftedTip = tester.getRect(tip);
      final liftedFocus = tester.getRect(focusBar);
      expect(liftedFab.bottom, lessThan(shortCard.top));
      expect(
        liftedFab.top - liftedTip.bottom,
        moreOrLessEquals(12, epsilon: 1),
      );
      expect(liftedFocus.bottom, lessThan(liftedFab.top));

      // Replacing with a taller multi-line toast lifts + further so it still clears it.
      toast(
        tester.element(plus),
        'Recurring task completed — next occurrence scheduled for Monday morning in Work',
        action: 'Undo',
      );
      await settle(tester);
      final tallCard = tester.getRect(card);
      expect(tallCard.height, greaterThan(shortCard.height));
      final higherFab = tester.getRect(plus);
      expect(higherFab.bottom, lessThan(tallCard.top));
      expect(higherFab.top, lessThan(liftedFab.top));

      // + stays usable while the toast is shown.
      await tester.tap(plus);
      await settle(tester);
      final compose = find.text('e.g. Call the dentist tomorrow 9am p2 #Home');
      expect(compose, findsOneWidget);
      Navigator.of(tester.element(compose)).pop();
      await settle(tester);

      // Closing the toast returns + and the focus bar to their resting positions.
      await tester.tap(find.byKey(const ValueKey('toast-close')));
      await settle(tester);
      expect(card, findsNothing);
      expect(
        tester.getRect(plus).top,
        moreOrLessEquals(restingFab.top, epsilon: 1),
      );
      expect(
        tester.getRect(focusBar).top,
        moreOrLessEquals(restingFocus.top, epsilon: 1),
      );
      store.focus.stop();
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('it is announced and goes once its time is up (TO-1, N-27)', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    tester.takeAnnouncements();
    toast(tester.element(find.byType(Sidebar)), 'Archived');
    await settle(tester);
    expect(card, findsOneWidget);
    expect(
      [for (final a in tester.takeAnnouncements()) a.message],
      ['Archived'],
    );
    await tester.pump(Duration(seconds: store.prefs.toastSeconds));
    await settle(tester);
    expect(card, findsNothing);
  });

  testWidgets(
    'with reduce motion on it still stays its full time (N-26, TO-1)',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final store = await pumpApp(tester);
      toast(tester.element(find.byType(Sidebar)), 'Archived');
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(card, findsOneWidget);
      await tester.pump(Duration(seconds: store.prefs.toastSeconds));
      await settle(tester);
      expect(card, findsNothing);
    },
  );
}
