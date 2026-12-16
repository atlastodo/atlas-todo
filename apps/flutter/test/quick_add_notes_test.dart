// QA-18: the Description field and the Notes chip keep quick add open.

import 'package:atlas/ui/palette.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:atlas/ui/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

/// A click as a browser delivers it: press, a frame (focus moves on press), then release.
Future<void> click(WidgetTester tester, Finder f) async {
  final g = await tester.startGesture(
    tester.getCenter(f),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
  await g.up();
  await tester.pump();
}

void main() {
  testWidgets(
    'the Notes chip in the wide compose dialog keeps it open (QA-18)',
    (tester) async {
      await pumpApp(tester);
      showCompose(tester.element(find.byType(Sidebar)));
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      await click(tester, find.byKey(const ValueKey('compose-notes')));
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      final notes = find.byKey(const ValueKey('compose-notes-field'));
      expect(notes, findsOneWidget);
      await tester.enterText(notes, 'Bring the forms');
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Bring the forms'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'the Description field in the phone sheet keeps it open (QA-18)',
    (tester) async {
      await pumpApp(tester, size: phone);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await settle(tester);
      final sheet = find.byKey(const ValueKey('compose-sheet'));
      expect(sheet, findsOneWidget);
      await click(tester, find.byKey(const ValueKey('compose-notes-field')));
      await settle(tester);
      expect(sheet, findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('compose-notes-field')),
        'Bring the forms',
      );
      await settle(tester);
      expect(sheet, findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
