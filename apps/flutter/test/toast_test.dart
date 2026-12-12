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

  testWidgets('on phones it spans the width, in front of the + button (TO-1)', (
    tester,
  ) async {
    await pumpApp(tester, size: phone);
    final plus = find.byKey(const ValueKey('fab-add'));
    toast(tester.element(plus), 'Deleted 2 tasks');
    await settle(tester);
    final box = tester.getRect(card);
    expect(box.width, phone.width - 32);
    final fab = tester.getRect(plus);
    expect(box.contains(fab.center), isTrue);
    // In front: what is hit there is the toast, not the + button.
    final top = tester
        .hitTestOnBinding(fab.center)
        .path
        .map((e) => e.target)
        .whereType<RenderObject>()
        .first;
    expect(_isUnder(top, tester.renderObject(card)), isTrue);
  });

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

bool _isUnder(RenderObject t, RenderObject ancestor) {
  for (RenderObject? r = t; r != null; r = r.parent) {
    if (r == ancestor) return true;
  }
  return false;
}
