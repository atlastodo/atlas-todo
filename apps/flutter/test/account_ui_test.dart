// Settings → Account & sync (spec/sync.md SY-A-*): the form's checks, switching to sign-up, the
// recovery phrase dialog, and the sidebar's status line.

import 'dart:convert';
import 'dart:typed_data';

import 'package:atlas/core/attachments.dart';
import 'package:atlas/data/blob_cache.dart';
import 'package:atlas/sync/todo_sync.dart';
import 'package:atlas/ui/widgets/sync_badge.dart';
import 'package:atlas_client/account.dart' show AccountScheduledForDeletion;
import 'package:atlas_client/api.dart' show ApiError, ServerIncompatibility;
import 'package:atlas_client/crypto/keys.dart' show generateKey;
import 'package:atlas_client/crypto/password.dart' show UnsupportedKdf;
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/wire.dart' show Keyring;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:atlas/sync/account_controller.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/screens/account_security.dart';
import 'package:atlas/ui/theme.dart';
import 'package:atlas/ui/widgets/common.dart' show PageHeader;
import 'package:atlas/ui/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sidebar_polish_test.dart' show fakeSession;
import 'support/app.dart';
import 'sync_engine_test.dart' show FakeApi, FakeServer;

/// A server answering [discovery] at `/discovery`, and [login] (status, body) at `/auth/login`
/// and `/auth/account/cancel-deletion`; every request is kept in [seen].
http.Client fakeHttp(
  List<http.Request> seen, {
  Map<String, Object?>? discovery,
  (int, Map<String, Object?>)? login,
}) => MockClient((r) async {
  seen.add(r);
  http.Response json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
  return switch (r.url.path) {
    '/discovery' =>
      discovery == null
          ? http.Response('<html></html>', 404)
          : json(200, discovery),
    '/auth/salt' => json(200, {
      'salt': '00112233445566778899aabbccddeeff',
      'is_e2ee': true,
      'kdf_version': 2,
      'kdf_params': {'iterations': 3, 'memory_kib': 65536, 'parallelism': 1},
    }),
    '/auth/login' || '/auth/account/cancel-deletion' => json(
      login?.$1 ?? 403,
      login?.$2 ??
          {'error': 'invalid credentials', 'code': 'invalid_credentials'},
    ),
    _ => json(404, {'error': 'not found'}),
  };
});

Map<String, Object?> discoveryOf({
  int protocol = 7,
  List<String> apps = const ['todo'],
}) => {
  'service': 'atlas-server',
  'version': '0.2.0',
  'protocol_version': protocol,
  'min_protocol_version': 7,
  'capabilities': <String>[],
  'apps': [
    for (final a in apps) {'id': a, 'name': a, 'version': 1},
  ],
};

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
      // SY-A-1b: an invite code for a server with sign-up closed.
      expect(find.widgetWithText(TextField, 'Invite code'), findsOneWidget);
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

  for (final remove in [true, false]) {
    testWidgets(
      'SY-A-4: signing out ${remove ? 'removes' : 'keeps'} the data on this device',
      (tester) async {
        final store = await pumpApp(tester);
        final account = AccountScope.maybeOf(
          tester.element(find.byType(Sidebar)),
        )!;
        account.session = fakeSession();
        account.notifyListeners();
        await settle(tester);
        final before = store.tasks.length;
        expect(before, greaterThan(0));
        final t = store.tasks.first;
        store.addComment(t, 'A private note');
        store.addAttachment(
          Attachment(
            id: 'att1',
            taskId: t.id,
            blobSha: 'a' * 64,
            blobSize: 3,
            meta: const {'name': 'scan.pdf'},
            createdAt: store.now,
          ),
        );
        final cache = store.attachmentService!.cache as MemoryBlobCache;
        await cache.put('a' * 64, Uint8List.fromList([1, 2, 3]));
        await openAccount(tester);
        await tester.ensureVisible(
          find.widgetWithText(OutlinedButton, 'Sign out'),
        );
        await tester.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
        await settle(tester);
        final box = find.byKey(const ValueKey('sign-out-remove'));
        expect(tester.widget<CheckboxListTile>(box).value, isTrue);
        if (!remove) {
          await tester.tap(box);
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('sign-out-go')));
        // Signing out forgets the synced state on disk: real I/O, outside the fake clock.
        for (
          var i = 0;
          i < 40 && (account.signedIn || remove && store.tasks.isNotEmpty);
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await settle(tester);
        expect(account.signedIn, isFalse);
        expect(store.tasks.length, remove ? 0 : before);
        expect(store.comments, remove ? isEmpty : isNotEmpty);
        expect(store.attachments, remove ? isEmpty : isNotEmpty);
        expect(cache.blobs, remove ? isEmpty : isNotEmpty);
        if (remove) {
          store.undo();
          expect(store.tasks, isEmpty, reason: 'undo cannot bring it back');
          expect(store.comments, isEmpty);
        }
      },
    );
  }

  testWidgets(
    'SY-A-4: signing out with changes the server lacks says so, and that removing loses them',
    (tester) async {
      final store = await pumpApp(tester);
      final account = AccountScope.maybeOf(
        tester.element(find.byType(Sidebar)),
      )!;
      account
        ..session = fakeSession()
        ..engine = SyncEngine(
          host: TodoSyncHost(store),
          api: FakeApi(FakeServer()),
          keyring: Keyring(dek: generateKey()),
          state: SyncState(userId: 'u1', node: 'd1'),
        );
      account.notifyListeners();
      await settle(tester);
      await openAccount(tester);
      await tester.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Sign out'),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
      await settle(tester);
      expect(
        find.textContaining('have not reached the server yet'),
        findsOneWidget,
      );
      expect(find.textContaining('they are lost'), findsOneWidget);
      expect(find.textContaining('They stay in your account'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Sign out anyway'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('sign-out-remove')));
      await tester.pump();
      expect(find.textContaining('on this device only'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign out'), findsOneWidget);
    },
  );

  Future<void> signInWith(
    WidgetTester tester,
    http.Client client, {
    required bool Function() until,
    Finder? button,
  }) async {
    await tester.runAsync(
      () => http.runWithClient(() async {
        await tester.tap(
          button ?? find.widgetWithText(FilledButton, 'Sign in'),
        );
        for (var i = 0; i < 400 && !until(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }, () => client),
    );
    await settle(tester);
  }

  Future<void> fillSignIn(WidgetTester tester) async {
    await pumpApp(tester);
    await openAccount(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Server'),
      'https://atlas.example.test',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      'me@example.test',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'correct horse battery staple',
    );
  }

  testWidgets(
    'SY-A-16: an http server off this device is refused until allowed; then the sign-in goes out',
    (tester) async {
      await fillSignIn(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Server'),
        // A name, not the loopback address it starts like.
        'http://127.0.0.1.example.test',
      );
      final seen = <http.Request>[];
      final client = fakeHttp(seen, discovery: discoveryOf());
      await signInWith(tester, client, until: () => true);
      expect(seen, isEmpty, reason: 'nothing is sent over http');
      expect(
        find.text(
          'This server address uses http://, so your sign-in and keys would cross the network unencrypted. Use its https:// address.',
        ),
        findsOneWidget,
      );

      await signInWith(
        tester,
        client,
        button: find.byKey(const ValueKey('allow-insecure')),
        until: () => seen.any((r) => r.url.path == '/auth/login'),
      );
      expect(seen.any((r) => r.url.path == '/auth/login'), isTrue);
      expect(find.byKey(const ValueKey('allow-insecure')), findsNothing);
    },
  );

  testWidgets('SY-A-16: http to this device needs no permission', (
    tester,
  ) async {
    await fillSignIn(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Server'),
      'http://localhost:8787',
    );
    final seen = <http.Request>[];
    await signInWith(
      tester,
      fakeHttp(seen, discovery: discoveryOf()),
      until: () => seen.any((r) => r.url.path == '/auth/login'),
    );
    expect(seen.any((r) => r.url.path == '/auth/login'), isTrue);
  });

  testWidgets(
    'SY-A-12b: an account scheduled for deletion says so and can be restored',
    (tester) async {
      await fillSignIn(tester);
      final seen = <http.Request>[];
      final client = fakeHttp(
        seen,
        discovery: discoveryOf(),
        login: (
          403,
          {'error': 'account_scheduled_deletion', 'days_remaining': 12},
        ),
      );
      await signInWith(
        tester,
        client,
        until: () => seen.any((r) => r.url.path == '/auth/login'),
      );
      expect(
        find.text(
          'This account is scheduled to be permanently deleted in 12 days.',
        ),
        findsOneWidget,
      );

      await signInWith(
        tester,
        client,
        button: find.byKey(const ValueKey('restore-account')),
        until: () =>
            seen.any((r) => r.url.path == '/auth/account/cancel-deletion'),
      );
      final cancel = seen.lastWhere(
        (r) => r.url.path == '/auth/account/cancel-deletion',
      );
      expect((jsonDecode(cancel.body) as Map)['email'], 'me@example.test');
    },
  );

  for (final (name, d, says) in [
    ('older', discoveryOf(protocol: 6), 'older Atlas than this app needs'),
    (
      'without todo',
      discoveryOf(apps: ['journal']),
      'does not offer Atlas Todo',
    ),
  ]) {
    testWidgets('SY-A-14: a server $name is refused before signing in', (
      tester,
    ) async {
      await fillSignIn(tester);
      final seen = <http.Request>[];
      await signInWith(
        tester,
        fakeHttp(seen, discovery: d),
        until: () => seen.any((r) => r.url.path == '/discovery'),
      );
      expect(find.textContaining(says), findsOneWidget);
      expect(seen.any((r) => r.url.path == '/auth/salt'), isFalse);
    });
  }

  testWidgets('SY-A-14: a server without /discovery still signs in', (
    tester,
  ) async {
    await fillSignIn(tester);
    final seen = <http.Request>[];
    await signInWith(
      tester,
      fakeHttp(seen),
      until: () => seen.any((r) => r.url.path == '/auth/login'),
    );
    expect(find.text('Wrong email or password.'), findsOneWidget);
  });

  testWidgets('SY-A-4: signed out, the sidebar says the data is local', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(
      find.descendant(of: find.byType(SyncBadge), matching: find.text('Local')),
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
    // N-24: what has no words of its own is never shown raw.
    const fallback = 'Something went wrong. Please try again.';
    expect(describeAccountError(Exception('x')), fallback);
    expect(describeAccountError(ApiError(500, 'internal_error')), fallback);
    expect(
      describeAccountError(const UnsupportedKdf('version 1')),
      contains('older password scheme'),
    );
    // SY-A-1b: the server's refusals of a sign-up or sign-in.
    expect(
      describeAccountError(ApiError(403, 'signup_disabled')),
      'This server does not allow new sign-ups.',
    );
    expect(
      describeAccountError(ApiError(403, 'invite_invalid')),
      'That invite is no longer valid.',
    );
    expect(
      describeAccountError(ApiError(403, 'account_disabled')),
      'This account has been disabled.',
    );
    expect(
      describeAccountError(ApiError(403, 'forbidden')),
      'Wrong email or password.',
    );
    expect(suggestedServer(), isA<String>());
    expect(
      describeAccountError(const AccountScheduledForDeletion(1)),
      'This account is scheduled to be permanently deleted in 1 day.',
    );
    expect(
      describeAccountError(
        const ServerIncompatible(ServerIncompatibility.tooOld),
      ),
      contains('older Atlas'),
    );
  });

  testWidgets(
    'SY-A-4b: a session the server just ended opens Sign in again, email filled in; closed, the banner offers it',
    (tester) async {
      await pumpApp(tester);
      final account = AccountScope.maybeOf(
        tester.element(find.byType(PageHeader).first),
      )!;
      account
        ..signedOutByServer = true
        ..offerSignIn = true
        ..signedOutEmail = 'me@example.test';
      await tester.runAsync(() => account.setServer(account.server));
      await settle(tester);
      await settle(tester);
      final dialog = find.byKey(const ValueKey('sign-in-again'));
      expect(dialog, findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('me@example.test')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('replaces what is on this device'),
        ),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.byTooltip('Close')),
      );
      await settle(tester);
      expect(dialog, findsNothing);
      expect(find.text('You were signed out'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('signed-out-sign-in')));
      await settle(tester);
      expect(dialog, findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'SY-A-4b: on phones Sign in again opens as a bottom sheet without a duplicate sign-in heading',
    (tester) async {
      await pumpApp(tester, size: phone);
      final account = AccountScope.maybeOf(
        tester.element(find.byType(PageHeader).first),
      )!;
      account
        ..signedOutByServer = true
        ..offerSignIn = true
        ..signedOutEmail = 'me@example.test';
      await tester.runAsync(() => account.setServer(account.server));
      await settle(tester);
      await settle(tester);

      final sheet = find.byKey(const ValueKey('sign-in-again'));
      expect(sheet, findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byKey(const ValueKey('sheet-drag-handle')), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('me@example.test')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.textContaining('replaces what is on this device'),
        ),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: sheet, matching: find.byTooltip('Close')),
      );
      await settle(tester);
      expect(sheet, findsNothing);
      expect(find.text('You were signed out'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  for (final (name, size) in [
    ('phone', phone),
    ('desktop', const Size(1440, 900)),
  ]) {
    testWidgets(
      'SY-A-4b: signed in again, only Sign in again closes, however often the account changes ($name)',
      (tester) async {
        await pumpApp(tester, size: size);
        final account = AccountScope.maybeOf(
          tester.element(find.byType(PageHeader).first),
        )!;
        account
          ..signedOutByServer = true
          ..offerSignIn = true
          ..signedOutEmail = 'me@example.test';
        await tester.runAsync(() => account.setServer(account.server));
        await settle(tester);
        await settle(tester);
        final form = find.byKey(const ValueKey('sign-in-again'));
        expect(form, findsOneWidget);

        account
          ..signedOutByServer = false
          ..session = fakeSession();
        // The sign-in, then the first sync round, while the form is still closing.
        for (var i = 0; i < 4; i++) {
          account.confirmRecoveryPhrase();
          await tester.pump(const Duration(milliseconds: 20));
        }
        await settle(tester);
        expect(form, findsNothing);
        expect(find.byType(PageHeader), findsOneWidget);
        await tester.pump(const Duration(seconds: 15));
      },
    );
  }

  testWidgets(
    'SY-A-10: Sign out other devices button reads “Sign out others”',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final account = _TwoDevicesAccount(store)..session = fakeSession();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme('indigo', false),
          home: Scaffold(
            body: AccountScope(
              account: account,
              child: const SingleChildScrollView(child: DevicesSection()),
            ),
          ),
        ),
      );
      await settle(tester);
      final revokeOthers = find.byKey(const ValueKey('revoke-others'));
      expect(revokeOthers, findsOneWidget);
      expect(
        find.descendant(
          of: revokeOthers,
          matching: find.text('Sign out others'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: revokeOthers, matching: find.text('Sign out')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'SY-A-10, SY-PK-3, SY-T-1: devices, passkeys and API tokens load after signing in on Settings → Account',
    (tester) async {
      await pumpApp(tester);
      await openAccount(tester);
      final account = AccountScope.maybeOf(
        tester.element(find.byType(Sidebar)),
      )!;
      final cards = [
        find.byKey(const ValueKey('devices')),
        find.byKey(const ValueKey('passkeys')),
        find.byKey(const ValueKey('api-tokens')),
      ];
      for (final card in cards) {
        expect(card, findsNothing);
      }

      // Sign in while already on Settings → Account: each section loads on its own.
      account.session = fakeSession();
      account.notifyListeners();
      await settle(tester);
      for (final card in cards) {
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
      }

      // Sign out clears them, and signing in again loads them again.
      account.session = null;
      account.notifyListeners();
      await settle(tester);
      for (final card in cards) {
        expect(card, findsNothing);
      }

      account.session = fakeSession();
      account.notifyListeners();
      await settle(tester);
      for (final card in cards) {
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
      }
    },
  );
}

class _TwoDevicesAccount extends AccountController {
  _TwoDevicesAccount(super.store);

  @override
  Future<List<Map>> listSessions() async => [
    {'device_id': 'd1', 'device_name': 'Laptop', 'current': true},
    {'device_id': 'd2', 'device_name': 'Phone', 'current': false},
  ];
}
