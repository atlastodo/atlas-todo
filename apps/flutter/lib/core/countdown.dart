// Countdown maths on absolute instants (todo-core's countdown.ts): a physical duration, so time
// zones and DST never stretch it.

import 'strings.dart';
import 'zoned_time.dart';

const _minute = 60000, _hour = 60 * _minute, _day = 24 * _hour;

class Countdown {
  const Countdown(
    this.remaining,
    this.days,
    this.hours,
    this.minutes,
    this.seconds,
  );
  final int remaining;
  final int days, hours, minutes, seconds;
  bool get overdue => remaining < 0;

  /// The two most significant units: "3d 4h", "2h 5m", "5m 12s", "9s".
  String get magnitude => days > 0
      ? '${days}d ${hours}h'
      : hours > 0
      ? '${hours}h ${minutes}m'
      : minutes > 0
      ? '${minutes}m ${seconds}s'
      : '${seconds}s';

  String get label => remaining == 0
      ? tr('Due now')
      : (overdue ? tr('Overdue by {{time}}', {'time': magnitude}) : magnitude);
}

Countdown countdownTo(int target, int now) {
  final remaining = target - now;
  final a = remaining.abs();
  return Countdown(
    remaining,
    a ~/ _day,
    (a % _day) ~/ _hour,
    (a % _hour) ~/ _minute,
    (a % _minute) ~/ 1000,
  );
}

enum CountdownPreset { weekend, monthEnd, yearEnd }

/// The synced name of a preset (`weekend`, `month_end`, `year_end`).
String presetId(CountdownPreset p) => switch (p) {
  CountdownPreset.weekend => 'weekend',
  CountdownPreset.monthEnd => 'month_end',
  CountdownPreset.yearEnd => 'year_end',
};

String presetLabel(CountdownPreset p) => switch (p) {
  CountdownPreset.weekend => tr('The weekend'),
  CountdownPreset.monthEnd => tr('End of the month'),
  CountdownPreset.yearEnd => tr('End of the year'),
};

/// Strictly future: the coming Saturday 00:00 (a week on, on a Saturday), the 1st of next month, or
/// next 1 January, all at 00:00 in [zone].
int presetTarget(CountdownPreset id, int now, [TimeZoneRules? zone]) {
  final p = zonedParts(now, zone);
  switch (id) {
    case CountdownPreset.weekend:
      final d = (6 - p.weekday + 7) % 7;
      return startOfDay(addDays(now, d == 0 ? 7 : d, zone), zone);
    case CountdownPreset.monthEnd:
      return makeInstant(p.year, p.month + 1, 1, 0, 0, 0, zone);
    case CountdownPreset.yearEnd:
      return makeInstant(p.year + 1, 0, 1, 0, 0, 0, zone);
  }
}
