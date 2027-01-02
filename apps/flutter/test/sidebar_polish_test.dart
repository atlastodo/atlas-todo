// N-1b (the title goes home), SY-U-1…2 (the sync badge and details), SY-A-13 (autofill),
// SE-7b (a new install is empty) and OB-2 (signing in to an existing account ends the wizard).

import 'dart:io';
import 'dart:typed_data';

import 'package:atlas/ui/widgets/common.dart' show Dot;
import 'package:atlas/core/quick_add.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas_client/account.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app.dart';

AccountSession fakeSession() => AccountSession(
  server: 'https://atlas.example.com',
  userId: 'u1',
  email: 'me@example.com',
  displayName: '',
  deviceId: 'd1',
  accessToken: 'a',
  refreshToken: 'r',
  dek: Uint8List(32),
  privateKey: Uint8List(32),
  publicKey: null,
);

void main() {
  Nav nav(WidgetTester tester) => Nav.of(tester.element(find.byType(Sidebar)));

  testWidgets('the app title goes to the start view (N-1b)', (tester) async {
    await pumpApp(tester);
    nav(tester).go(const Destination(DestKind.inbox));
    await settle(tester);
    expect(nav(tester).current.kind, DestKind.inbox);
    await tester.tap(find.byKey(const ValueKey('app-home')));
    await settle(tester);
    expect(nav(tester).current.kind, DestKind.today);
  });

  testWidgets(
    'signed out: a "Local" badge whose details lead to an account (SY-U-1, SY-U-2)',
    (tester) async {
      await pumpApp(tester);
      final badge = find.byKey(const ValueKey('sync-badge'));
      expect(
        find.descendant(of: badge, matching: find.text('Local')),
        findsOneWidget,
      );
      await tester.tap(badge);
      await settle(tester);
      expect(find.byKey(const ValueKey('sync-details')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sync-get-account')));
      await settle(tester);
      expect(find.byKey(const ValueKey('sync-details')), findsNothing);
      expect(nav(tester).current.kind, DestKind.settings);
    },
  );

  testWidgets('the dot sits under the menu icons in the sidebar (SY-U-1)', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1400, 900));
    final dot = tester.getCenter(
      find.descendant(
        of: find.byKey(const ValueKey('sync-badge')),
        matching: find.byType(Dot),
      ),
    );
    final icon = tester.getCenter(find.byIcon(Icons.settings_outlined));
    expect(dot.dx, moreOrLessEquals(icon.dx, epsilon: 0.5));
  });

  testWidgets('SY-U-1, HV-3: the highlight hugs the dot and the word evenly', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1400, 900));
    final badge = find.byKey(const ValueKey('sync-badge'));
    final box = tester.getRect(
      find.descendant(of: badge, matching: find.byType(DecoratedBox)).first,
    );
    final dot = tester.getRect(
      find.descendant(of: badge, matching: find.byType(Dot)),
    );
    final word = tester.getRect(
      find.descendant(of: badge, matching: find.text('Local')),
    );
    expect(
      dot.left - box.left,
      moreOrLessEquals(box.right - word.right, epsilon: 1),
    );
    final label = tester.getRect(find.text('Settings').last);
    expect(word.left, moreOrLessEquals(label.left, epsilon: 0.5));
  });

  testWidgets('signed in: account, server and waiting changes (SY-U-2)', (
    tester,
  ) async {
    await pumpApp(tester);
    final account = AccountScope.maybeOf(tester.element(find.byType(Sidebar)))!;
    account.server = 'https://atlas.example.com';
    account.session = fakeSession();
    account.notifyListeners();
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('sync-badge')));
    await settle(tester);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.text('https://atlas.example.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('sync-now')), findsOneWidget);
  });

  testWidgets(
    'the sign-in form is one autofill group, saved after sign-in (SY-A-13)',
    (tester) async {
      await pumpApp(tester);
      nav(tester).go(const Destination(DestKind.settings));
      await settle(tester);
      final email = find.widgetWithText(TextField, 'Email');
      await tester.scrollUntilVisible(
        email,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      final field = tester.widget<TextField>(email);
      expect(field.autofillHints, contains(AutofillHints.username));
      final password = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Password'),
      );
      expect(password.autofillHints, isNotEmpty);
      expect(
        find.ancestor(of: email, matching: find.byType(AutofillGroup)),
        findsOneWidget,
      );
      // The server address is not part of the saved login.
      final server = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Server'),
      );
      expect(server.autofillHints, isNull);
      // Read-only, not disabled, while busy: a disabled field drops the browser's form.
      final src = File('lib/ui/screens/account.dart').readAsStringSync();
      expect(src, contains('TextInput.finishAutofillContext()'));
    },
  );

  test('only a debug build offers the demo data (SE-7b)', () {
    final src = File('lib/ui/screens/settings.dart').readAsStringSync();
    final row = src.indexOf("tr('Demo data')");
    expect(row, isNot(-1));
    expect(src.lastIndexOf('if (kDebugMode)', row), greaterThan(row - 200));
  });

  test('a new install starts empty (SE-7b)', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(
      QuickAddLexicons.fromJson(
        File('assets/quick_add_lexicons.json').readAsStringSync(),
      ),
    );
    await store.load();
    expect(store.firstRun, isTrue);
    expect(store.tasks, isEmpty);
    expect(store.projects, isEmpty);
    expect(store.habits, isEmpty);
  });

  testWidgets(
    'signing in to an existing account from the wizard closes it (OB-2)',
    (tester) async {
      final store = await pumpApp(tester, firstRun: true, empty: true);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('onboarding-signin')));
      await settle(tester);
      final account = AccountScope.maybeOf(
        tester.element(find.byType(Sidebar)),
      )!;
      account.joinedExisting = true;
      account.session = fakeSession();
      account.notifyListeners();
      await settle(tester);
      expect(find.text('Make it yours'), findsNothing);
      expect(find.byKey(const ValueKey('onboarding-next')), findsNothing);
      expect(store.prefs.onboardingCompleted, isTrue);
    },
  );

  testWidgets('the app title shows the hover highlight (N-1b)', (tester) async {
    await pumpApp(tester);
    final home = find.byKey(const ValueKey('app-home'));
    Color? fill() {
      final box = tester.widget<Container>(
        find.descendant(of: home, matching: find.byType(Container)).first,
      );
      return (box.decoration as BoxDecoration?)?.color;
    }

    expect(fill(), isNull);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(home));
    await tester.pump();
    expect(fill(), isNotNull);
    await mouse.removePointer();
  });

  testWidgets('the app title lines up with the sidebar items (N-1b)', (
    tester,
  ) async {
    await pumpApp(tester);
    Rect at(Finder f) =>
        tester.getRect(find.descendant(of: find.byType(Sidebar), matching: f));
    final inbox = find.ancestor(
      of: find.text('Inbox'),
      matching: find.byType(Row),
    );
    final itemIcon = at(
      find.descendant(of: inbox.first, matching: find.byType(Icon)),
    );
    final globe = at(find.byType(BrandGlobe));
    expect(globe.left, itemIcon.left);
    expect(globe.width, itemIcon.width);
    expect(at(find.text('Atlas Todo')).left, at(find.text('Inbox')).left);
  });

  testWidgets(
    'My projects and the saved filters come before Projects, Calendar… (N-1)',
    (tester) async {
      final store = await pumpApp(tester);
      double y(String text) => tester
          .getTopLeft(
            find.descendant(
              of: find.byType(Sidebar),
              matching: find.text(text),
            ),
          )
          .dy;
      final project = store.activeProjects.first.name;
      expect(y('Inbox'), lessThan(y('MY PROJECTS')));
      expect(y('MY PROJECTS'), lessThan(y(project)));
      if (store.sidebarFilters.isNotEmpty) {
        final filter = store.sidebarFilters.first.name;
        expect(y(project), lessThan(y(filter)));
        expect(y(filter), lessThan(y('Projects')));
      } else {
        expect(y(project), lessThan(y('Projects')));
      }
      expect(y('Projects'), lessThan(y('Calendar')));
    },
  );
}
