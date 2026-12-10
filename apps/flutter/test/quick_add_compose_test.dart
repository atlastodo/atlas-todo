// QA-8 (# / @ suggestions), QA-9 (compose bar), QA-10 (unlinking a recognised date).

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas/ui/widgets/quick_add_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  Future<dynamic> open(WidgetTester tester) async {
    final store = await pumpApp(tester, empty: true);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.inbox));
    await settle(tester);
    await tester.tap(find.byType(QuickAddField).first);
    await settle(tester);
    return store;
  }

  Finder field() => find
      .descendant(
        of: find.byType(QuickAddField).first,
        matching: find.byType(TextField),
      )
      .first;

  testWidgets(
    'QA-8: #pro suggests projects; arrows and Enter pick; Create makes one',
    (tester) async {
      final store = await open(tester);
      store.addProject('Home');
      store.addProject('Homework');
      await tester.enterText(field(), 'Fix sink #ho');
      await settle(tester);
      expect(find.byKey(const ValueKey('qa-suggestions')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(
        tester.widget<TextField>(field()).controller!.text,
        'Fix sink #Homework ',
      );
      expect(find.byKey(const ValueKey('qa-suggestions')), findsNothing);

      await tester.enterText(field(), 'Buy milk @errand');
      await settle(tester);
      await tester.tap(find.text('Create label “errand”'));
      await settle(tester);
      expect(store.labels.map((l) => l.name), contains('errand'));
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'QA-10: Backspace after a date keeps it as words; ✕ on the chip too',
    (tester) async {
      final store = await open(tester);
      await tester.enterText(field(), 'Meet at the cafe tomorrow');
      await settle(tester);
      expect(find.byKey(const ValueKey('unlink-date')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(tester);
      expect(
        tester.widget<TextField>(field()).controller!.text,
        'Meet at the cafe tomorrow',
      );
      expect(find.byKey(const ValueKey('unlink-date')), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final t = store.tasks.single;
      expect([t.title, t.dueAt], ['Meet at the cafe tomorrow', null]);

      await tester.enterText(field(), 'Call mum friday');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('unlink-date')));
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(store.tasks.last.title, 'Call mum friday');
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'QA-9, SE-1b: the compose bar sets priority, repeat and notes over the text; a set one is white on the accent',
    (tester) async {
      final store = await open(tester);
      expect(find.byKey(const ValueKey('compose-bar')), findsOneWidget);
      await tester.enterText(field(), 'Water plants p3');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('compose-priority')));
      await settle(tester);
      await tester.tap(find.text('Priority 1').last);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('compose-repeat')));
      await settle(tester);
      await tester.tap(find.text('Weekly').last);
      await settle(tester);
      final repeat = find.byKey(const ValueKey('compose-repeat'));
      expect(
        tester
            .widget<RichText>(
              find
                  .descendant(of: repeat, matching: find.byType(RichText))
                  .first,
            )
            .text
            .style
            ?.color,
        Colors.white,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: repeat, matching: find.byType(Icon)).first,
            )
            .color,
        Colors.white,
      );
      await tester.tap(find.byKey(const ValueKey('compose-notes')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('compose-notes-field')),
        'the ferns too',
      );
      await tester.tap(field());
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final t = store.tasks.single;
      expect(
        [t.title, t.priority, t.recurrence, t.notes],
        ['Water plants', 1, 'FREQ=WEEKLY', 'the ferns too'],
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
