// Display formatting (in the app's language, L10N-2), the role packages/todo-core/src/format.ts plays with `Intl`.

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart';

import 'strings.dart';

import 'zoned_time.dart';

const _monthsShortEn = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _monthsLongEn = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _weekdaysShortEn = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const _weekdaysLongEn = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

/// L10N-2: month and weekday names in the app's language (intl's tables; English as written here).
DateSymbols? _symbols() {
  final lang = Strings.language;
  if (lang == 'en') return null;
  _locale(lang);
  return dateTimeSymbolMap()[lang];
}

String _bare(String s) => s.endsWith('.') ? s.substring(0, s.length - 1) : s;

// L10N-2: names keep their language's own case ("december" in Danish, "Dezember" in German); a
// label that starts with one capitalises its first letter ([capFirst]).

/// Jan … Dec as written after a day ("9 dec"), in the app's language.
List<String> get monthsShort =>
    _symbols()?.SHORTMONTHS.map(_bare).toList() ?? _monthsShortEn;

/// January … December as written after a day ("9 december", Polish "9 grudnia").
List<String> get monthsLong => _symbols()?.MONTHS.toList() ?? _monthsLongEn;

/// A month named on its own, as a heading: "December", "Grudzień".
List<String> get monthsHeading =>
    _symbols()?.STANDALONEMONTHS.map(capFirst).toList() ?? _monthsLongEn;

/// Sun … Sat, in the app's language.
List<String> get weekdaysShortSun0 =>
    _symbols()?.STANDALONESHORTWEEKDAYS.map(_bare).toList() ?? _weekdaysShortEn;

/// Sunday … Saturday, in the app's language.
List<String> get weekdaysLongSun0 =>
    _symbols()?.STANDALONEWEEKDAYS.toList() ?? _weekdaysLongEn;

/// The text with its first letter capitalised: for a label that starts with a name.
String capFirst(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Whether times render as 24h ("14:00") or 12h ("2:00 PM"). Set from preferences (Time format:
/// Auto follows the device clock).
bool use24h = true;

/// SE-4: the region format (a BCP-47 tag such as `en-US`), or null for this app's own English
/// format ("8 Oct"). Drives day/month order and month names.
String? region;

/// SE-4: Date format: `auto`, `short`, `medium` or `long`, for full dates.
String dateFormat = 'auto';

/// The regions Settings offers, after todo-core's regions.ts.
const regionOptions = <(String, String)>[
  ('en-US', 'United States (en-US)'),
  ('en-GB', 'United Kingdom (en-GB)'),
  ('en-CA', 'Canada (en-CA)'),
  ('en-AU', 'Australia (en-AU)'),
  ('en-IE', 'Ireland (en-IE)'),
  ('da-DK', 'Denmark (da-DK)'),
  ('de-DE', 'Germany (de-DE)'),
  ('fr-FR', 'France (fr-FR)'),
  ('es-ES', 'Spain (es-ES)'),
  ('it-IT', 'Italy (it-IT)'),
  ('nl-NL', 'Netherlands (nl-NL)'),
  ('sv-SE', 'Sweden (sv-SE)'),
  ('nb-NO', 'Norway (nb-NO)'),
  ('pt-BR', 'Brazil (pt-BR)'),
  ('ja-JP', 'Japan (ja-JP)'),
];

bool _intlReady = false;
String _locale(String tag) {
  if (!_intlReady) {
    initializeDateFormatting(); // the bundled data: in memory at once
    _intlReady = true;
  }
  final l = tag.replaceAll('-', '_');
  return DateFormat.localeExists(l) ? l : l.split('_').first;
}

DateTime _wall(int ms, TimeZoneRules? zone) {
  final p = zonedParts(ms, zone);
  return DateTime(p.year, p.month + 1, p.day, p.hour, p.minute);
}

/// A full date in the Date format and region: Short `10/8/26`, Medium `Oct 8, 2026`, Long
/// `October 8, 2026` (en-US). Auto is Medium.
String formatDateStyled(
  int ms, {
  TimeZoneRules? zone,
  String? style,
  String? locale,
}) {
  final st = style ?? dateFormat;
  final tag = locale ?? region;
  if (tag == null && (st == 'auto' || st == 'medium')) {
    final p = zonedParts(ms, zone);
    return '${p.day} ${monthsShort[p.month]} ${p.year}';
  }
  final l = _locale(tag ?? 'en-GB');
  final d = _wall(ms, zone);
  return switch (st) {
    'short' => DateFormat.yMd(l).format(d),
    'long' => DateFormat.yMMMMd(l).format(d),
    _ => DateFormat.yMMMd(l).format(d),
  };
}

String formatTime(int ms, {TimeZoneRules? zone}) {
  final p = zonedParts(ms, zone);
  final mm = '${p.minute}'.padLeft(2, '0');
  if (use24h) return '${p.hour}:$mm';
  final h = p.hour % 12 == 0 ? 12 : p.hour % 12;
  return '$h:$mm ${p.hour < 12 ? 'AM' : 'PM'}';
}

/// "8 Oct" or "8 Oct, 20:00"; an all-day (23:59) due shows the date only.
String formatDue(int ms, {TimeZoneRules? zone, bool? withTime}) {
  final date = _dayMonth(ms, zone);
  final timed = withTime ?? !isAllDay(ms, zone);
  return timed ? '$date, ${formatTime(ms, zone: zone)}' : date;
}

/// Relative where it helps: "Today", "Tomorrow", "Yesterday", "Friday", else "8 Oct" (+ year when not this year).
/// Relative labels ("Today", "Tomorrow") instead of dates; follows the Smart dates preference.
bool smartDates = true;

/// `Sat 11 Oct`.
String formatDayHeadingShort(int ms, {TimeZoneRules? zone}) {
  final p = zonedParts(ms, zone);
  return capFirst(
    '${weekdaysShortSun0[p.weekday]} ${p.day} ${monthsShort[p.month]}',
  );
}

String formatDueRelative(int ms, int now, {TimeZoneRules? zone}) {
  if (!smartDates) return formatDue(ms, zone: zone);
  final off = dayOffset(ms, now, zone);
  final p = zonedParts(ms, zone);
  final String date;
  if (off == 0) {
    date = tr('Today');
  } else if (off == 1) {
    date = tr('Tomorrow');
  } else if (off == -1) {
    date = tr('Yesterday');
  } else if (off > 1 && off < 7) {
    date = capFirst(weekdaysLongSun0[p.weekday]);
  } else {
    final n = zonedParts(now, zone);
    final tag = region;
    date = tag == null || p.year != n.year
        ? (tag == null
              ? '${p.day} ${monthsShort[p.month]}${p.year != n.year ? ' ${p.year}' : ''}'
              : DateFormat.yMMMd(_locale(tag)).format(_wall(ms, zone)))
        : _dayMonth(ms, zone);
  }
  return isAllDay(ms, zone) ? date : '$date, ${formatTime(ms, zone: zone)}';
}

String formatDateLong(int ms, {TimeZoneRules? zone}) =>
    formatDateStyled(ms, zone: zone);

/// "8 Oct", or the region's order and month names ("Oct 8").
String _dayMonth(int ms, TimeZoneRules? zone) {
  final tag = region;
  if (tag == null) {
    final p = zonedParts(ms, zone);
    return '${p.day} ${monthsShort[p.month]}';
  }
  return DateFormat.MMMd(_locale(tag)).format(_wall(ms, zone));
}

String formatDayHeading(int ms, int now, {TimeZoneRules? zone}) {
  final p = zonedParts(ms, zone);
  final off = dayOffset(ms, now, zone);
  final base = capFirst(
    '${weekdaysShortSun0[p.weekday]} ${p.day} ${monthsShort[p.month]}',
  );
  if (off == 0) return '${tr('Today')} · $base';
  if (off == 1) return '${tr('Tomorrow')} · $base';
  return base;
}

/// L-3: the heading of a month in Upcoming, which lists the coming week's days on their own: the
/// month that week ends in has only its rest left, "Rest of December"; a later one is "January".
String formatUpcomingMonth(int ms, int now, {TimeZoneRules? zone}) {
  final p = zonedParts(ms, zone);
  final weekEnd = zonedParts(addDays(now, 7, zone), zone);
  final name = p.year == weekEnd.year && p.month == weekEnd.month
      ? capFirst(tr('Rest of {{month}}', {'month': monthsLong[p.month]}))
      : monthsHeading[p.month];
  return p.year == zonedParts(now, zone).year ? name : '$name ${p.year}';
}
