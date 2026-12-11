# Time

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `packages/todo-core/src/zonedTime.ts`, `format.ts`. Flutter: `lib/core/zoned_time.dart`, `lib/core/format.dart`.

- **TM-1** Every day boundary is computed in a zone (`TimeZoneRules`); the app uses the device zone, tests use IANA zones.
- **TM-2** A due date at 23:59 local is an *all-day* due date. "Today", "Tomorrow" and the other quick targets all write 23:59.
- **TM-3** `dayOffset(due, now)` counts calendar days, not 24 h spans (DST-safe).
- **TM-4** Overdue means `due < now` (an all-day task becomes overdue after 23:59).
- **TM-5** Dates format as `8 Oct`, `8 Oct, 20:00`; with the 12-hour preference `8 Oct, 8:00 PM`.
- **TM-6** Relative labels: Today, Tomorrow, Yesterday, weekday name within the week, else the date.

Status: ✅ (vectors in `test/vectors_test.dart`).
