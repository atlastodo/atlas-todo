// Ported from todo-core's pomodoro.test.ts.

import 'package:atlas/core/pomodoro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const min = 60000;
  group('pomodoro state machine', () {
    test(
      'work -> short break -> work, with a long break every 4th work phase',
      () {
        PomodoroState s = (phase: Phase.work, completedWork: 0);
        final seq = <Phase>[];
        for (var i = 0; i < 8; i++) {
          s = advance(s, defaultPomodoro);
          seq.add(s.phase);
        }
        expect(seq, [
          Phase.shortBreak,
          Phase.work,
          Phase.shortBreak,
          Phase.work,
          Phase.shortBreak,
          Phase.work,
          Phase.longBreak,
          Phase.work,
        ]);
        expect(s.completedWork, 4);
      },
    );
    test('honours a custom long-break cadence', () {
      const c = PomodoroConfig(longBreakEvery: 2);
      expect(nextPhase(Phase.work, 1, c), Phase.shortBreak);
      expect(nextPhase(Phase.work, 2, c), Phase.longBreak);
      expect(nextPhase(Phase.shortBreak, 2, c), Phase.work);
      expect(nextPhase(Phase.longBreak, 2, c), Phase.work);
    });
    test('phase durations in ms', () {
      expect(phaseDurationMs(Phase.work, defaultPomodoro), 25 * min);
      expect(phaseDurationMs(Phase.shortBreak, defaultPomodoro), 5 * min);
      expect(phaseDurationMs(Phase.longBreak, defaultPomodoro), 15 * min);
    });
  });

  group('formatClock', () {
    test('zero-pads both halves', () {
      expect(formatClock(25 * min), '25:00');
      expect(formatClock(5 * min), '05:00');
      expect(formatClock(9 * min + 59000), '09:59');
    });
    test('rounds up', () {
      expect(formatClock(1), '00:01');
      expect(formatClock(1000), '00:01');
      expect(formatClock(1001), '00:02');
    });
    test('floors at 00:00', () {
      expect(formatClock(0), '00:00');
      expect(formatClock(-5000), '00:00');
    });
  });

  group('rehydrateRun', () {
    RunSnapshot running({
      String? taskId = 't1',
      Phase phase = Phase.work,
      int remainingMs = 25 * min,
      bool run = true,
      bool awaiting = false,
      int workStartedAt = 0,
      int workElapsedMs = 0,
    }) => RunSnapshot(
      taskId: taskId,
      phase: phase,
      remainingMs: remainingMs,
      running: run,
      awaitingStart: awaiting,
      workStartedAt: workStartedAt,
      workElapsedMs: workElapsedMs,
    );

    test('advances within the same phase', () {
      final r = rehydrateRun(
        running(workStartedAt: 1000),
        1000,
        1000 + 10 * min,
        defaultPomodoro,
      );
      expect(r.run.phase, Phase.work);
      expect(r.run.remainingMs, 15 * min);
      expect(r.run.workElapsedMs, 10 * min);
      expect(r.run.running, isTrue);
      expect(r.sessions, isEmpty);
    });
    test('leaves a paused timer untouched', () {
      final r = rehydrateRun(
        running(run: false, remainingMs: 12 * min, workElapsedMs: 13 * min),
        1000,
        1000 + 60 * min,
        defaultPomodoro,
      );
      expect(r.run.remainingMs, 12 * min);
      expect(r.run.running, isFalse);
      expect(r.sessions, isEmpty);
    });
    test('leaves a run awaiting its start tap untouched', () {
      final r = rehydrateRun(
        running(
          run: false,
          awaiting: true,
          phase: Phase.shortBreak,
          remainingMs: 5 * min,
        ),
        1000,
        1000 + 60 * min,
        defaultPomodoro,
      );
      expect(r.run.remainingMs, 5 * min);
      expect(r.run.awaitingStart, isTrue);
      expect(r.sessions, isEmpty);
    });
    test('completes a work phase that elapsed while closed and logs it', () {
      final r = rehydrateRun(
        running(
          remainingMs: 15 * min,
          workElapsedMs: 10 * min,
          workStartedAt: 1000,
        ),
        1000,
        1000 + 18 * min,
        defaultPomodoro,
      );
      expect(r.sessions, [
        FocusSessionLog(
          taskId: 't1',
          startedAt: 1000,
          endedAt: 1000 + 15 * min,
          durationMs: 25 * min,
        ),
      ]);
      expect(r.run.phase, Phase.shortBreak);
      expect(r.run.completedWork, 1);
      expect(r.run.remainingMs, 5 * min);
      expect(r.run.running, isFalse);
      expect(r.run.awaitingStart, isTrue);
    });
    test('attributes an untethered session to no task', () {
      final r = rehydrateRun(
        running(taskId: null, remainingMs: 5 * min, workElapsedMs: 20 * min),
        0,
        5 * min,
        defaultPomodoro,
      );
      expect(r.sessions, [
        const FocusSessionLog(
          taskId: null,
          startedAt: 0,
          endedAt: 5 * min,
          durationMs: 25 * min,
        ),
      ]);
    });
    test('stops after one phase however long it was closed', () {
      final r = rehydrateRun(running(), 0, 65 * min, defaultPomodoro);
      expect(r.sessions, [
        const FocusSessionLog(
          taskId: 't1',
          startedAt: 0,
          endedAt: 25 * min,
          durationMs: 25 * min,
        ),
      ]);
      expect(r.run.phase, Phase.shortBreak);
      expect(r.run.completedWork, 1);
      expect(r.run.remainingMs, 5 * min);
      expect(r.run.running, isFalse);
      expect(r.run.awaitingStart, isTrue);
      expect(r.run.workElapsedMs, 0);
    });
  });
}
