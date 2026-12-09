# Calendar

Source: `screens/CalendarScreen.tsx`, screenshot `docs/screenshots/calendar.png`; core `calendar.ts`.
Flutter: `lib/core/calendar.dart` (tests `test/calendar_test.dart`), `lib/ui/screens/calendar.dart`.

- **C-1** Header: ‹ › arrows and the month name ("October 2026"), a **Month | Week** segmented control.
- **C-2** Month view: weekday labels from the week-start preference; ISO week numbers in a left column (setting);
  days outside the month greyed; today's number in an accent circle.
- **C-3** Each day shows up to 3 task chips (accent-tinted, ellipsised), then `+N`.
- **C-4** Tapping a day selects it; tapping a chip opens the task. Dropping a chip on another day moves its due
  date to that day, keeping the time.
- **C-5** Below the grid, **Agenda**: the selected day's (default: from today) open tasks with their due time,
  date-ordered.
- **C-6** Week view: 7 day columns; all-day tasks on top, timed tasks as blocks by start time and estimate
  (default 30 min) on an hour grid (`partitionDayTasks`).
- **C-8** Dated subtasks show on the calendar like any other dated task.
- **C-9** A horizontal swipe on the grid steps to the previous / next month or week, sliding that way.
- **C-7** Phones: the grid shrinks to dots per day and the agenda carries the detail.

Checklist: ✅ C-1…9 (C-8/9: test/batch1_lists_test.dart) (tests: test/calendar_screen_test.dart, ported from CalendarScreen.test.tsx; move mode by
long-press everywhere, mouse drag on wide screens)
