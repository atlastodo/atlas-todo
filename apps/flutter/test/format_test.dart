// SE-4: time format, date format and region format.

import 'package:atlas/core/format.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 8 Oct 2026, 14:30 in UTC.
  final ms = DateTime.utc(2026, 10, 8, 14, 30).millisecondsSinceEpoch;
  final now = DateTime.utc(2026, 9, 1, 12).millisecondsSinceEpoch;
  const utc = UtcZone();

  tearDown(() {
    region = null;
    dateFormat = 'auto';
    use24h = true;
  });

  test('the app default stays "8 Oct"', () {
    expect(formatDue(ms, zone: utc), '8 Oct, 14:30');
    expect(formatDateLong(ms, zone: utc), '8 Oct 2026');
  });

  test('a region orders day and month and names the months', () {
    region = 'en-US';
    expect(formatDue(ms, zone: utc, withTime: false), 'Oct 8');
    expect(formatDueRelative(ms, now, zone: utc), startsWith('Oct 8'));
    expect(formatDateStyled(ms, zone: utc, style: 'short'), '10/8/2026');
    expect(formatDateStyled(ms, zone: utc, style: 'long'), 'October 8, 2026');
    region = 'de-DE';
    expect(formatDateStyled(ms, zone: utc, style: 'long'), '8. Oktober 2026');
    expect(formatDateStyled(ms, zone: utc, style: 'short'), '8.10.2026');
  });

  test('the date format applies to full dates', () {
    region = 'en-GB';
    dateFormat = 'long';
    expect(formatDateLong(ms, zone: utc), '8 October 2026');
    dateFormat = 'short';
    expect(formatDateLong(ms, zone: utc), '08/10/2026');
  });

  test('time format: 12h, 24h, and the old use_24h flag migrates', () {
    use24h = false;
    expect(formatTime(ms, zone: utc), '2:30 PM');
    final p = Preferences()..readJson({'use_24h': false});
    expect(p.timeFormat, '12h');
    expect((Preferences()..readJson({})).timeFormat, '24h');
    expect(
      (Preferences()..readJson({
            'time_format': 'auto',
            'date_format': 'long',
            'region': 'en-US',
          }))
          .toJson(),
      allOf(
        containsPair('time_format', 'auto'),
        containsPair('date_format', 'long'),
        containsPair('region', 'en-US'),
      ),
    );
  });

  test(
    'L-3: the month the coming week ends in is "Rest of …", later ones whole',
    () {
      int at(int y, int m, int d) =>
          DateTime.utc(y, m, d, 12).millisecondsSinceEpoch;
      String heading(int due, int today) =>
          formatUpcomingMonth(due, today, zone: utc);
      expect(heading(at(2026, 12, 27), at(2026, 12, 16)), 'Rest of December');
      expect(heading(at(2027, 1, 5), at(2026, 12, 16)), 'January 2027');
      // The week ends on 30 November: all of December is still ahead.
      expect(heading(at(2026, 12, 3), at(2026, 11, 23)), 'December');
      // It runs into January, whose first days are listed on their own.
      expect(heading(at(2027, 1, 9), at(2026, 12, 28)), 'Rest of January 2027');
    },
  );
}
