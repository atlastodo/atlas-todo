// OB-1…3: the setup wizard.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

Future<void> next(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('onboarding-next')));
  await settle(tester);
}

void main() {
  testWidgets(
    'a first run opens the wizard; its choices apply; the first task is added',
    (tester) async {
      final store = await pumpApp(tester, firstRun: true);
      await settle(tester);
      expect(find.text('Welcome to Atlas Todo'), findsOneWidget);
      await next(tester);
      // Signed out: the account choices, then this device only.
      expect(find.text('Keep your tasks in sync?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-local')));
      await settle(tester);
      expect(find.text('Make it yours'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('onboarding-theme')),
          matching: find.text('Dark'),
        ),
      );
      await tester.tap(
        find
            .byKey(const ValueKey('onboarding-accent-rose'))
            .hitTestable()
            .first,
        warnIfMissed: false,
      );
      await settle(tester);
      expect(store.prefs.themeMode, ThemeMode.dark);
      await next(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('onboarding-home')),
          matching: find.text('Inbox'),
        ),
      );
      await settle(tester);
      expect(store.prefs.defaultView, 'inbox');
      await next(tester);
      await tester.tap(
        find.byKey(const ValueKey('onboarding-feature-countdowns')),
      );
      await settle(tester);
      expect(store.prefs.countdownsEnabled, isFalse);
      await next(tester);
      expect(find.text('You’re all set!'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('onboarding-first-task')),
        'Plan the week',
      );
      await next(tester);
      expect(find.byKey(const ValueKey('onboarding')), findsNothing);
      expect(store.prefs.onboardingCompleted, isTrue);
      expect(store.tasks.map((t) => t.title), contains('Plan the week'));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('Skip setup closes it for good; Settings runs it again', (
    tester,
  ) async {
    final store = await pumpApp(tester, firstRun: true);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await settle(tester);
    expect(find.byKey(const ValueKey('onboarding')), findsNothing);
    expect(store.prefs.onboardingCompleted, isTrue);

    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'About'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('replay-onboarding')));
    await tester.tap(find.byKey(const ValueKey('replay-onboarding')));
    await settle(tester);
    expect(find.text('Welcome to Atlas Todo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('on phones the wizard fills the screen', (tester) async {
    await pumpApp(tester, size: phone, firstRun: true);
    await settle(tester);
    expect(find.byKey(const ValueKey('onboarding')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('onboarding'))).width,
      greaterThan(380),
    );
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'OB-4: a 320-point phone with double-size text overflows on no step, and the keyboard leaves the buttons in view',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, size: const Size(320, 640), firstRun: true);
      await settle(tester);
      await next(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('onboarding-local')),
      );
      await tester.tap(find.byKey(const ValueKey('onboarding-local')));
      await settle(tester);
      for (var i = 0; i < 3; i++) {
        await next(tester);
      }
      expect(
        find.byKey(const ValueKey('onboarding-first-task')),
        findsOneWidget,
      );
      expect(find.textContaining('Indigo accent'), findsOneWidget);

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await settle(tester);
      expect(
        tester.getBottomLeft(find.byKey(const ValueKey('onboarding-next'))).dy,
        lessThanOrEqualTo(640 - 300),
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
