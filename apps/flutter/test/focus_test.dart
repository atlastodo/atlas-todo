// FO-1…FO-3: the focus timer.

import 'package:atlas/core/pomodoro.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'controller: a completed work phase logs a session and parks on the break',
    (tester) async {
      final store = await pumpApp(tester);
      var t = 1000000;
      store.focus.clock = () => t;
      final task = store.liveTasks.first;
      store.focus.start(task.id);
      t += 10 * 60000;
      store.focus.pause();
      expect(store.focus.run!.remainingMs, 15 * 60000);
      expect(store.focus.run!.running, isFalse);
      t += 60 * 60000; // paused time is not counted
      store.focus.resume();
      t += 15 * 60000 + 500;
      await tester.pump(const Duration(seconds: 1));
      final r = store.focus.run!;
      expect(r.phase, Phase.shortBreak);
      expect(r.awaitingStart, isTrue);
      expect(store.focusSessions, hasLength(1));
      expect(store.focusSessions.single.taskId, task.id);
      expect(store.focusSessions.single.durationMs, 25 * 60000);
      store.focus.stop();
      expect(store.focus.run, isNull);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets('stopping mid-work banks the focused part', (tester) async {
    final store = await pumpApp(tester);
    var t = 0;
    store.focus.clock = () => t;
    store.focus.start(null);
    t = 7 * 60000;
    store.focus.stop();
    expect(store.focusSessions.single.durationMs, 7 * 60000);
    expect(store.focusSessions.single.taskId, isNull);
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('view: start, pause and the bar elsewhere', (tester) async {
    final store = await pumpApp(tester, size: desktop);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.focus));
    await settle(tester);
    expect(find.text('25:00'), findsOneWidget);
    await tester.tap(find.text('Start focus'));
    await tester.pump();
    expect(store.focus.run!.running, isTrue);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byKey(const ValueKey('focus-bar')), findsNothing);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.today));
    await settle(tester);
    expect(find.byKey(const ValueKey('focus-bar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus-bar')));
    await settle(tester);
    expect(find.byKey(const ValueKey('focus-clock')), findsOneWidget);
    store.focus.stop();
    await tester.pump(const Duration(seconds: 15));
  });
}
