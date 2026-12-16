// FO-*: the running focus (pomodoro) timer, after atlas-todo's FocusProvider. It survives navigation,
// is kept on this device only (a run is not synced), and logs a `focus_session` with the time
// actually focused whenever a work phase ends, is skipped or is stopped. Every phase begins on a
// tap: when a clock runs out the run parks on the next phase, awaiting its start.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/pomodoro.dart';
import 'models.dart';
import 'store.dart';

class FocusController extends ChangeNotifier {
  FocusController(this.store);

  final AppStore store;

  /// The wall clock; tests replace it.
  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  /// FO-4: plays the phase-end chime; `main` sets it to [playChime] (tests to their own).
  void Function() chime = () {};

  /// N-27: told when a phase's clock runs out here, with the phase that follows. The app's
  /// announcer sets it.
  void Function(Phase next)? phaseEnded;
  int _clock() => clock();
  static const _key = 'atlas.focusRun';

  RunSnapshot? _run;
  int _lastTick = 0;
  int _lastSaved = 0;
  static const _saveIntervalMs = 30 * 1000;
  Timer? _timer;

  RunSnapshot? get run => _run;
  bool get active => _run != null;

  PomodoroConfig get config {
    final p = store.prefs;
    return PomodoroConfig(
      workMin: p.pomodoroWorkMin,
      shortBreakMin: p.pomodoroShortBreakMin,
      longBreakMin: p.pomodoroLongBreakMin,
      longBreakEvery: p.pomodoroLongBreakEvery,
    );
  }

  /// Restores a saved run, recomputed for the time the app was closed (`rehydrateRun`).
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map;
      final saved = RunSnapshot.fromJson(j);
      if (saved == null) return;
      final r = rehydrateRun(
        saved,
        (j['saved_at'] as num?)?.toInt() ?? _clock(),
        _clock(),
        config,
      );
      r.sessions.forEach(_log);
      _set(r.run);
    } on Object {
      // A run that cannot be read is only a lost resume.
    }
  }

  /// Begins a fresh run on [taskId] (null: tracked, but against no task).
  void start(String? taskId) {
    _tick();
    _bankWork();
    final now = _clock();
    _set(
      RunSnapshot(
        taskId: taskId,
        remainingMs: phaseDurationMs(Phase.work, config),
        running: true,
        workStartedAt: now,
      ),
    );
  }

  void pause() {
    final r = _run;
    if (r == null || !r.running) return;
    _tick();
    _set(_run!.copyWith(running: false));
  }

  /// Resumes a paused phase, or starts one awaiting its first tap.
  void resume() {
    final r = _run;
    if (r == null || r.running) return;
    final now = _clock();
    _set(
      r.copyWith(
        running: true,
        awaitingStart: false,
        workStartedAt: r.phase == Phase.work && r.workElapsedMs == 0
            ? now
            : r.workStartedAt,
      ),
    );
  }

  /// Ends the current phase now (a skipped work phase still banks what was focused).
  void skip() {
    if (_run == null) return;
    _tick();
    _bankWork();
    final r = _run!;
    final next = advance((
      phase: r.phase,
      completedWork: r.completedWork,
    ), config);
    _set(
      r.copyWith(
        phase: next.phase,
        completedWork: next.completedWork,
        remainingMs: phaseDurationMs(next.phase, config),
        running: false,
        awaitingStart: true,
        workStartedAt: _clock(),
        workElapsedMs: 0,
      ),
    );
  }

  void stop() {
    if (_run == null) return;
    _tick();
    _bankWork();
    _set(null);
  }

  void _tick() {
    final r = _run;
    if (r == null || !r.running) return;
    final now = _clock();
    final res = rehydrateRun(r, _lastTick, now, config);
    _lastTick = now;
    res.sessions.forEach(_log);
    final ranOut = res.run.phase != r.phase || !res.run.running;
    _set(res.run, ticking: true, persist: ranOut);
    // FO-4: a clock that ran out while running here (not a skip, a stop or a closed app).
    if (ranOut && store.prefs.focusSound) chime();
    if (ranOut) phaseEnded?.call(res.run.phase);
  }

  /// Logs the focused part of a work phase that is ending early.
  void _bankWork() {
    final r = _run;
    if (r == null || r.phase != Phase.work || r.workElapsedMs < 1000) return;
    _log(
      FocusSessionLog(
        taskId: r.taskId,
        startedAt: r.workStartedAt,
        endedAt: _clock(),
        durationMs: r.workElapsedMs,
      ),
    );
  }

  void _log(FocusSessionLog s) {
    if (s.durationMs <= 0) return;
    store.addFocusSession(s);
  }

  void _set(RunSnapshot? r, {bool ticking = false, bool persist = true}) {
    _run = r;
    final now = _clock();
    if (!ticking) _lastTick = now;
    _timer?.cancel();
    _timer = r != null && r.running
        ? Timer.periodic(const Duration(seconds: 1), (_) => _tick())
        : null;
    notifyListeners();
    if (persist || (now - _lastSaved).abs() >= _saveIntervalMs) {
      _lastSaved = now;
      _save();
    }
  }

  Future<void> _save() async {
    final sp = await SharedPreferences.getInstance();
    final r = _run;
    if (r == null) {
      await sp.remove(_key);
    } else {
      await sp.setString(
        _key,
        jsonEncode({...r.toJson(), 'saved_at': _clock()}),
      );
    }
  }

  /// Focused time today, or on [taskId], from the logged sessions.
  int focusedMs({String? taskId, int? since}) => [
    for (final s in store.focusSessions)
      if ((taskId == null || s.taskId == taskId) &&
          (since == null || s.endedAt >= since))
        s.durationMs,
  ].fold(0, (a, b) => a + b);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

extension FocusSessionsStore on AppStore {
  void addFocusSession(FocusSessionLog s) {
    focusSessions.add(
      FocusSession(
        id: newId(),
        taskId: s.taskId,
        startedAt: s.startedAt,
        endedAt: s.endedAt,
        durationMs: s.durationMs,
        createdAt: now,
      ),
    );
    changed();
  }
}
