// Port of packages/todo-core/src/recurrence.ts (Atlas Todo, AGPL-3.0-only).
//
// A compact RRULE subset, e.g. `FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE`, plus non-standard
// `MODE=COMPLETION` (next occurrence based on the completion time). The engine steps wall-clock
// dates and keeps the time of day, so "every day at 23:59" does not drift across DST.

import 'format.dart' show weekdaysShortSun0;
import 'strings.dart';
import 'zoned_time.dart';

enum Freq { daily, weekly, monthly, yearly }

enum RecurMode { onSchedule, afterCompletion }

class TimeOfDay2 {
  const TimeOfDay2(this.hour, this.minute);
  final int hour;
  final int minute;
}

class Rule {
  const Rule({
    required this.freq,
    this.interval = 1,
    this.byday = const [],
    this.bymonthday,
    this.mode = RecurMode.onSchedule,
    this.at,
  });
  final Freq freq;
  final int interval;

  /// Monday = 0.
  final List<int> byday;
  final int? bymonthday;
  final RecurMode mode;
  final TimeOfDay2? at;

  Rule copyWith({
    Freq? freq,
    int? interval,
    List<int>? byday,
    Object? bymonthday = _keep,
    RecurMode? mode,
    Object? at = _keep,
  }) => Rule(
    freq: freq ?? this.freq,
    interval: interval ?? this.interval,
    byday: byday ?? this.byday,
    bymonthday: identical(bymonthday, _keep)
        ? this.bymonthday
        : bymonthday as int?,
    mode: mode ?? this.mode,
    at: identical(at, _keep) ? this.at : at as TimeOfDay2?,
  );
}

const _keep = Object();

const _weekdayTokens = {
  'MO': 0,
  'TU': 1,
  'WE': 2,
  'TH': 3,
  'FR': 4,
  'SA': 5,
  'SU': 6,
};

/// Mon … Sun, in the app's language.
List<String> get weekdayShort => [
  for (var i = 1; i <= 7; i++) weekdaysShortSun0[i % 7],
];

const int maxInterval = 1000;

bool _isAsciiWs(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d;

String _trimAscii(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isAsciiWs(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isAsciiWs(s.codeUnitAt(end - 1))) {
    end--;
  }
  return s.substring(start, end);
}

String _upperAscii(String s) =>
    s.replaceAllMapped(RegExp('[a-z]+'), (m) => m[0]!.toUpperCase());

final _digits = RegExp(r'^[0-9]+$');
final _digits12 = RegExp(r'^[0-9]{1,2}$');

Rule? parseRule(String input) {
  Freq? freq;
  var interval = 1;
  final byday = <int>[];
  int? bymonthday;
  int? byhour;
  int? byminute;
  var mode = RecurMode.onSchedule;

  for (final rawPart in input.split(';')) {
    final part = _trimAscii(rawPart);
    if (part.isEmpty) continue;
    final eq = part.indexOf('=');
    if (eq == -1) return null;
    final key = _upperAscii(_trimAscii(part.substring(0, eq)));
    final value = _upperAscii(_trimAscii(part.substring(eq + 1)));
    switch (key) {
      case 'FREQ':
        freq = switch (value) {
          'DAILY' => Freq.daily,
          'WEEKLY' => Freq.weekly,
          'MONTHLY' => Freq.monthly,
          'YEARLY' => Freq.yearly,
          _ => null,
        };
        if (freq == null) return null;
      case 'INTERVAL':
        if (!_digits.hasMatch(value)) return null;
        final n = int.tryParse(value);
        if (n == null || n < 1 || n > maxInterval) return null;
        interval = n;
      case 'BYDAY':
        for (final tokRaw in value.split(',')) {
          final tok = _trimAscii(tokRaw);
          if (tok.isEmpty) continue;
          final d = _weekdayTokens[tok];
          if (d == null) return null;
          byday.add(d);
        }
      case 'BYMONTHDAY':
        if (!_digits.hasMatch(value)) return null;
        final n = int.tryParse(value);
        if (n == null || n < 1 || n > 31) return null;
        bymonthday = n;
      case 'BYHOUR':
      case 'BYMINUTE':
        if (!_digits12.hasMatch(value)) return null;
        final n = int.parse(value);
        if (n > (key == 'BYHOUR' ? 23 : 59)) return null;
        if (key == 'BYHOUR') {
          byhour = n;
        } else {
          byminute = n;
        }
      case 'MODE':
        if (value == 'SCHEDULE') {
          mode = RecurMode.onSchedule;
        } else if (value == 'COMPLETION') {
          mode = RecurMode.afterCompletion;
        } else {
          return null;
        }
      default:
        return null;
    }
  }

  if (freq == null) return null;
  if (bymonthday != null &&
      freq != Freq.monthly &&
      !(freq == Freq.yearly && bymonthday == 29)) {
    return null;
  }
  if ((byhour == null) != (byminute == null)) return null;
  final uniqueSorted = byday.toSet().toList()..sort();
  return Rule(
    freq: freq,
    interval: interval,
    byday: uniqueSorted,
    bymonthday: bymonthday,
    mode: mode,
    at: byhour != null && byminute != null
        ? TimeOfDay2(byhour, byminute)
        : null,
  );
}

String ruleToString(Rule rule) {
  final parts = ['FREQ=${rule.freq.name.toUpperCase()}'];
  if (rule.interval != 1) parts.add('INTERVAL=${rule.interval}');
  if (rule.freq == Freq.weekly && rule.byday.isNotEmpty) {
    parts.add(
      'BYDAY=${rule.byday.map((d) => _weekdayTokens.keys.elementAt(d)).join(',')}',
    );
  }
  if (_monthDayApplies(rule)) parts.add('BYMONTHDAY=${rule.bymonthday}');
  if (rule.at != null) {
    parts.addAll(['BYHOUR=${rule.at!.hour}', 'BYMINUTE=${rule.at!.minute}']);
  }
  if (rule.mode == RecurMode.afterCompletion) parts.add('MODE=COMPLETION');
  return parts.join(';');
}

bool _monthDayApplies(Rule rule) =>
    (rule.freq == Freq.monthly || rule.freq == Freq.yearly) &&
    rule.mode == RecurMode.onSchedule &&
    rule.bymonthday != null;

/// A monthly rule on schedule gets the due date's day as `BYMONTHDAY`.
String anchorMonthDay(String rule, int dueMs, [TimeZoneRules? zone]) =>
    _withMonthDay(_withTimeFitting(rule, dueMs, zone), dueMs, zone, false);

String _withTimeFitting(String rule, int dueMs, TimeZoneRules? zone) {
  final parsed = parseRule(rule);
  if (parsed?.at == null) return rule;
  if (dueMs.abs() <= maxDateMs) {
    final p = zonedParts(dueMs, zone);
    final at = makeInstant(
      p.year,
      p.month,
      p.day,
      parsed!.at!.hour,
      parsed.at!.minute,
      p.second,
      zone,
    );
    if (at + dueMs % 1000 == dueMs) return rule;
  }
  return ruleToString(parsed!.copyWith(at: null));
}

String pinMonthDay(String rule, int dueMs, [TimeZoneRules? zone]) =>
    _withMonthDay(rule, dueMs, zone, true);

String _withMonthDay(
  String rule,
  int dueMs,
  TimeZoneRules? zone,
  bool onlyIfMissing,
) {
  final parsed = parseRule(rule);
  if (parsed == null || parsed.mode != RecurMode.onSchedule) return rule;
  if (parsed.freq != Freq.monthly && parsed.freq != Freq.yearly) return rule;
  if (dueMs.abs() > maxDateMs) return rule;
  if (onlyIfMissing && parsed.bymonthday != null) return rule;
  final p = zonedParts(dueMs, zone);
  final lastDay = _daysInMonth(p.year, p.month + 1);
  if (parsed.bymonthday != null &&
      (parsed.bymonthday! < lastDay ? parsed.bymonthday! : lastDay) == p.day) {
    return rule;
  }
  if (parsed.freq == Freq.yearly) {
    final bymonthday = p.month == 1 && p.day == 29 ? 29 : null;
    return bymonthday == parsed.bymonthday
        ? rule
        : ruleToString(parsed.copyWith(bymonthday: bymonthday));
  }
  return ruleToString(parsed.copyWith(bymonthday: p.day));
}

/// "Every 2 weeks on Mon, Wed", in the app's language.
String? formatRule(String input) {
  final rule = parseRule(input);
  if (rule == null) return null;
  final n = rule.interval;
  var summary = switch (rule.freq) {
    Freq.daily => trn('Every day', 'Every {{count}} days', n),
    Freq.weekly => trn('Every week', 'Every {{count}} weeks', n),
    Freq.monthly => trn('Every month', 'Every {{count}} months', n),
    Freq.yearly => trn('Every year', 'Every {{count}} years', n),
  };
  if (rule.freq == Freq.weekly && rule.byday.isNotEmpty) {
    summary = tr('{{rule}} on {{days}}', {
      'rule': summary,
      'days': rule.byday.map((d) => weekdayShort[d]).join(', '),
    });
  }
  if (_monthDayApplies(rule) && rule.freq == Freq.monthly) {
    summary = tr('{{rule}} on day {{day}}', {
      'rule': summary,
      'day': rule.bymonthday,
    });
  }
  if (rule.mode == RecurMode.afterCompletion) {
    summary = tr('{{rule}} (after completion)', {'rule': summary});
  }
  return summary;
}

// ─── Civil calendar arithmetic ──────────────────────────────────────────────

class CivilDateTime {
  const CivilDateTime(
    this.year,
    this.month,
    this.day,
    this.hour,
    this.minute,
    this.second,
    this.millisecond,
  );
  final int year, month, day, hour, minute, second, millisecond;
}

class CivilDate {
  const CivilDate(this.year, this.month, this.day);
  final int year, month, day;
}

/// Floor division (Dart's `~/` truncates).
int _idiv(int a, int b) => (a / b).floor();

int _daysFromCivil(int y, int m, int d) {
  final yy = m <= 2 ? y - 1 : y;
  final era = _idiv(yy >= 0 ? yy : yy - 399, 400);
  final yoe = yy - era * 400;
  final doy = _idiv(153 * (m > 2 ? m - 3 : m + 9) + 2, 5) + d - 1;
  final doe = yoe * 365 + _idiv(yoe, 4) - _idiv(yoe, 100) + doy;
  return era * 146097 + doe - 719468;
}

(int, int, int) _civilFromDays(int z) {
  final zz = z + 719468;
  final era = _idiv(zz >= 0 ? zz : zz - 146096, 146097);
  final doe = zz - era * 146097;
  final yoe = _idiv(
    doe - _idiv(doe, 1460) + _idiv(doe, 36524) - _idiv(doe, 146096),
    365,
  );
  final y = yoe + era * 400;
  final doy = doe - (365 * yoe + _idiv(yoe, 4) - _idiv(yoe, 100));
  final mp = _idiv(5 * doy + 2, 153);
  final d = doy - _idiv(153 * mp + 2, 5) + 1;
  final m = mp < 10 ? mp + 3 : mp - 9;
  return (m <= 2 ? y + 1 : y, m, d);
}

int _daysInMonth(int y, int m) {
  final (ny, nm) = m == 12 ? (y + 1, 1) : (y, m + 1);
  return _daysFromCivil(ny, nm, 1) - _daysFromCivil(y, m, 1);
}

int _weekdayMon0(int day) => ((day + 3) % 7 + 7) % 7;

int _addMonths(int day, int months, [int? monthDay]) {
  final (y, m, d) = _civilFromDays(day);
  final total = m - 1 + months;
  final ny = y + _idiv(total, 12);
  final nm = total % 12 + 1;
  final dim = _daysInMonth(ny, nm);
  final want = monthDay ?? d;
  return _daysFromCivil(ny, nm, want < dim ? want : dim);
}

bool _isInt(int n, int lo, int hi) => n >= lo && n <= hi;

const _minYear = -2147483648;
const _maxYear = 2147483647;

int? _dateToDays(int year, int month, int day) {
  if (!_isInt(year, _minYear, _maxYear) || !_isInt(month, 1, 12)) return null;
  if (!_isInt(day, 1, _daysInMonth(year, month))) return null;
  return _daysFromCivil(year, month, day);
}

CivilDateTime? nextOccurrenceCivil(
  String rule,
  CivilDateTime anchor,
  CivilDate from,
) {
  final parsed = parseRule(rule);
  if (parsed == null) return null;
  final second = anchor.second;
  final millisecond = anchor.millisecond;
  final hour = parsed.at?.hour ?? anchor.hour;
  final minute = parsed.at?.minute ?? anchor.minute;
  if (!_isInt(hour, 0, 23) ||
      !_isInt(minute, 0, 59) ||
      !_isInt(second, 0, 59)) {
    return null;
  }
  if (!_isInt(millisecond, 0, 999)) return null;
  final anchorDay = _dateToDays(anchor.year, anchor.month, anchor.day);
  if (anchorDay == null) return null;
  final base = parsed.mode == RecurMode.onSchedule
      ? anchorDay
      : _dateToDays(from.year, from.month, from.day);
  if (base == null) return null;
  final interval = parsed.interval;

  final int next;
  switch (parsed.freq) {
    case Freq.daily:
      next = base + interval;
    case Freq.weekly:
      next = parsed.byday.isEmpty
          ? base + interval * 7
          : _nextByday(parsed.byday, interval, anchorDay, base);
    case Freq.monthly:
      next = _addMonths(
        base,
        interval,
        _monthDayApplies(parsed) ? parsed.bymonthday : null,
      );
    case Freq.yearly:
      final inFebruary = _civilFromDays(base).$2 == 2;
      next = _addMonths(
        base,
        interval * 12,
        _monthDayApplies(parsed) && inFebruary ? parsed.bymonthday : null,
      );
  }
  final (year, month, day) = _civilFromDays(next);
  if (!_isInt(year, _minYear, _maxYear)) return null;
  return CivilDateTime(year, month, day, hour, minute, second, millisecond);
}

int _nextByday(List<int> byday, int interval, int anchorDay, int base) {
  final refWeek = anchorDay - _weekdayMon0(anchorDay);
  final start = base + 1;
  final startWd = _weekdayMon0(start);
  final week = _idiv(start - startWd - refWeek, 7);
  if (week >= 0 && week % interval == 0) {
    for (final d in byday) {
      if (d >= startWd) return start - startWd + d;
    }
  }
  final nextWeek = week < 0 ? 0 : (_idiv(week, interval) + 1) * interval;
  return refWeek + nextWeek * 7 + byday.first;
}

/// [nextOccurrenceCivil] for Unix-ms instants, read as wall-clock time in [zone].
int? nextOccurrence(
  String rule,
  int anchorMs,
  int fromMs, [
  TimeZoneRules? zone,
]) {
  if (anchorMs.abs() > maxDateMs || fromMs.abs() > maxDateMs) return null;
  final a = zonedParts(anchorMs, zone);
  final f = zonedParts(fromMs, zone);
  final next = nextOccurrenceCivil(
    rule,
    CivilDateTime(
      a.year,
      a.month + 1,
      a.day,
      a.hour,
      a.minute,
      a.second,
      anchorMs % 1000,
    ),
    CivilDate(f.year, f.month + 1, f.day),
  );
  if (next == null) return null;
  final int ms;
  try {
    ms =
        makeInstant(
          next.year,
          next.month - 1,
          next.day,
          next.hour,
          next.minute,
          next.second,
          zone,
        ) +
        next.millisecond;
  } on ArgumentError {
    return null; // past the end of the representable range (JS yields NaN here)
  }
  return ms.abs() <= maxDateMs ? ms : null;
}

/// The occurrence after [dueMs] and the rule to store with it.
({int next, String rule})? advanceSeries(
  String rule,
  int dueMs,
  int fromMs, [
  TimeZoneRules? zone,
]) {
  final pinned = pinMonthDay(rule, dueMs, zone);
  final next = nextOccurrence(pinned, dueMs, fromMs, zone);
  final parsed = parseRule(pinned);
  if (next == null || parsed == null) return null;
  final due = zonedParts(dueMs, zone);
  final want = parsed.at ?? TimeOfDay2(due.hour, due.minute);
  final shown = zonedParts(next, zone);
  final at = shown.hour == want.hour && shown.minute == want.minute
      ? null
      : want;
  final sameAt = parsed.at?.hour == at?.hour && parsed.at?.minute == at?.minute;
  return (
    next: next,
    rule: sameAt ? pinned : ruleToString(parsed.copyWith(at: at)),
  );
}
