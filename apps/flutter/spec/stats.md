# Stats

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/StatsScreen.tsx`, `ui/BarChart.tsx`, `ui/BreakdownRow.tsx`, screenshot `docs/screenshots/stats.png`;
core `stats.ts`. Flutter: `lib/core/stats.dart` (tests `test/stats_test.dart`), `lib/ui/screens/stats.dart`.

- **S-1** Range chips: **7 days | 30 days | 90 days** (default 30).
- **S-2** Stat cards: completed in the range (green check), current streak in days (`completedStreak`, flame),
  and a third card (the original: focused time; here: best habit streak, since focus is out of scope).
- **S-3** "COMPLETED PER DAY": a bar chart over the range (`completionsByDay`); for 90 days per week
  (`completionsByWeek`). "Peak N" top-right, the first date bottom-left, "Today" bottom-right.
- **S-4** "BY PROJECT": bars per project (`completionsByProject`) in the project colour, count on the right; Inbox for none.
- **S-5** "HABITS": per habit, check-ins in the range as a bar in the habit colour.
- **S-6** Before the first completed task, a hint under the range chips says "No completed tasks
  yet."; the cards and charts stay. Test: `stats_screen_test`.

Checklist: ✅ S-1…6 (tests: test/stats_screen_test.dart, ported from StatsScreen.test.tsx)

## Countdowns

- **CD-1** Countdowns (a feature toggle in Settings → Features, on by default; `countdowns_enabled`)
  is a view in the sidebar, phone menu and palette. Preset chips (The weekend, End of the month,
  End of the year) turn on live cards, kept in `default_countdowns` in the order turned on. Each
  card names its target (coming Saturday 00:00, the 1st of next month, next 1 January) and counts
  down each second in its two top units ("3d 4h", "5m 12s"); ✕ removes it. Turning a feature off
  leaves its open view for Today. Core `countdown.dart` (ported with `countdown.test.ts`); tests
  `countdown_test`, `countdowns_screen_test`.

## Focus timer

- **FO-1** Focus (feature toggle "Focus timer & time tracking", `focus_enabled`; phase lengths and
  long-break cadence in Settings → Features, `pomodoro_*`) is a view in the sidebar, menu and
  palette: a task picker (or No task), the mm:ss clock, Start / Pause / Resume / Skip phase / Stop,
  "n of 4 until a long break", and today's focused time. Every phase starts on a tap; when a clock
  runs out the next phase waits ("Short break · ready"). Core `pomodoro.dart` (ported with its tests).
- **FO-2** While a run exists and Focus is not showing, a floating bar shows the clock and task, with
  pause/resume; tapping it opens Focus. The run is kept on the device and recomputed on launch
  (`rehydrateRun`: at most one phase completes while closed).
- **FO-3** A work phase that ends, is skipped or is stopped logs a synced `focus_session` with the
  time actually focused. Task menus offer Start focus; task detail shows tracked time against the
  estimate; Stats shows focused time for the period. Tests `pomodoro_test`, `focus_test`.
- **FO-4** When a running phase's clock runs out, a short chime plays (`assets/sounds/chime.wav`,
  AI-generated for 0.1: `assets/sounds/README.md`), unless Settings → Features → **Chime** ("Play a sound when a focus
  phase ends", synced `focus_sound_enabled`, on by default) is off. Skipping or stopping a phase,
  and a phase that ran out while the app was closed, play nothing. A sound that cannot play (no
  audio device, a browser without a tap yet) never stops the timer. It plays through audioplayers
  (GStreamer on Linux). Test `focus_test`.
