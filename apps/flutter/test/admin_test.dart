// AD-1…4: the admin panel, on a stand-in for the server's /admin/* routes.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/screens/account.dart';
import 'package:atlas/ui/screens/admin.dart';
import 'package:atlas/ui/theme.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas_client/api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

const day = Duration.millisecondsPerDay;

/// What the server holds, and the calls it got.
class FakeAdmin {
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final now = DateTime.now().millisecondsSinceEpoch;
  late final reports = <Map<String, Object?>>[
    {
      'id': 'r1',
      'kind': 'crash',
      'message': 'Null check failed',
      'platform': 'android',
      'app_version': '0.4.0',
      'user_email': 'ann@example.org',
      'occurred_at_ms': now - day,
      'resolved_at_ms': null,
    },
  ];
  late final users = <Map<String, Object?>>[
    {
      'id': 'u1',
      'email': 'ann@example.org',
      'display_name': 'Ann',
      'is_admin': true,
      'disabled': false,
      'deletion_scheduled': false,
      'managed_by_env': true,
      'created_at_ms': now - 30 * day,
      'last_login_at_ms': now - day,
    },
    {
      'id': 'u2',
      'email': 'bob@example.org',
      'display_name': '',
      'is_admin': false,
      'disabled': false,
      'deletion_scheduled': false,
      'managed_by_env': false,
      'created_at_ms': now - 2 * day,
      'last_login_at_ms': null,
    },
  ];
  var settings = <String, Object?>{
    'signup_enabled': true,
    'activity_retention_days': 0,
  };
  late final invites = <Map<String, Object?>>[
    {
      'id': 'i-used',
      'created_at_ms': now - 3 * day,
      'expires_at_ms': now + 4 * day,
      'used_at_ms': now - day,
    },
  ];

  Future<Object?> call(String method, String path, [Object? body]) async {
    calls.add('$method $path');
    bodies['$method $path'] = body;
    final p = path.split('?').first;
    return switch ((method, p)) {
      ('GET', '/admin/reports') => [
        for (final r in reports)
          if (!path.contains('resolved=false') || r['resolved_at_ms'] == null)
            r,
      ],
      ('GET', '/admin/reports/r1') => {
        ...reports.first,
        'stack': 'at main.dart:1',
        'breadcrumbs': [],
        'diagnostics': {},
      },
      ('PATCH', '/admin/reports/r1') => reports.first['resolved_at_ms'] = now,
      ('GET', '/admin/users') => [
        for (final u in users)
          if (!path.contains('search=bob') || u['email'] == 'bob@example.org')
            u,
      ],
      ('PATCH', '/admin/users/u2') =>
        users[1]..addAll(Map<String, Object?>.from(body! as Map)),
      ('PATCH', '/admin/users/u1') => throw ApiError(409, 'last_admin'),
      ('GET', '/admin/settings') => settings,
      ('PATCH', '/admin/settings') => settings = {
        ...settings,
        ...Map<String, Object?>.from(body! as Map),
      },
      ('GET', '/admin/invites') => invites,
      ('POST', '/admin/invites') => () {
        final i = {
          'id': 'i-new',
          'code': 'abc123',
          'created_at_ms': now,
          'expires_at_ms': now + 7 * day,
        };
        invites.insert(0, {...i, 'code': null});
        return i;
      }(),
      ('DELETE', '/admin/invites/i-new') => invites.removeAt(0),
      ('GET', '/admin/audit') => [
        {
          'id': 1,
          'actor_email': null,
          'action': 'user.promote',
          'target_email': 'ann@example.org',
          'created_at_ms': now - day,
        },
      ],
      _ => throw ApiError(404, 'not_found'),
    };
  }
}

Future<FakeAdmin> pumpPanel(WidgetTester tester) async {
  tester.view.physicalSize = desktop;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = FakeAdmin();
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme('indigo', false),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminPanel(
            request: fake.call,
            server: 'https://todo.example/',
          ),
        ),
      ),
    ),
  );
  await settle(tester);
  return fake;
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).first);
  await settle(tester);
}

void main() {
  testWidgets(
    'AD-1: Admin is in Settings only for an account the server marks as one',
    (tester) async {
      await pumpApp(tester, empty: true);
      final ctx = tester.element(find.byType(PageHeader).first);
      Nav.of(ctx).go(const Destination(DestKind.settings, 'admin'));
      await settle(tester);
      expect(find.text('Admin'), findsNothing);
      expect(
        find.text('Account & sync'),
        findsWidgets,
        reason: 'Account instead',
      );

      AccountScope.maybeOf(tester.element(find.byType(PageHeader).first))!
        ..isAdmin = true
        ..notifyListeners();
      await settle(tester);
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Error reports'), findsWidgets);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('AD-2: error reports list, open, and resolve', (tester) async {
    final fake = await pumpPanel(tester);
    expect(fake.calls, contains('GET /admin/reports?resolved=false&limit=100'));
    expect(find.text('Null check failed'), findsOneWidget);
    expect(
      find.textContaining('crash · android 0.4.0 · ann@example.org'),
      findsOneWidget,
    );

    await tester.tap(find.text('Null check failed'));
    await settle(tester);
    expect(find.text('at main.dart:1'), findsOneWidget);
    await tester.tap(find.text('Mark resolved'));
    await settle(tester);
    expect(fake.bodies['PATCH /admin/reports/r1'], {'resolved': true});
    expect(
      find.text('No reports'),
      findsOneWidget,
      reason: 'it left Unresolved',
    );
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'AD-3: users show their badges; actions are confirmed; refusals say so',
    (tester) async {
      final fake = await pumpPanel(tester);
      await tab(tester, 'Users');
      expect(find.text('ann@example.org'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      expect(
        find.text(
          'Admin rights for this account are set in the server configuration, so they cannot be changed here.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Last sign-in Never'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('admin-user-u2')));
      await settle(tester);
      await tester.tap(find.text('Make admin'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Make admin'));
      await settle(tester);
      expect(fake.bodies['PATCH /admin/users/u2'], {'is_admin': true});
      expect(find.text('The account is now an admin'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('admin-user-u1')));
      await settle(tester);
      expect(
        find.text('Remove admin'),
        findsNothing,
        reason: 'set by the server config',
      );
      await tester.tap(find.text('Disable account'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Disable account'));
      await settle(tester);
      expect(find.text('The change was refused'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'bob');
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(fake.calls.last, 'GET /admin/users?limit=100&search=bob');
      expect(find.text('ann@example.org'), findsNothing);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'AD-4: signups, activity limit, invites with their link, and the audit log',
    (tester) async {
      final fake = await pumpPanel(tester);
      await tab(tester, 'Instance');
      expect(
        find.text('No pending invites'),
        findsOneWidget,
        reason: 'the used one is not',
      );
      expect(find.text('Made admin'), findsOneWidget);
      expect(find.textContaining('System → ann@example.org'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(fake.settings['signup_enabled'], false);

      await tester.tap(find.byKey(const ValueKey('admin-retention')));
      await settle(tester);
      await tester.tap(find.text('90 days').last);
      await settle(tester);
      expect(fake.settings['activity_retention_days'], 90);

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      await tester.tap(find.text('New invite'));
      await settle(tester);
      expect(fake.bodies['POST /admin/invites'], {'days_valid': 7});
      expect(
        find.text('https://todo.example/signup?invite=abc123'),
        findsOneWidget,
      );
      await tester.tap(find.text('Copy link'));
      await settle(tester);
      expect(copied, 'https://todo.example/signup?invite=abc123');
      await tester.tap(find.text('Done'));
      await settle(tester);

      await tester.tap(find.text('Revoke'));
      await settle(tester);
      expect(fake.calls, contains('DELETE /admin/invites/i-new'));
      expect(find.text('No pending invites'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
