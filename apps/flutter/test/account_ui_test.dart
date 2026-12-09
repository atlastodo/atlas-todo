// Settings → Account & sync (spec/sync.md SY-A-*): the form's checks, switching to sign-up, the
// recovery phrase dialog, and the sidebar's status line.

import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

Future<void> openAccount(WidgetTester tester) async {
  await openSidebar(tester, 'Settings');
  expect(find.text('Account & sync'), findsOneWidget);
}

void main() {
  testWidgets(
    'SY-A-1/2: the form asks for what is missing before calling the server',
    (tester) async {
      await pumpApp(tester);
      await openAccount(tester);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Server'),
        'http://localhost:1',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await settle(tester);
      expect(find.text('Enter your email address.'), findsOneWidget);

      await tester.tap(find.text('Create an account'));
      await settle(tester);
      expect(find.widgetWithText(TextField, 'Name (optional)'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'me@example.test',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'short',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await settle(tester);
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
    },
  );

  testWidgets(
    'SY-A-6: forgot password asks for the phrase and a new password',
    (tester) async {
      await pumpApp(tester);
      await openAccount(tester);
      await tester.tap(find.text('Forgot password?'));
      await settle(tester);
      expect(find.text('Recover your account'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'New password'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Server'),
        'http://localhost:1',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'me@example.test',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Recovery phrase'),
        'too few words',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Recover'));
      await settle(tester);
      expect(find.text('Enter your recovery phrase.'), findsOneWidget);
      await tester.tap(find.text('I have an account'));
      await settle(tester);
      expect(find.widgetWithText(TextField, 'Recovery phrase'), findsNothing);
    },
  );

  testWidgets('SY-A-4: signed out, the sidebar says the data is local', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(
      find.descendant(
        of: find.byType(SyncStatusLine),
        matching: find.text('Local · saved on this device'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'SY-A-1: the recovery phrase is shown once, numbered, until confirmed',
    (tester) async {
      await pumpApp(tester);
      final ctx = tester.element(find.byType(Sidebar));
      final account = AccountScope.maybeOf(ctx)!;
      account.recoveryPhrase = List.generate(24, (i) => 'word$i').join(' ');
      showRecoveryPhrase(ctx, account);
      await settle(tester);
      expect(find.text('Your recovery phrase'), findsOneWidget);
      expect(find.textContaining('word23'), findsOneWidget);
      await tester.tap(find.text('I’ve written it down'));
      await settle(tester);
      expect(find.text('Your recovery phrase'), findsNothing);
      expect(account.recoveryPhrase, isNull);
    },
  );

  test('describes errors in words', () {
    expect(describeAccountError(Exception('x')), contains('x'));
    expect(suggestedServer(), isA<String>());
  });
}
