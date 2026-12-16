# Habits

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/HabitsScreen.tsx`, `HabitDetailScreen.tsx`, `ui/HabitWeekStrip.tsx`, `ui/AddHabitSheet.tsx`,
`ui/HabitGoalEditor.tsx`, `ui/HabitMonthCalendar.tsx`, `hooks/useHabitCheckins.ts`, screenshot `docs/screenshots/habits.png`;
core `habits.ts`. Flutter: `lib/core/habits.dart` (tests `test/habits_test.dart`), `lib/ui/screens/habits.dart`.

## Engine

- **H-E-1** Goals: **daily** (on chosen weekdays, empty = every day), **weekly** (N per week, aligned to the
  week start), **interval** (once every N days, blocks tiled from creation).
- **H-E-2** Each goal is a series of periods wanting `target` check-ins; skipped days lower the target; a period
  whose target reaches 0 is excluded and bridges the streak.
- **H-E-3** Streak: consecutive met periods ending now; an unfinished current period neither counts nor breaks it.
- **H-E-4** Schedule edits are versioned (`schedule_history`) so the past is judged by the rules then in force.
- **H-E-5** Strength: Loop Habit Tracker's exponential average.

## Screen

- **H-1** Segmented **Today | Yesterday** (back-fill yesterday) and **Due | All** (Due: only habits active on
  the shown day, `isActiveToday`).
- **H-2** Dashed buttons **Add habit** and **New group**.
- **H-3** A card per habit: a large round check in the habit colour (filled when done that day), `#` icon + name,
  a flame with the streak ("4 days"/"1 week" by goal), progress "1 of 1" for the current period.
- **H-4** Week strip: the last 7 days ending on the shown day, weekday initials above, numbered circles:
  done = filled habit colour, missed = grey fill, skipped = dashed ring, open = empty ring, shown day = accent ring.
- **H-5** Tapping the check or a circle cycles that day: clear → done → skip → clear, with an Undo toast.
- **H-6** Card menu (⋮): Edit, Archive, Delete; reorder by drag in "All". On phones the menu opens
  as a grouped bottom action sheet (N-8b), and holding a card uses the two-stage hold of N-8c (move
  after arming to reorder in "All", or hold still to open its actions while held).
- **H-7** Legend under the list: Done, Missed, Skipped, Not done yet, Today.
- **H-8** Add/Edit sheet: name, colour, goal (daily weekdays / N per week / every N days), notes.
- **H-9** Opening a habit shows a detail page: current and best streak, completion rate, total, a month calendar,
  a strength chart.
- **H-10** Groups (routines) contain habits and never nest. A group's day is met when every member that owed a
  check-in that day got one (`habitGroupDays`); it has one streak, and its row reads "1 of 2 today". Groups
  collapse; a habit moves in and out from its menu; deleting a group offers Undo and moves it
  to the trash with its members (L-6). A habit can carry **steps**,
  shown on its card as a numbered list.
- **H-12** `h` opens the whole Habits screen over the current one (a centred dialog on wide
  windows, a tall sheet on phones); Esc, the backdrop, ✕ or a pull down close it. Opening a habit
  closes it and shows the habit. Nothing opens while habits are off.
- **H-13** On phones, holding the `+` button (300 ms) slides a Habits button up out of it: slide onto
  it and let go to open H-12's sheet; let go elsewhere and it stays out to be tapped; tapping `+` or
  anywhere else puts it away without adding a task. Screen readers get "Open habits" as an action.
  Until the hold is used once, a tip just above `+` (in the hidden Habits button's place) says so (tapping the tip hides it for good). With
  habits off, `+` is a plain add button. (The original's desktop toast teaching `H` is not ported.)
- **H-14** A routine opens its own page (tap its card's name, or the palette): current and best
  streak, the 90-day rate, "n of m done today", and when it last broke and which habits broke it
  ("Never broken" otherwise); each member's 90-day rate, worst first; the members in the routine's
  order with their streaks, to open or take out (✕); "Add a habit to the routine"; rename and
  archive.
- **H-16** A routine's members sit under it at full card width (only a slight indent, so nothing
  is cut off on a phone), each marked by a vertical bar in the routine's colour down its left
  side (`habits_screen_test`).
- **H-15** In "All", the long-press drag (H-6) also crosses a routine's edge: a habit dropped among a
  routine's members joins it there; a member dropped among the top-level rows leaves its routine.
  A toast says which. Routines never nest (`habit_drag_test`).

Checklist: ✅ H-E-1…5 · ✅ H-1…9 (tests: test/habits_screen_test.dart) · ✅ H-10 (core `habit_groups.dart`, tests `habit_groups_test`) · ✅ H-12 (`shortcuts_test`) · ✅ H-13 (`habits_fab_test`) · ✅ H-15 · ✅ H-16 · ✅ H-14 (`routine_detail_test`) · ✅ HR-1 (`reminders_test`).

- **HR-1** A habit can have a daily reminder time (editor → Daily reminder). It nudges on
  scheduled days only, in the app's time zone, a week ahead, and not on a day already recorded
  (done or skipped) or in a period whose goal is met. On Android, iOS and macOS nudges are booked
  with the OS; on desktop and web, the running app polls and announces due nudges (just like RM-3).
  Synced as the habit's `reminder_time`.
