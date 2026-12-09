// Ported from todo-core's countdown.test.ts.

import 'package:atlas/core/countdown.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zones.dart';

const day = 86400000, hour = 3600000, minute = 60000;

void main() {
  group('countdownTo', () {
    test(
      'breaks a future duration into d/h/m/s and labels the two top units',
      () {
        final c = countdownTo(3 * day + 4 * hour + 5 * minute + 6000, 0);
        expect(c.overdue, isFalse);
        expect([c.days, c.hours, c.minutes, c.seconds], [3, 4, 5, 6]);
        expect(c.label, '3d 4h');
      },
    );
    test('shows hours+minutes under a day, minutes+seconds under an hour', () {
      expect(countdownTo(2 * hour + 5 * minute, 0).label, '2h 5m');
      expect(countdownTo(5 * minute + 12000, 0).label, '5m 12s');
      expect(countdownTo(9000, 0).label, '9s');
    });
    test('marks and labels overdue distinctly', () {
      final c = countdownTo(0, day + 3 * hour);
      expect(c.overdue, isTrue);
      expect(c.remaining, -(day + 3 * hour));
      expect([c.days, c.hours], [1, 3]);
      expect(c.label, 'Overdue by 1d 3h');
    });
    test("says 'Due now' at exactly the target instant", () {
      final c = countdownTo(1000, 1000);
      expect(c.overdue, isFalse);
      expect(c.remaining, 0);
      expect(c.label, 'Due now');
    });
    test(
      'reports true elapsed duration across a spring-forward DST boundary',
      () {
        final now = DateTime.parse('2026-03-07T12:00:00-05:00')
            .millisecondsSinceEpoch;
        final target = DateTime.parse('2026-03-09T12:00:00-04:00')
            .millisecondsSinceEpoch;
        final c = countdownTo(target, now);
        expect(c.remaining, 47 * hour);
        expect(c.label, '1d 23h');
      },
    );
  });

  group('presetTarget', () {
    final tz = zone('Europe/Copenhagen');
    final friday = DateTime.parse('2026-06-05T10:00:00+02:00')
        .millisecondsSinceEpoch;
    List<int> parts(int ms, TimeZoneRules z) {
      final p = zonedParts(ms, z);
      return [p.year, p.month, p.day, p.hour, p.minute];
    }

    test('weekend targets the coming Saturday midnight', () {
      final t = presetTarget(CountdownPreset.weekend, friday, tz);
      expect(zonedParts(t, tz).weekday, 6);
      expect(parts(t, tz), [2026, 5, 6, 0, 0]);
    });
    test('weekend jumps a full week when today is already Saturday', () {
      final saturday = DateTime.parse('2026-06-06T10:00:00+02:00')
          .millisecondsSinceEpoch;
      final p = zonedParts(
        presetTarget(CountdownPreset.weekend, saturday, tz),
        tz,
      );
      expect(p.weekday, 6);
      expect(p.day, 13);
    });
    test('month_end targets 00:00 on the first of next month', () {
      expect(
        parts(
          presetTarget(CountdownPreset.monthEnd, friday, tz),
          tz,
        ).sublist(0, 4),
        [2026, 6, 1, 0],
      );
    });
    test('year_end targets next Jan 1 00:00', () {
      expect(
        parts(
          presetTarget(CountdownPreset.yearEnd, friday, tz),
          tz,
        ).sublist(0, 4),
        [2027, 0, 1, 0],
      );
    });
    test(
      'stays correct across a DST boundary (America/New_York spring forward)',
      () {
        final nz = zone('America/New_York');
        final beforeDst = DateTime.parse('2026-03-01T12:00:00-05:00')
            .millisecondsSinceEpoch;
        expect(
          parts(
            presetTarget(CountdownPreset.monthEnd, beforeDst, nz),
            nz,
          ).sublist(0, 4),
          [2026, 3, 1, 0],
        );
      },
    );
  });
}
