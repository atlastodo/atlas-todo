// N-3a & N-2c: the native phone layout is Android/iOS under 900 px only; desktop and web never use
// the phone layout and instead hide the sidebar below 600 px behind an overlaid top-left toggle.

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas/ui/widgets/sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:atlas/main.dart' show lockPhonePortrait;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart' hide phone;

void main() {
  Future<bool> phoneAt(WidgetTester tester, double width) async {
    late bool phone;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: Size(width, 900)),
        child: Builder(
          builder: (context) {
            phone = isPhone(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return phone;
  }

  testWidgets('Android turns compact under 900', (tester) async {
    expect(await phoneAt(tester, 899), isTrue);
    expect(await phoneAt(tester, 900), isFalse);
  });

  // N-3a: desktop apps never use the phone layout, even below 600 px.
  for (final os in [
    TargetPlatform.linux,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ]) {
    testWidgets('a computer ($os) never uses the phone layout (N-3a)', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = os;
      try {
        expect(await phoneAt(tester, 850), isFalse);
        expect(await phoneAt(tester, 600), isFalse);
        expect(await phoneAt(tester, 599), isFalse);
        expect(await phoneAt(tester, 380), isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('iOS turns compact under 900, as Android does', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      expect(await phoneAt(tester, 899), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  double sidebarWidth(WidgetTester tester) =>
      tester.getSize(find.byType(Sidebar)).width;

  testWidgets(
    'a narrow window (600–1199 px) starts with sidebar closed and opens inline (N-2b)',
    (tester) async {
      final store = await pumpApp(tester, size: const Size(1000, 900));
      expect(find.byType(Sidebar), findsNothing);
      await tester.tap(find.byTooltip('Expand sidebar'));
      await settle(tester);
      expect(sidebarWidth(tester), greaterThan(200));
      expect(
        store.prefs.sidebarCollapsed,
        isFalse,
      ); // the saved choice is untouched
      await tester.tap(find.byTooltip('Collapse sidebar'));
      await settle(tester);
      expect(find.byType(Sidebar), findsNothing);
      expect(store.prefs.sidebarCollapsed, isFalse);
    },
  );

  testWidgets(
    'desktop below 600 px hides sidebar and overlays a toggle button (N-2c)',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpApp(tester, size: const Size(500, 900));

      // No phone chrome, no inline sidebar; the overlaid top-left toggle is shown.
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(Sidebar), findsNothing);
      final toggle = find.byKey(const ValueKey('sidebar-overlay-toggle'));
      expect(toggle, findsOneWidget);

      // Tapping it opens the full sidebar in the drawer.
      await tester.tap(toggle);
      await settle(tester);
      expect(find.byType(Sidebar), findsOneWidget);
      expect(sidebarWidth(tester), greaterThan(200));

      // Tapping the sidebar header toggle closes the drawer.
      await tester.tap(find.byTooltip('Collapse sidebar'));
      await settle(tester);
      expect(find.byType(Sidebar), findsNothing);

      // Picking a view closes the drawer.
      await tester.tap(toggle);
      await settle(tester);
      await tester.tap(find.text('Inbox'));
      await settle(tester);
      expect(find.byType(Sidebar), findsNothing);

      // Re-opening and pressing Esc closes the drawer (N-16).
      await tester.tap(toggle);
      await settle(tester);
      expect(find.byType(Sidebar), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(Sidebar), findsNothing);
    },
  );

  testWidgets(
    'a wide window toggles between open and closed and remembers it (N-2)',
    (tester) async {
      final store = await pumpApp(tester, size: const Size(1440, 900));
      expect(sidebarWidth(tester), greaterThan(200));
      await tester.tap(find.byTooltip('Collapse sidebar'));
      await settle(tester);
      expect(find.byType(Sidebar), findsNothing);
      expect(store.prefs.sidebarCollapsed, isTrue);
      expect(
        find.byKey(const ValueKey('sidebar-overlay-toggle')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Expand sidebar'));
      await settle(tester);
      expect(sidebarWidth(tester), greaterThan(200));
      expect(store.prefs.sidebarCollapsed, isFalse);
    },
  );

  test('a phone stays in portrait, a tablet rotates (N-15)', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <List<dynamic>>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(call.arguments as List<dynamic>);
        }
        return null;
      },
    );
    addTearDown(binding.platformDispatcher.views.first.reset);
    final view = binding.platformDispatcher.views.first;
    view.devicePixelRatio = 1;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    view.physicalSize = const Size(400, 860);
    lockPhonePortrait();
    expect(calls, [
      ['DeviceOrientation.portraitUp'],
    ]);

    calls.clear();
    view.physicalSize = const Size(800, 1280);
    lockPhonePortrait();
    expect(calls, isEmpty);
  });

  testWidgets(
    'every page title sits at the height of the sidebar toggle (N-2d)',
    (tester) async {
      final store = await pumpApp(tester, size: const Size(1000, 900));
      final nav = Nav.of(tester.element(find.byType(PageHeader)));
      final project = store.activeProjects.first;
      for (final to in [
        const Destination(DestKind.today),
        const Destination(DestKind.inbox),
        const Destination(DestKind.filters),
        const Destination(DestKind.habits),
        const Destination(DestKind.stats),
        const Destination(DestKind.calendar),
        const Destination(DestKind.settings),
        Destination(DestKind.project, project.id),
      ]) {
        nav.go(to);
        await settle(tester);
        final toggle = tester.getCenter(
          find.byKey(const ValueKey('sidebar-overlay-toggle')),
        );
        final title = tester.getCenter(
          find
              .descendant(
                of: find.byType(PageHeader),
                matching: find.byType(Text),
              )
              .first,
        );
        expect(
          title.dy,
          moreOrLessEquals(toggle.dy, epsilon: 1),
          reason: '$to',
        );
      }
      // The project's icon and its List / Board switch too.
      final middle = tester
          .getCenter(find.byKey(const ValueKey('sidebar-overlay-toggle')))
          .dy;
      for (final f in [
        find
            .descendant(
              of: find.byType(PageHeader),
              matching: find.byType(Icon),
            )
            .first,
        find.text('Board'),
      ]) {
        expect(tester.getCenter(f).dy, moreOrLessEquals(middle, epsilon: 1));
      }
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
