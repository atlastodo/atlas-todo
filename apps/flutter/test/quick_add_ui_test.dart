// QA-2, QA-4, QA-5, QA-6: quick add in the app: what it highlights and shows as chips, the list's
// defaults, unknown labels and projects, and the phone's compose sheet.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/theme.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:atlas/ui/widgets/quick_add_field.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

int _day(int days) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days, 23, 59).millisecondsSinceEpoch;
}

Finder get _field => find
    .descendant(
      of: find.byType(QuickAddField),
      matching: find.byType(EditableText),
    )
    .first;

Future<void> _go(WidgetTester tester, Destination d) async {
  Nav.of(tester.element(find.byType(PageHeader).first)).go(d);
  await settle(tester);
}

/// Adds [text] through the list's field: Today's is always open, the others open on Add task.
Future<void> _add(WidgetTester tester, String text) async {
  if (find.byType(QuickAddField).evaluate().isEmpty) {
    await tester.tap(find.text('Add task').first);
    await settle(tester);
  }
  await tester.enterText(_field, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await settle(tester);
}

void main() {
  testWidgets(
    'QA-2: recognised words are highlighted as you type, with chips underneath',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addProject('Home');
      await settle(tester);
      await tester.enterText(_field, 'Fix the tap every day p1 #Home');
      await settle(tester);

      final field = tester.widget<EditableText>(_field);
      final span = field.controller.buildTextSpan(
        context: tester.element(_field),
        style: const TextStyle(),
        withComposing: false,
      );
      final marked = <String>[
        for (final c in span.children!.cast<TextSpan>())
          if (c.style?.color != null) c.text!,
      ];
      expect(marked, containsAll(['every day', 'p1', '#Home']));
      expect(marked, isNot(contains('Fix the tap ')));

      final chips = find.byType(QuickAddField);
      for (final chip in ['P1', '#Home']) {
        expect(
          find.descendant(of: chips, matching: find.text(chip)),
          findsOneWidget,
          reason: chip,
        );
      }
      expect(
        find.descendant(
          of: chips,
          matching: find.byIcon(Icons.calendar_today_outlined),
        ),
        findsOneWidget,
        reason: 'the date chip',
      );
    },
  );

  testWidgets('QA-2: the cursor shows on top of a highlighted phrase', (
    tester,
  ) async {
    await pumpApp(tester, empty: true);
    await tester.tap(_field);
    await settle(tester);
    const text = 'Talk 27 dec';
    await tester.enterText(_field, text);
    final editable = tester.state<EditableTextState>(
      find.byType(EditableText).first,
    );
    editable.widget.controller.selection = const TextSelection.collapsed(
      offset: 'Talk 27'.length,
    );
    await tester.pump();

    // At the blank: the test font's letters are solid blocks that would hide it.
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(QuickAddField),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    final render = editable.renderEditable;
    Offset at(int offset, Offset by) => render.localToGlobal(
      render.getLocalRectForCaret(TextPosition(offset: offset)).centerLeft + by,
      ancestor: boundary,
    );
    final cursor = at('Talk 27'.length, const Offset(1, 0));
    final space = at('Talk 27'.length, const Offset(6, 0));
    late ByteData pixels;
    late int width;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      width = image.width;
      pixels = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      image.dispose();
    });
    Color pixel(Offset p) {
      final i = (p.dy.floor() * width + p.dx.floor()) * 4;
      return Color.fromARGB(
        pixels.getUint8(i + 3),
        pixels.getUint8(i),
        pixels.getUint8(i + 1),
        pixels.getUint8(i + 2),
      );
    }

    final c = tester.element(_field).c;
    expect(pixel(space), c.accentSoft, reason: 'the phrase is highlighted');
    expect(pixel(cursor), render.cursorColor, reason: 'the cursor over it');
  });

  testWidgets(
    'QA-17: a repeat picked in the bar keeps the date the list gives',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      await tester.tap(_field);
      await settle(tester);
      await tester.enterText(_field, 'Water plants');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('compose-repeat')));
      await settle(tester);
      await tester.tap(find.text('Weekly').last);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('quick-add-send')));
      await settle(tester);
      expect(
        [store.tasks.single.recurrence, store.tasks.single.dueAt],
        ['FREQ=WEEKLY', _day(0)],
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('QA-4: adding in a list takes its defaults', (tester) async {
    final store = await pumpApp(tester, empty: true);
    final home = store.addProject('Home');
    final garden = store.addSection(home.id, 'Garden');
    final errand = store.addLabel('errand');
    await settle(tester);

    await _add(tester, 'Alpha');
    expect(
      store.liveTasks.singleWhere((t) => t.title == 'Alpha').dueAt,
      _day(0),
    );

    await _go(tester, const Destination(DestKind.upcoming));
    await _add(tester, 'Bravo');
    expect(
      store.liveTasks.singleWhere((t) => t.title == 'Bravo').dueAt,
      _day(1),
    );

    await _go(tester, Destination(DestKind.label, errand.id));
    await _add(tester, 'Charlie');
    expect(store.liveTasks.singleWhere((t) => t.title == 'Charlie').labelIds, [
      errand.id,
    ]);

    await _go(tester, Destination(DestKind.project, home.id));
    // A project with one section and nothing outside it: its Add task is the section's.
    expect(find.text('Add task'), findsOneWidget);
    await tester.tap(find.text('Add task'));
    await settle(tester);
    await tester.enterText(_field, 'Delta');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final t = store.liveTasks.singleWhere((t) => t.title == 'Delta');
    expect(t.projectId, home.id);
    expect(t.sectionId, garden.id);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets(
    'QA-5: an unknown @label is created; an unknown #project stays in the title',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      await settle(tester);
      // Ending on a plain word: with the caret in a #word or @word, Enter picks a suggestion
      // (QA-8).
      await _add(tester, 'Pick up #Nowhere @errand parcel');
      final t = store.liveTasks.single;
      expect(t.title, 'Pick up #Nowhere parcel');
      expect(t.projectId, isNull);
      final label = store.labels.singleWhere((l) => l.name == 'errand');
      expect(t.labelIds, [label.id]);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'QA-6: on a phone the + button opens the compose sheet, with chips for what it recognised',
    (tester) async {
      final store = await pumpApp(tester, size: phone, empty: true);
      store.addProject('Home');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await settle(tester);
      final sheet = find.byKey(const ValueKey('compose-sheet'));
      expect(sheet, findsOneWidget);
      await tester.enterText(
        find.descendant(of: sheet, matching: find.byType(EditableText)).first,
        'Book the vet tomorrow p2 #Home @pets',
      );
      await settle(tester);
      for (final chip in ['P2', '#Home', '@pets']) {
        expect(
          find.descendant(of: sheet, matching: find.text(chip)),
          findsOneWidget,
          reason: chip,
        );
      }
      expect(
        find.descendant(
          of: sheet,
          matching: find.byIcon(Icons.calendar_today_outlined),
        ),
        findsWidgets,
        reason: 'the date chip',
      );
    },
  );
}
