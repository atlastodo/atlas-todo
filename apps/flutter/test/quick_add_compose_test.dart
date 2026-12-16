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
    'QA-10: the first Backspace after p1, a repeat, #project or @label keeps the words; a phone keyboard\'s too; the next one deletes',
    (tester) async {
      final store = await open(tester);
      store.addProject('Home');
      String text() => tester.widget<TextField>(field()).controller!.text;
      Future<void> add() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
      }

      // A hardware Backspace right after p1.
      await tester.enterText(field(), 'Pack the p1');
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(tester);
      expect(text(), 'Pack the p1');
      expect(find.text('P1'), findsNothing, reason: 'no priority chip');
      await add();
      expect(
        [store.tasks.last.title, store.tasks.last.priority],
        ['Pack the p1', 4],
      );

      // #project and @label: the words stay, nothing is linked, and Enter adds (no suggestion).
      await tester.enterText(field(), 'Plan #Home');
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(tester);
      expect(text(), 'Plan #Home');
      await add();
      expect(
        [store.tasks.last.title, store.tasks.last.projectId],
        ['Plan #Home', null],
      );
      await tester.enterText(field(), 'Call @work @phone');
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(tester);
      await add();
      final call = store.tasks.last;
      expect(call.title, 'Call @phone');
      expect(
        [for (final id in call.labelIds) store.label(id)!.name],
        ['work'],
        reason: 'only the unlinked label stays words',
      );
      expect(store.labels.where((l) => l.name == 'phone'), isEmpty);

      // A phone keyboard: its Backspace arrives as the edit itself, here inside the text.
      Future<void> phoneBackspace(String before, int caret) async {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: before.substring(0, caret - 1) + before.substring(caret),
            selection: TextSelection.collapsed(offset: caret - 1),
          ),
        );
        await settle(tester);
      }

      const tomorrow = 'Bake tomorrow bread';
      await tester.enterText(field(), tomorrow);
      await settle(tester);
      tester.widget<TextField>(field()).controller!.selection =
          const TextSelection.collapsed(offset: 'Bake tomorrow'.length);
      await settle(tester);
      await phoneBackspace(tomorrow, 'Bake tomorrow'.length);
      expect(text(), tomorrow, reason: 'the character came back');
      expect(
        tester.widget<TextField>(field()).controller!.selection.baseOffset,
        'Bake tomorrow'.length,
      );
      await add();
      expect(
        [store.tasks.last.title, store.tasks.last.dueAt],
        [tomorrow, null],
      );

      const daily = 'Stretch every day';
      await tester.enterText(field(), daily);
      await settle(tester);
      await phoneBackspace(daily, daily.length);
      expect(text(), daily);
      await add();
      expect(
        [store.tasks.last.title, store.tasks.last.recurrence],
        [daily, null],
      );

      // Unlinked, the next Backspace deletes as usual.
      await tester.enterText(field(), daily);
      await settle(tester);
      await phoneBackspace(daily, daily.length);
      await phoneBackspace(daily, daily.length);
      expect(text(), 'Stretch every da');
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

  TextEditingController ctrl(WidgetTester tester) =>
      tester.widget<TextField>(field()).controller!;
  Future<void> caret(WidgetTester tester, int at) async {
    ctrl(tester).selection = TextSelection.collapsed(offset: at);
    await settle(tester);
  }

  Finder chip(String label) => find.descendant(
    of: find.byType(QuickAddField).first,
    matching: find.text(label),
  );

  testWidgets('QA-2: the date, repeat and label chips follow every edit', (
    tester,
  ) async {
    await open(tester);
    for (final (text, label) in [
      ('Talk 2 dec', '2 Dec'),
      ('Talk 27 dec', '27 Dec'),
      ('Talk p1', 'P1'),
      ('Talk p2', 'P2'),
      ('Talk @home', '@home'),
      ('Talk @homes', '@homes'),
    ]) {
      await tester.enterText(field(), text);
      await settle(tester);
      expect(chip(label), findsOneWidget, reason: text);
    }
  });

  testWidgets(
    'QA-8: accepting with the cursor inside the word replaces it all',
    (tester) async {
      final store = await open(tester);
      store.addProject('Home');
      for (final (text, at, want) in [
        ('Fix #home now', 'Fix #ho'.length, 'Fix #Home now'),
        ('Fix #milk', 'Fix #'.length, 'Fix #Home milk'),
      ]) {
        await tester.enterText(field(), text);
        await caret(tester, at);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(ctrl(tester).text, want);
      }
    },
  );

  testWidgets('QA-9: a picked priority takes the place of the text\'s chip', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(field(), 'Water plants p3');
    await settle(tester);
    expect(chip('P3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('compose-priority')));
    await settle(tester);
    await tester.tap(find.text('Priority 1').last);
    await settle(tester);
    expect(chip('P3'), findsNothing);
    expect(chip('P1'), findsOneWidget);
  });

  testWidgets('QA-10: what an unlink keeps as words, and what still counts', (
    tester,
  ) async {
    final store = await open(tester);
    final unlinkDate = find.byKey(const ValueKey('unlink-date'));
    Future<void> add() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
    }

    // Punctuation after the phrase: the first Backspace unlinks, the second deletes.
    await tester.enterText(field(), 'Buy milk tomorrow,');
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(tester);
    expect(unlinkDate, findsNothing);
    expect(ctrl(tester).text, 'Buy milk tomorrow,');

    // "every monday" does not turn into the date Monday.
    await tester.enterText(field(), 'Standup every monday');
    await settle(tester);
    expect(unlinkDate, findsNothing, reason: 'its date comes from the repeat');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(tester);
    await add();
    expect(
      [
        store.tasks.last.title,
        store.tasks.last.recurrence,
        store.tasks.last.dueAt,
      ],
      ['Standup every monday', null, null],
    );

    // Another date typed after an unlinked one counts.
    await tester.enterText(field(), 'Read tomorrow');
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.enterText(field(), 'Read tomorrow in 3 days');
    await settle(tester);
    await add();
    final n = DateTime.now();
    expect(
      [store.tasks.last.title, store.tasks.last.dueAt],
      [
        'Read tomorrow',
        DateTime(n.year, n.month, n.day + 3, 23, 59).millisecondsSinceEpoch,
      ],
    );

    // ✕ unlinks a time written apart from its date as well.
    await tester.enterText(field(), 'Tomorrow call mum 5pm');
    await settle(tester);
    await tester.tap(unlinkDate);
    await settle(tester);
    await add();
    expect(
      [store.tasks.last.title, store.tasks.last.dueAt],
      ['Tomorrow call mum 5pm', null],
    );
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('QA-10: Delete and Ctrl+Backspace at a phrase delete as usual', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(field(), 'Pack p1');
    await caret(tester, 'Pack p'.length);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(tester);
    expect(ctrl(tester).text, 'Pack p');

    await tester.enterText(field(), 'Talk tomorrow');
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);
    expect(ctrl(tester).text.trim(), 'Talk');
  });
}
