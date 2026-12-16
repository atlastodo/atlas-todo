// Port of packages/todo-core/src/zonedTime.ts (Atlas Todo, AGPL-3.0-only).
//
// Timezone-aware day-boundary math. Instead of `Intl`, a zone is anything that can tell the UTC
// offset in force at an instant ([TimeZoneRules]); the app uses the device zone, tests use IANA
// zones from package:timezone.

const int dayMs = 86400000;
const int maxDateMs = 8640000000000000;
const int _gapProbeMs = dayMs;

const int defaultDueHour = 23;
const int defaultDueMinute = 59;

abstract class TimeZoneRules {
  const TimeZoneRules();

  /// Offset of the wall clock from UTC (ms) in force at the instant [utcMs].
  int offsetAt(int utcMs);

  /// The zone used when none is passed. The app leaves it at the device zone.
  static TimeZoneRules current = const LocalZone();
}

class UtcZone extends TimeZoneRules {
  const UtcZone();
  @override
  int offsetAt(int utcMs) => 0;
}

class LocalZone extends TimeZoneRules {
  const LocalZone();
  @override
  int offsetAt(int utcMs) =>
      DateTime.fromMillisecondsSinceEpoch(utcMs).timeZoneOffset.inMilliseconds;
}

class ZonedParts {
  const ZonedParts(
    this.year,
    this.month,
    this.day,
    this.hour,
    this.minute,
    this.second,
    this.weekday,
  );
  final int year;

  /// 0-indexed, as in the TypeScript original.
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int second;

  /// Sunday = 0.
  final int weekday;
}

TimeZoneRules _z(TimeZoneRules? zone) => zone ?? TimeZoneRules.current;

/// `Date.UTC` with JS overflow semantics (month 12 is next January, day 0 the previous month's last).
int utcMs(
  int year,
  int month0,
  int day, [
  int hour = 0,
  int minute = 0,
  int second = 0,
]) => DateTime.utc(
  year,
  month0 + 1,
  day,
  hour,
  minute,
  second,
).millisecondsSinceEpoch;

ZonedParts zonedParts(int ms, [TimeZoneRules? zone]) {
  final z = _z(zone);
  final d = DateTime.fromMillisecondsSinceEpoch(
    ms + z.offsetAt(ms),
    isUtc: true,
  );
  return ZonedParts(
    d.year,
    d.month - 1,
    d.day,
    d.hour,
    d.minute,
    d.second,
    d.weekday % 7,
  );
}

int _offsetMs(int ms, TimeZoneRules zone) {
  final p = zonedParts(ms, zone);
  return utcMs(p.year, p.month, p.day, p.hour, p.minute, p.second) - ms;
}

/// The inverse of [zonedParts]. A wall time skipped by a DST gap resolves forward by the gap's
/// length, as RFC 5545 does (02:30 on a spring-forward night is 03:30).
int makeInstant(
  int year,
  int month0,
  int day,
  int hour,
  int minute,
  int second, [
  TimeZoneRules? zone,
]) {
  final tz = _z(zone);
  final utcGuess = utcMs(year, month0, day, hour, minute, second);
  final offset = _offsetMs(utcGuess, tz);
  var instant = utcGuess - offset;
  final offset2 = _offsetMs(instant, tz);
  if (offset2 != offset) instant = utcGuess - offset2;
  if (_offsetMs(instant, tz) == utcGuess - instant) return instant;
  final before = _offsetMs(instant - _gapProbeMs, tz);
  final forward = utcGuess - before;
  return forward > instant ? forward : instant;
}

int startOfDay(int ms, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  return makeInstant(p.year, p.month, p.day, 0, 0, 0, zone);
}

int endOfDay(int ms, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  return makeInstant(
    p.year,
    p.month,
    p.day,
    defaultDueHour,
    defaultDueMinute,
    0,
    zone,
  );
}

String dayKey(int ms, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  return '${p.year}-${'${p.month + 1}'.padLeft(2, '0')}-${'${p.day}'.padLeft(2, '0')}';
}

/// Calendar days from [now]'s day to [due]'s day (0 today, 1 tomorrow, -1 yesterday).
int dayOffset(int due, int now, [TimeZoneRules? zone]) =>
    ((startOfDay(due, zone) - startOfDay(now, zone)) / dayMs).round();

int addDays(int ms, int n, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  return makeInstant(p.year, p.month, p.day + n, 0, 0, 0, zone);
}

/// [ms] moved by the days between [fromDue] and [toDue], at the same time of day (a task's start
/// and reminders, when its due date moves to the next occurrence).
int shiftWithDue(int ms, int fromDue, int toDue, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  final days = dayOffset(toDue, fromDue, zone);
  return makeInstant(
        p.year,
        p.month,
        p.day + days,
        p.hour,
        p.minute,
        p.second,
        zone,
      ) +
      ms % 1000;
}

bool isAllDay(int dueAt, [TimeZoneRules? zone]) {
  final p = zonedParts(dueAt, zone);
  return p.hour == defaultDueHour && p.minute == defaultDueMinute;
}

/// TZ-1: [ms] as a wall clock in [zone] (the app's by default), for a date or time picker: a
/// `DateTime` whose fields are that zone's year, month, day, hour and minute.
DateTime wallClockOf(int ms, [TimeZoneRules? zone]) {
  final p = zonedParts(ms, zone);
  return DateTime(p.year, p.month + 1, p.day, p.hour, p.minute);
}

/// TZ-1: the instant a picked wall clock (its date, and [hour]:[minute]) names in [zone].
int instantOfWallClock(
  DateTime day,
  int hour,
  int minute, [
  TimeZoneRules? zone,
]) => makeInstant(day.year, day.month - 1, day.day, hour, minute, 0, zone);
