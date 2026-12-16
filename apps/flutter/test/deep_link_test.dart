// N-20: on the web the address keeps the view and the open task; Back, Forward and an edited
// address move the app, and an address naming nothing never breaks it.

import 'package:atlas/ui/task_detail.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  /// The addresses the app gave the browser, newest last: (address, replaces the step).
  late List<(String, bool)> urls;

  setUp(() {
    urls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, (call) async {
          if (call.method == 'routeInformationUpdated') {
            final a = call.arguments as Map;
            urls.add((a['uri'] as String, a['replace'] as bool));
          }
          return null;
        });
  });

  /// What the browser does on Back, Forward or an address typed in.
  Future<void> browserGoes(WidgetTester tester, String location) async {
    await tester.binding.handlePushRoute(location);
    await settle(tester);
  }

  testWidgets(
    'each view is a step in the address; a task or a Settings section replaces it (N-20)',
    (tester) async {
      final store = await pumpApp(tester);
      expect(urls.last, ('/today', true));

      await openSidebar(tester, 'Upcoming');
      expect(urls.last, ('/upcoming', false));

      final home = store.activeProjects.firstWhere((p) => p.name == 'Home');
      await openSidebar(tester, 'Home');
      expect(urls.last, ('/project/${home.id}', false));

      final t = store.tasks.firstWhere(
        (t) =>
            t.projectId == home.id &&
            t.parentId == null &&
            t.completedAt == null &&
            t.deletedAt == null,
      );
      await tester.tap(find.text(t.title).first);
      await settle(tester);
      expect(urls.last, ('/project/${home.id}?task=${t.id}', true));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(TaskDetail), findsNothing);
      expect(urls.last, ('/project/${home.id}', true));

      await openSidebar(tester, 'Settings');
      expect(urls.last, ('/settings', false));
      await tester.tap(find.text('Appearance'));
      await settle(tester);
      expect(urls.last, ('/settings/appearance', true));
      expect(find.text('Theme'), findsWidgets);
    },
  );

  testWidgets('Back, Forward and a typed address move the app (N-20)', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final home = store.activeProjects.firstWhere((p) => p.name == 'Home');
    final t = store.tasks.firstWhere(
      (t) =>
          t.projectId == home.id &&
          t.parentId == null &&
          t.completedAt == null &&
          t.deletedAt == null,
    );

    await browserGoes(tester, '/settings/appearance');
    expect(find.text('Theme'), findsWidgets);

    await browserGoes(tester, '/project/${home.id}?task=${t.id}');
    expect(find.byType(TaskDetail), findsOneWidget);
    expect(find.text(t.title), findsWidgets);

    // Back to a step without the task closes it.
    await browserGoes(tester, '/upcoming');
    expect(find.byType(TaskDetail), findsNothing);
    expect(find.text('Upcoming'), findsWidgets);

    // The older links.
    await browserGoes(tester, 'project=home');
    expect(urls.last.$1, '/project/${home.id}');
    await browserGoes(tester, 'habits');
    expect(find.text('Habits'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an address naming nothing leaves the screen as it is and puts the address back (N-20)',
    (tester) async {
      await pumpApp(tester);
      await openSidebar(tester, 'Upcoming');
      for (final bad in [
        'upcomingx',
        '/project/no-such-project',
        '/settings/no-such-section',
        '/upcoming?task=no-such-task',
        '/no/such/view',
      ]) {
        urls.clear();
        await browserGoes(tester, bad);
        expect(tester.takeException(), isNull, reason: bad);
        expect(find.byType(TaskDetail), findsNothing, reason: bad);
        expect(urls.last, ('/upcoming', true), reason: bad);
      }
      expect(find.text('Upcoming'), findsWidgets);
    },
  );
}
