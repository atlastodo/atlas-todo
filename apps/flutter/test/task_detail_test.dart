// T-D-2, T-D-4: the task detail on a desktop: title and notes edit in place, the Subtasks card,
// and the header's ⋯ menu.

import 'package:atlas/ui/widgets/quick_add_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/app.dart';

int _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, 23, 59).millisecondsSinceEpoch;
}

Finder get _dialog => find.byType(Dialog);

Finder get _dialogSurface => _inDialog(find.byType(Material)).first;

Finder _inDialog(Finder f) => find.descendant(of: _dialog, matching: f);

void main() {
  testWidgets(
    'T-D-2: title and notes edit in place; the Subtasks card shows progress and adds one',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(title: 'Plan party', dueAt: _today());
      store.addTask(title: 'Invite friends', parentId: t.id);
      final cake = store.addTask(title: 'Order cake', parentId: t.id);
      store.toggleTask(cake);
      await settle(tester);
      await tester.tap(find.text('Plan party'));
      await settle(tester);

      await tester.enterText(
        _inDialog(find.widgetWithText(TextField, 'Plan party')),
        'Plan the party',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(store.task(t.id)!.title, 'Plan the party');

      await tester.enterText(
        _inDialog(find.widgetWithText(TextField, 'Add notes…')),
        'Saturday at eight',
      );
      expect(_inDialog(find.text('1/2')), findsOneWidget);
      expect(_inDialog(find.text('50%')), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        _inDialog(find.byType(LinearProgressIndicator)),
      );
      expect(bar.value, 0.5);

      await tester.tap(_inDialog(find.text('Add a subtask')));
      await settle(tester);
      await tester.enterText(
        _inDialog(
          find.descendant(
            of: find.byType(QuickAddField),
            matching: find.byType(EditableText),
          ),
        ),
        'Buy candles',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(
        store.liveTasks.where(
          (s) => s.parentId == t.id && s.title == 'Buy candles',
        ),
        hasLength(1),
      );
      expect(_inDialog(find.text('1/3')), findsOneWidget);
      // The notes were saved when the focus left them, for the subtask field.
      expect(store.task(t.id)!.notes, 'Saturday at eight');
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-D-4: the header ⋯ opens the task menu: complete, duplicate, copy and delete',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Renew passport', dueAt: _today());
      await settle(tester);
      Future<void> menu() async {
        if (_dialog.evaluate().isEmpty) {
          await tester.tap(find.text('Renew passport').first);
          await settle(tester);
        }
        await tester.tap(_inDialog(find.byTooltip('More')));
        await settle(tester);
      }

      await menu();
      for (final entry in ['Complete', 'Duplicate', 'Copy', 'Delete']) {
        expect(find.text(entry), findsWidgets, reason: entry);
      }
      await tester.tap(find.text('Duplicate').last);
      await settle(tester);
      expect(
        store.liveTasks.where((t) => t.title == 'Renew passport (copy)'),
        hasLength(1),
      );

      await menu();
      await tester.tap(find.text('Complete').last);
      await settle(tester);
      expect(
        store.liveTasks.where(
          (t) => t.title == 'Renew passport' && t.isCompleted,
        ),
        hasLength(1),
      );

      await menu();
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      expect(
        store.liveTasks.where((t) => t.title == 'Renew passport'),
        isEmpty,
      );
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-D-2: remote title and notes updates are not overwritten when closing an untouched detail',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      final t = store.addTask(
        title: 'Original title',
        notes: 'Original notes',
        dueAt: _today(),
      );
      await settle(tester);
      await tester.tap(find.text('Original title'));
      await settle(tester);

      // Remote sync updates title and notes while the detail is open and untouched.
      store.updateTask(t, (x) {
        x.title = 'Remote title';
        x.notes = 'Remote notes';
      });
      await settle(tester);

      // The open fields reflect the remote update.
      expect(
        _inDialog(find.widgetWithText(TextField, 'Remote title')),
        findsOneWidget,
      );
      expect(
        _inDialog(find.widgetWithText(TextField, 'Remote notes')),
        findsOneWidget,
      );

      // Edit only the title locally, then another remote edit changes notes.
      await tester.enterText(
        _inDialog(find.widgetWithText(TextField, 'Remote title')),
        'Local title',
      );
      store.updateTask(t, (x) => x.notes = 'Newer remote notes');
      await settle(tester);

      // Closing saves the locally modified title without clobbering the remote notes.
      await tester.tap(_inDialog(find.byTooltip('Close')));
      await settle(tester);
      expect(store.task(t.id)!.title, 'Local title');
      expect(store.task(t.id)!.notes, 'Newer remote notes');
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'T-D-1b: a narrow dialog stacks the properties under a full-width title; a resize keeps drafts',
    (tester) async {
      final store = await pumpApp(
        tester,
        empty: true,
        size: const Size(1200, 1000),
      );
      const title =
          'A long title that needs the width of the dialog to read well';
      store.addTask(title: title, dueAt: _today());
      await settle(tester);
      await tester.tap(find.text(title));
      await settle(tester);

      final field = _inDialog(find.widgetWithText(TextField, title));
      final notes = _inDialog(find.byType(TextField)).at(1);
      final heading = _inDialog(find.text('PROPERTIES'));
      expect(
        tester.getTopLeft(heading).dx,
        greaterThan(tester.getRect(field).right),
      );

      final comment = _inDialog(
        find.widgetWithText(TextField, 'Write a comment…'),
      );
      await tester.ensureVisible(comment);
      await tester.enterText(comment, 'Half a thought');

      tester.view.physicalSize = const Size(680, 1000);
      await settle(tester);
      expect(tester.getSize(_dialogSurface).width, 680 - 2 * 16);
      expect(tester.getSize(notes).width, greaterThan(600));
      expect(
        _inDialog(find.text('Half a thought', skipOffstage: false)),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        heading,
        200,
        scrollable: _inDialog(find.byType(Scrollable)).first,
      );
      expect(heading, findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
