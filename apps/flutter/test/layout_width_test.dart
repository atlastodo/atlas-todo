// N-3a: the compact layout starts under 900 px on phones and tablets, under 600 on a computer (the
// desktop app, or the web in a desktop browser: Flutter reports the browser's OS).

import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/sheet.dart';
import 'package:flutter/foundation.dart';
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

  // The desktop app, and the web in a desktop browser (Flutter reports the browser's OS).
  for (final os in [
    TargetPlatform.linux,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ]) {
    testWidgets('a computer ($os) keeps the sidebar down to 600', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = os;
      try {
        expect(await phoneAt(tester, 850), isFalse);
        expect(await phoneAt(tester, 600), isFalse);
        expect(await phoneAt(tester, 599), isTrue);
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

  testWidgets('a narrow window starts with the sidebar as icons (N-2b)', (
    tester,
  ) async {
    final store = await pumpApp(tester, size: const Size(1000, 900));
    expect(sidebarWidth(tester), lessThan(100));
    await tester.tap(find.byTooltip('Expand sidebar'));
    await settle(tester);
    expect(sidebarWidth(tester), greaterThan(200));
    expect(
      store.prefs.sidebarCollapsed,
      isFalse,
    ); // the saved choice is untouched
  });

  testWidgets('a wide window keeps the full sidebar', (tester) async {
    await pumpApp(tester, size: const Size(1440, 900));
    expect(sidebarWidth(tester), greaterThan(200));
  });
}
