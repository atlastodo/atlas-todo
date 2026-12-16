// Ported from packages/todo-core/src/quickSchedule.test.ts.

import 'package:atlas/core/quick_schedule.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

void main() {
  const utc = UtcZone();
  final now = DateTime.utc(
    2026,
    7,
    7,
    8,
    30,
  ).millisecondsSinceEpoch; // a Tuesday
  int u(int y, int m, int d, [int h = 0, int min = 0]) =>
      DateTime.utc(y, m, d, h, min).millisecondsSinceEpoch;

  test('offers today, tomorrow, this weekend and next week in order', () {
    expect(
      quickScheduleOptions(now, utc).map((o) => o.key),
      QuickScheduleKey.values,
    );
  });

  test('lands each option at 23:59 of its day', () {
    final o = quickScheduleOptions(now, utc);
    expect(o[0].dueAt, u(2026, 7, 7, 23, 59));
    expect(o[1].dueAt, u(2026, 7, 8, 23, 59));
    expect(o[3].dueAt, u(2026, 7, 14, 23, 59));
  });

  group('the weekend option', () {
    int weekendOffset(int now, [TimeZoneRules zone = utc]) => dayOffset(
      quickScheduleOptions(
        now,
        zone,
      ).firstWhere((o) => o.key == QuickScheduleKey.weekend).dueAt,
      now,
      zone,
    );
    test(
      'points at the coming Saturday from a weekday',
      () => expect(weekendOffset(now), 4),
    );
    test('means today once the weekend has started', () {
      expect(weekendOffset(u(2026, 7, 11, 9, 30)), 0);
      expect(weekendOffset(u(2026, 7, 12, 9, 30)), 0);
    });
    test('reads the weekday in the given zone', () {
      final fridayEvening = u(2026, 7, 10, 21);
      expect(weekendOffset(fridayEvening, zone('Europe/Copenhagen')), 1);
      expect(weekendOffset(fridayEvening, zone('Pacific/Auckland')), 0);
    });
  });
}
