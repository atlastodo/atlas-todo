// The pomodoro state machine (todo-core's pomodoro.ts): pure and time-free. The running clock lives
// in the focus controller; this decides which phase comes next and how long each lasts.

enum Phase { work, shortBreak, longBreak }

/// The synced name (`work`, `short_break`, `long_break`).
String phaseId(Phase p) => switch (p) {
  Phase.work => 'work',
  Phase.shortBreak => 'short_break',
  Phase.longBreak => 'long_break',
};

Phase phaseOf(Object? id) => switch (id) {
  'short_break' => Phase.shortBreak,
  'long_break' => Phase.longBreak,
  _ => Phase.work,
};

class PomodoroConfig {
  const PomodoroConfig({
    this.workMin = 25,
    this.shortBreakMin = 5,
    this.longBreakMin = 15,
    this.longBreakEvery = 4,
  });
  final num workMin, shortBreakMin, longBreakMin;
  final num longBreakEvery;
}

const defaultPomodoro = PomodoroConfig();

int phaseDurationMs(Phase phase, PomodoroConfig c) {
  final min = switch (phase) {
    Phase.work => c.workMin,
    Phase.shortBreak => c.shortBreakMin,
    Phase.longBreak => c.longBreakMin,
  };
  final ms = (min * 60000).round();
  return ms < 0 ? 0 : ms;
}

/// mm:ss, rounded up so the last second reads 00:01; never below 00:00.
String formatClock(int ms) {
  final total = ms <= 0 ? 0 : (ms / 1000).ceil();
  return '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
}

/// [completedWork] includes the work phase just completed; every `longBreakEvery`-th gets a long break.
Phase nextPhase(Phase phase, int completedWork, PomodoroConfig c) {
  if (phase != Phase.work) return Phase.work;
  final every = c.longBreakEvery.floor() < 1 ? 1 : c.longBreakEvery.floor();
  return completedWork % every == 0 ? Phase.longBreak : Phase.shortBreak;
}

typedef PomodoroState = ({Phase phase, int completedWork});

PomodoroState advance(PomodoroState s, PomodoroConfig c) {
  final done = s.phase == Phase.work ? s.completedWork + 1 : s.completedWork;
  return (phase: nextPhase(s.phase, done, c), completedWork: done);
}

class RunSnapshot {
  const RunSnapshot({
    this.taskId,
    this.phase = Phase.work,
    this.completedWork = 0,
    required this.remainingMs,
    this.running = false,
    this.awaitingStart = false,
    this.workStartedAt = 0,
    this.workElapsedMs = 0,
  });
  final String? taskId;
  final Phase phase;
  final int completedWork;
  final int remainingMs;
  final bool running;

  /// Loaded at full length but waiting for a tap; distinct from a paused run.
  final bool awaitingStart;
  final int workStartedAt;
  final int workElapsedMs;

  RunSnapshot copyWith({
    Object? taskId = _keep,
    Phase? phase,
    int? completedWork,
    int? remainingMs,
    bool? running,
    bool? awaitingStart,
    int? workStartedAt,
    int? workElapsedMs,
  }) => RunSnapshot(
    taskId: taskId == _keep ? this.taskId : taskId as String?,
    phase: phase ?? this.phase,
    completedWork: completedWork ?? this.completedWork,
    remainingMs: remainingMs ?? this.remainingMs,
    running: running ?? this.running,
    awaitingStart: awaitingStart ?? this.awaitingStart,
    workStartedAt: workStartedAt ?? this.workStartedAt,
    workElapsedMs: workElapsedMs ?? this.workElapsedMs,
  );

  Map<String, Object?> toJson() => {
    'task_id': taskId,
    'phase': phaseId(phase),
    'completed_work': completedWork,
    'remaining_ms': remainingMs,
    'running': running,
    'awaiting_start': awaitingStart,
    'work_started_at': workStartedAt,
    'work_elapsed_ms': workElapsedMs,
  };

  static RunSnapshot? fromJson(Object? j) {
    if (j is! Map || j['remaining_ms'] is! num) return null;
    return RunSnapshot(
      taskId: j['task_id'] as String?,
      phase: phaseOf(j['phase']),
      completedWork: (j['completed_work'] as num?)?.toInt() ?? 0,
      remainingMs: (j['remaining_ms'] as num).toInt(),
      running: j['running'] == true,
      awaitingStart: j['awaiting_start'] == true,
      workStartedAt: (j['work_started_at'] as num?)?.toInt() ?? 0,
      workElapsedMs: (j['work_elapsed_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

const _keep = Object();

class FocusSessionLog {
  const FocusSessionLog({
    required this.taskId,
    required this.startedAt,
    required this.endedAt,
    required this.durationMs,
  });
  final String? taskId;
  final int startedAt, endedAt, durationMs;

  @override
  bool operator ==(Object other) =>
      other is FocusSessionLog &&
      other.taskId == taskId &&
      other.startedAt == startedAt &&
      other.endedAt == endedAt &&
      other.durationMs == durationMs;
  @override
  int get hashCode => Object.hash(taskId, startedAt, endedAt, durationMs);
  @override
  String toString() =>
      'FocusSessionLog($taskId, $startedAt–$endedAt, $durationMs)';

  Map<String, Object?> toJson() => {
    'task_id': taskId,
    'started_at': startedAt,
    'ended_at': endedAt,
    'duration_ms': durationMs,
  };
  factory FocusSessionLog.fromJson(Map j) => FocusSessionLog(
    taskId: j['task_id'] as String?,
    startedAt: (j['started_at'] as num?)?.toInt() ?? 0,
    endedAt: (j['ended_at'] as num?)?.toInt() ?? 0,
    durationMs: (j['duration_ms'] as num?)?.toInt() ?? 0,
  );
}

/// A saved run recomputed at a later [now]. A running one completes at most one phase: one that
/// ended while the app was closed parks on the next phase, awaiting a tap, instead of replaying a
/// break nobody was there for.
({RunSnapshot run, List<FocusSessionLog> sessions}) rehydrateRun(
  RunSnapshot saved,
  int savedAt,
  int now,
  PomodoroConfig c,
) {
  if (!saved.running || now <= savedAt) return (run: saved, sessions: const []);
  final elapsed = now - savedAt;
  if (elapsed < saved.remainingMs) {
    return (
      run: saved.copyWith(
        remainingMs: saved.remainingMs - elapsed,
        workElapsedMs: saved.phase == Phase.work
            ? saved.workElapsedMs + elapsed
            : saved.workElapsedMs,
      ),
      sessions: const [],
    );
  }
  final end = savedAt + saved.remainingMs;
  final sessions = saved.phase == Phase.work
      ? [
          FocusSessionLog(
            taskId: saved.taskId,
            startedAt: saved.workStartedAt,
            endedAt: end,
            durationMs: saved.workElapsedMs + saved.remainingMs,
          ),
        ]
      : <FocusSessionLog>[];
  final next = advance((
    phase: saved.phase,
    completedWork: saved.completedWork,
  ), c);
  return (
    run: saved.copyWith(
      phase: next.phase,
      completedWork: next.completedWork,
      remainingMs: phaseDurationMs(next.phase, c),
      running: false,
      awaitingStart: true,
      workStartedAt: end,
      workElapsedMs: 0,
    ),
    sessions: sessions,
  );
}
