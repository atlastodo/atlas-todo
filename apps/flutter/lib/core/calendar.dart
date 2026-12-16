// Calendar layout helpers, ported from packages/todo-core/src/calendar.ts.
// Spec: spec/calendar.md. Tests: test/calendar_test.dart.

import 'format.dart' show capFirst, weekdaysShortSun0;
import '../data/models.dart';
import 'zoned_time.dart';

class DayCell {
  const DayCell({required this.date, required this.day, required this.inMonth});

  /// Midnight of the day in the viewing zone.
  final int date;
  final int day;
  final bool inMonth;
}

List<String> weekdayLabels(int weekStartsOn) => [
  for (var i = 0; i < 7; i++)
    capFirst(weekdaysShortSun0[(weekStartsOn % 7 + i) % 7]),
];

/// [month0] is 0-indexed; padded with neighbouring-month days so every row has 7 cells.
List<List<DayCell>> monthGrid(
  int year,
  int month0,
  int weekStartsOn, [
  TimeZoneRules? zone,
]) {
  final first = DateTime.utc(year, month0 + 1, 1);
  final daysInMonth = DateTime.utc(year, month0 + 2, 0).day;
  final offset =
      ((first.weekday % 7) - weekStartsOn % 7) %
      7; // leading days from the previous month
  final cellCount = ((offset + daysInMonth) / 7).ceil() * 7;
  final weeks = <List<DayCell>>[];
  for (var i = 0; i < cellCount; i++) {
    final d = DateTime.utc(year, month0 + 1, 1 - offset + i);
    if (i % 7 == 0) weeks.add([]);
    weeks.last.add(
      DayCell(
        date: makeInstant(d.year, d.month - 1, d.day, 0, 0, 0, zone),
        day: d.day,
        inMonth: d.month == month0 + 1 && d.year == year,
      ),
    );
  }
  return weeks;
}

List<DayCell> weekDays(int anchorMs, int weekStartsOn, [TimeZoneRules? zone]) {
  final anchorStart = startOfDay(anchorMs, zone);
  final back = (zonedParts(anchorStart, zone).weekday - weekStartsOn) % 7;
  final weekStart = addDays(anchorStart, -back, zone);
  return [
    for (var i = 0; i < 7; i++)
      () {
        final date = addDays(weekStart, i, zone);
        return DayCell(
          date: date,
          day: zonedParts(date, zone).day,
          inMonth: true,
        );
      }(),
  ];
}

/// ISO weeks are Monday-based whatever the week-start preference is.
int isoWeek(int ms, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  final date = DateTime.utc(p.year, p.month + 1, p.day);
  final thursday = date.add(Duration(days: 3 - (date.weekday - 1)));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  return 1 + (thursday.difference(jan1).inDays / 7).floor();
}

Map<int, List<Task>> tasksByDay(Iterable<Task> tasks, [TimeZoneRules? zone]) {
  final map = <int, List<Task>>{};
  for (final t in tasks) {
    if (t.isCompleted || t.dueAt == null) continue;
    map.putIfAbsent(startOfDay(t.dueAt!, zone), () => []).add(t);
  }
  return map;
}

bool isAllDayTask(int dueAt, [TimeZoneRules? zone]) {
  final p = zonedParts(dueAt, zone);
  return p.hour == 23 && p.minute == 59;
}

typedef TimedTaskInfo = ({
  Task task,
  int startHour,
  int startMinute,
  int durationMin,
});

({List<Task> allDay, List<TimedTaskInfo> timed}) partitionDayTasks(
  Iterable<Task> tasks, [
  TimeZoneRules? zone,
]) {
  final allDay = <Task>[];
  final timed = <TimedTaskInfo>[];
  for (final t in tasks) {
    if (t.dueAt == null) continue;
    if (isAllDayTask(t.dueAt!, zone)) {
      allDay.add(t);
    } else {
      final p = zonedParts(t.dueAt!, zone);
      final est = t.estimateMin;
      timed.add((
        task: t,
        startHour: p.hour,
        startMinute: p.minute,
        durationMin: est != null && est > 0 ? est : 30,
      ));
    }
  }
  timed.sort(
    (a, b) => (a.startHour * 60 + a.startMinute).compareTo(
      b.startHour * 60 + b.startMinute,
    ),
  );
  return (allDay: allDay, timed: timed);
}
