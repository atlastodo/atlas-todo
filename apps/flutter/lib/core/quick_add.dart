// Port of packages/todo-core/src/quickAddParse.ts and quickAddLexicons.ts (Atlas Todo,
// AGPL-3.0-only).
//
// Natural-language quick add ("Buy milk tomorrow 5pm #groceries p1"). The vocabulary for nine
// languages is read from assets/quick_add_lexicons.json, the same (already folded) file the Rust
// port reads. Never throws: unrecognized input stays in the title.

import 'dart:convert';

import 'format.dart';
import 'recurrence.dart';
import 'zoned_time.dart';

// ─── Lexicons ───────────────────────────────────────────────────────────────

typedef Entries<T> = List<(String, T)>;

class QuickAddLexicon {
  QuickAddLexicon.fromJson(Map<String, dynamic> j)
    : monthFirst = j['monthFirst'] == true,
      one = _list(j['one']),
      inBareUnit = j['inBareUnit'] == true,
      gluedTimePrefixes = _list(j['gluedTimePrefixes']),
      relativeDays = _entries<int>(
        j['relativeDays'],
        (v) => (v as num).toInt(),
      ),
      weekdays = _entries<int>(j['weekdays'], (v) => (v as num).toInt()),
      months = _entries<int>(j['months'], (v) => (v as num).toInt()),
      units = _entries<Freq>(
        j['units'],
        (v) => Freq.values.byName(v as String),
      ),
      inPrefixes = _list(j['inPrefixes']),
      nextPrefixes = _list(j['nextPrefixes']),
      nextSuffixes = _list(j['nextSuffixes']),
      thisPrefixes = _list(j['thisPrefixes']),
      leadIns = _list(j['leadIns']),
      monthConnectors = _list(j['monthConnectors']),
      every = _list(j['every']),
      single = _entries<Freq>(
        j['single'],
        (v) => Freq.values.byName(v as String),
      ),
      fromCompletion = _list(j['fromCompletion']),
      timePrefixes = _entries<bool>(j['timePrefixes'], (v) => v as bool),
      timeSuffixes = _list(j['timeSuffixes']),
      hourLetter = j['hourLetter'] as String?,
      noon = _list(j['noon']),
      midnight = _list(j['midnight']);

  final bool monthFirst;
  final List<String> one;
  final bool inBareUnit;
  final List<String> gluedTimePrefixes;
  final Entries<int> relativeDays;
  final Entries<int> weekdays;
  final Entries<int> months;
  final Entries<Freq> units;
  final List<String> inPrefixes;
  final List<String> nextPrefixes;
  final List<String> nextSuffixes;
  final List<String> thisPrefixes;
  final List<String> leadIns;
  final List<String> monthConnectors;
  final List<String> every;
  final Entries<Freq> single;
  final List<String> fromCompletion;
  final Entries<bool> timePrefixes;
  final List<String> timeSuffixes;
  final String? hourLetter;
  final List<String> noon;
  final List<String> midnight;

  static List<String> _list(dynamic v) =>
      v == null ? const [] : (v as List).cast<String>();
  static Entries<T> _entries<T>(dynamic v, T Function(dynamic) conv) =>
      v == null
      ? []
      : [for (final e in v as List) ((e as List)[0] as String, conv(e[1]))];
}

class QuickAddLexicons {
  QuickAddLexicons(this._byLanguage);

  factory QuickAddLexicons.fromJson(String source) {
    final raw = jsonDecode(source) as Map<String, dynamic>;
    return QuickAddLexicons({
      for (final e in raw.entries)
        e.key: QuickAddLexicon.fromJson(e.value as Map<String, dynamic>),
    });
  }

  final Map<String, QuickAddLexicon> _byLanguage;

  Iterable<String> get languages => _byLanguage.keys;

  /// The lexicons to match for a UI language ("de", "pt-BR"): its own, then English.
  List<QuickAddLexicon> forLanguage(String? language) {
    final base = (language ?? '').toLowerCase().split(RegExp('[-_]')).first;
    final own = _byLanguage[base];
    final en = _byLanguage['en']!;
    return own != null && base != 'en' ? [own, en] : [en];
  }
}

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ą': 'a',
  'ā': 'a', //
  'ç': 'c', 'ć': 'c', 'č': 'c', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ę': 'e', 'ē': 'e', 'ě': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', //
  'ñ': 'n', 'ń': 'n', 'ň': 'n', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ō': 'o', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u', //
  'ý': 'y', 'ÿ': 'y', //
  'ś': 's',
  'š': 's',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
  'ř': 'r',
  'ď': 'd',
  'ť': 't', //
  'ł': 'l', 'ß': 'ss', '’': "'", '‘': "'", '`': "'",
};

/// Lowercase, strip accents and unify apostrophes, for accent-insensitive matching.
String fold(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final r in lower.runes) {
    final ch = String.fromCharCode(r);
    if (r >= 0x300 && r <= 0x36f) continue; // stray combining marks
    b.write(_accents[ch] ?? ch);
  }
  return b.toString();
}

// ─── Parser ─────────────────────────────────────────────────────────────────

enum ChipKind { due, project, label, priority, recurrence }

class ParsedChip {
  const ParsedChip(this.kind, this.label);
  final ChipKind kind;
  final String label;
}

class Span {
  const Span(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

class QuickAddResult {
  QuickAddResult({
    required this.title,
    required this.chips,
    required this.labels,
    this.priority,
    this.dueAt,
    this.explicitTime = false,
    this.recurrence,
    this.projectId,
    this.projectName,
    this.dateMatch,
    this.matches = const [],
  });
  final String title;
  final List<ParsedChip> chips;
  final List<String> labels;
  final int? priority;
  final int? dueAt;
  final bool explicitTime;
  final String? recurrence;
  final String? projectId;
  final String? projectName;
  final Span? dateMatch;

  /// QA-2, QA-10: every recognised phrase with its kind (a date and a time apart are two).
  final List<(ChipKind, Span)> matches;

  /// Every matched span, for highlighting the input.
  List<Span> get spans => [for (final (_, span) in matches) span];
}

/// A word as unlinked phrases compare it: lower case, without closing punctuation.
String _plainWord(String w) =>
    w.toLowerCase().replaceFirst(RegExp(r'[.,:;!?]+$'), '');

List<String> _plainWords(String text) => [
  for (final m in RegExp(r'\S+').allMatches(text)) _plainWord(m[0]!),
];

/// The indices of the words in [words] (from [_plainWords]) that [phrase] covers.
Set<int> _wordsOf(List<String> words, String phrase) {
  final want = _plainWords(phrase);
  return {
    if (want.isNotEmpty)
      for (var i = 0; i + want.length <= words.length; i++)
        if ([for (var k = 0; k < want.length; k++) words[i + k] == want[k]]
            .every((same) => same))
          for (var k = 0; k < want.length; k++) i + k,
  };
}

/// QA-10: whether [phrase] is in [text] as whole words, so an unlink of it still holds.
bool containsPhrase(String text, String phrase) =>
    _wordsOf(_plainWords(text), phrase).isNotEmpty;

class QuickAddContext {
  const QuickAddContext({
    this.projectIdByName,
    this.isKnownLabel,
    this.zone,
    this.language,
    this.disableDates = false,
    this.unlinked = const {},
  });
  final String? Function(String name)? projectIdByName;
  final bool Function(String name)? isKnownLabel;
  final TimeZoneRules? zone;
  final String? language;
  final bool disableDates;

  /// QA-10: the phrases the user unlinked in the field: their words stay in the title.
  final Set<String> unlinked;
}

class _Match {
  const _Match(this.value, this.consumed);
  final int value;
  final int consumed;
}

String _bare(String word) => word.replaceFirst(RegExp(r'[.,]+$'), '');

int _phraseAt(List<String> words, int i, String phrase) {
  final parts = phrase.split(' ');
  for (var k = 0; k < parts.length; k++) {
    if (i + k >= words.length) return 0;
    final w = words[i + k];
    if (w != parts[k] && _bare(w) != parts[k]) return 0;
  }
  return parts.length;
}

int _anyAt(List<String> words, int i, List<String> phrases) {
  var best = 0;
  for (final p in phrases) {
    final n = _phraseAt(words, i, p);
    if (n > best) best = n;
  }
  return best;
}

(T, int)? _keyAt<T>(List<String> words, int i, Entries<T> map) {
  (T, int)? found;
  for (final (phrase, value) in map) {
    final n = _phraseAt(words, i, phrase);
    if (n > (found?.$2 ?? 0)) found = (value, n);
  }
  return found;
}

int? _countAt(List<String> words, int i, QuickAddLexicon lex) {
  if (i >= words.length) return null;
  final w = words[i];
  final m = RegExp(r'^(\d+)\.?$').firstMatch(w);
  if (m != null) return int.tryParse(m[1]!);
  return lex.one.contains(w) ? 1 : null;
}

final _dayNumber = RegExp(r'^(\d{1,2})(?:st|nd|rd|th|er|º|ª|°|\.)*,?$');

int? _dayNumberAt(List<String> words, int i) {
  if (i >= words.length) return null;
  final m = _dayNumber.firstMatch(words[i]);
  return m == null ? null : int.parse(m[1]!);
}

int _daysInMonth(int year, int month0) => DateTime.utc(year, month0 + 2, 0).day;

int? _monthDayDay(int month0, int day, int now, TimeZoneRules? tz) {
  final today = startOfDay(now, tz);
  if (day < 1) return null;
  final year = zonedParts(now, tz).year;
  for (final y in [year, year + 1]) {
    if (day > _daysInMonth(y, month0)) continue;
    final dt = makeInstant(y, month0, day, 0, 0, 0, tz);
    if (dt >= today) return dt;
  }
  return null;
}

int _atMinutes(int dayMs0, int minutes, TimeZoneRules? tz) {
  final p = zonedParts(dayMs0, tz);
  return makeInstant(
    p.year,
    p.month,
    p.day,
    minutes ~/ 60,
    minutes % 60,
    0,
    tz,
  );
}

int _firstRuleDay(String rule, int now, TimeZoneRules? tz) {
  final today = startOfDay(now, tz);
  final parsed = parseRule(rule);
  if (parsed == null || parsed.freq != Freq.weekly || parsed.byday.isEmpty) {
    return today;
  }
  final todayMon0 = (zonedParts(now, tz).weekday + 6) % 7;
  final delta = parsed.byday
      .map((d) => (d - todayMon0 + 7) % 7)
      .reduce((a, b) => a < b ? a : b);
  return addDays(today, delta, tz);
}

int _addMonthsZoned(int dayStart, int n, TimeZoneRules? tz) {
  final p = zonedParts(dayStart, tz);
  final targetMonth = p.month + n;
  final lastDay = DateTime.utc(p.year, targetMonth + 2, 0).day;
  return makeInstant(
    p.year,
    targetMonth,
    p.day < lastDay ? p.day : lastDay,
    0,
    0,
    0,
    tz,
  );
}

(String, int)? _matchRecurrence(
  List<String> words,
  int i,
  QuickAddLexicon lex,
) {
  final head = words[i];
  final afterCompletion = head.endsWith('!') && head.length > 1;
  final view = afterCompletion
      ? [
          ...words.sublist(0, i),
          head.substring(0, head.length - 1),
          ...words.sublist(i + 1),
        ]
      : words;
  final mode = afterCompletion
      ? RecurMode.afterCompletion
      : RecurMode.onSchedule;

  Rule rule;
  int consumed;
  final single = afterCompletion ? null : _keyAt(view, i, lex.single);
  if (single != null) {
    rule = Rule(freq: single.$1, mode: mode);
    consumed = single.$2;
  } else {
    final every = _anyAt(view, i, lex.every);
    if (every == 0) return null;
    final j = i + every;
    final wd = _keyAt(view, j, lex.weekdays);
    final unit = _keyAt(view, j, lex.units);
    if (wd != null) {
      rule = Rule(freq: Freq.weekly, byday: [(wd.$1 + 6) % 7], mode: mode);
      consumed = every + wd.$2;
    } else if (unit != null) {
      rule = Rule(freq: unit.$1, mode: mode);
      consumed = every + unit.$2;
    } else {
      final n = _countAt(view, j, lex);
      final unit2 = n != null ? _keyAt(view, j + 1, lex.units) : null;
      if (n == null || unit2 == null) return null;
      rule = Rule(freq: unit2.$1, interval: n < 1 ? 1 : n, mode: mode);
      consumed = every + 1 + unit2.$2;
    }
  }
  final from = _anyAt(view, i + consumed, lex.fromCompletion);
  if (from > 0) {
    rule = rule.copyWith(mode: RecurMode.afterCompletion);
    consumed += from;
  }
  return (ruleToString(rule), consumed);
}

_Match? _matchDateCore(
  List<String> words,
  int i,
  int now,
  TimeZoneRules? tz,
  QuickAddLexicon lex,
) {
  final today = startOfDay(now, tz);
  int weekdayDay(int wd, bool next) {
    var delta = (wd - zonedParts(now, tz).weekday + 7) % 7;
    if (next && delta == 0) delta = 7;
    return addDays(today, delta, tz);
  }

  int? unitDay(Freq freq, int n) {
    if (n < 0) return null;
    final maxN = switch (freq) {
      Freq.daily => 365000,
      Freq.weekly => 52000,
      Freq.monthly => 12000,
      Freq.yearly => 1000,
    };
    if (n > maxN) return null;
    try {
      return switch (freq) {
        Freq.daily => addDays(today, n, tz),
        Freq.weekly => addDays(today, n * 7, tz),
        Freq.monthly => _addMonthsZoned(today, n, tz),
        Freq.yearly => _addMonthsZoned(today, n * 12, tz),
      };
    } on Object {
      return null;
    }
  }

  final rel = _keyAt(words, i, lex.relativeDays);
  if (rel != null) return _Match(addDays(today, rel.$1, tz), rel.$2);

  final inP = _anyAt(words, i, lex.inPrefixes);
  if (inP > 0) {
    final n = _countAt(words, i + inP, lex);
    final unit = n != null ? _keyAt(words, i + inP + 1, lex.units) : null;
    if (n != null && unit != null) {
      final dt = unitDay(unit.$1, n);
      if (dt != null) return _Match(dt, inP + 1 + unit.$2);
    }
    final bareUnit = lex.inBareUnit ? _keyAt(words, i + inP, lex.units) : null;
    if (bareUnit != null) {
      final dt = unitDay(bareUnit.$1, 1);
      if (dt != null) return _Match(dt, inP + bareUnit.$2);
    }
  }

  final nextP = _anyAt(words, i, lex.nextPrefixes);
  final thisP = nextP > 0 ? 0 : _anyAt(words, i, lex.thisPrefixes);
  if (nextP > 0 || thisP > 0) {
    final j = i + (nextP > 0 ? nextP : thisP);
    final wd = _keyAt(words, j, lex.weekdays);
    if (wd != null) return _Match(weekdayDay(wd.$1, nextP > 0), j - i + wd.$2);
    final unit = _keyAt(words, j, lex.units);
    if (unit != null && unit.$1 != Freq.daily) {
      final dt = unitDay(unit.$1, 1);
      if (dt != null) return _Match(dt, j - i + unit.$2);
    }
  }

  final wd = _keyAt(words, i, lex.weekdays);
  if (wd != null) {
    final next = _anyAt(words, i + wd.$2, lex.nextSuffixes);
    return _Match(weekdayDay(wd.$1, next > 0), wd.$2 + next);
  }
  final unit = _keyAt(words, i, lex.units);
  if (unit != null && unit.$1 != Freq.daily) {
    final next = _anyAt(words, i + unit.$2, lex.nextSuffixes);
    if (next > 0) {
      final dt = unitDay(unit.$1, 1);
      if (dt != null) return _Match(dt, unit.$2 + next);
    }
  }

  if (lex.monthFirst) {
    final mon = _keyAt(words, i, lex.months);
    final d = mon != null ? _dayNumberAt(words, i + mon.$2) : null;
    if (mon != null && d != null) {
      final dt = _monthDayDay(mon.$1, d, now, tz);
      if (dt != null) return _Match(dt, mon.$2 + 1);
    }
  }

  final d = _dayNumberAt(words, i);
  if (d != null) {
    final conn = _anyAt(words, i + 1, lex.monthConnectors);
    final withConn = _keyAt(words, i + 1 + conn, lex.months);
    final mon =
        withConn ?? (conn > 0 ? _keyAt(words, i + 1, lex.months) : null);
    if (mon != null) {
      final used = withConn != null ? conn : 0;
      final dt = _monthDayDay(mon.$1, d, now, tz);
      if (dt != null) return _Match(dt, 1 + used + mon.$2);
    }
  }
  return null;
}

_Match? _matchDate(
  List<String> words,
  int i,
  int now,
  TimeZoneRules? tz,
  QuickAddLexicon lex,
) {
  final lead = _anyAt(words, i, lex.leadIns);
  if (lead > 0) {
    final after = _matchDateCore(words, i + lead, now, tz, lex);
    if (after != null) return _Match(after.value, lead + after.consumed);
  }
  return _matchDateCore(words, i, now, tz, lex);
}

int? _clock(String h, String? m) {
  final hour = int.parse(h);
  final min = m != null ? int.parse(m) : 0;
  return hour <= 23 && min <= 59 ? hour * 60 + min : null;
}

final _ampm = RegExp(r'^(\d{1,2})(?:[:.](\d{2}))?(am|pm)$');
final _h24 = RegExp(r'^(\d{1,2})[:.](\d{2})$');

int? _numericTime(String word) {
  final a = _ampm.firstMatch(word);
  if (a != null) {
    var h = int.parse(a[1]!);
    final m = a[2] != null ? int.parse(a[2]!) : 0;
    if (h > 12 || m > 59) return null;
    if (a[3] == 'pm' && h != 12) h += 12;
    if (a[3] == 'am' && h == 12) h = 0;
    return h * 60 + m;
  }
  final h = _h24.firstMatch(word);
  return h != null ? _clock(h[1]!, h[2]) : null;
}

_Match? _timeTokenAt(List<String> words, int i, QuickAddLexicon lex) {
  if (i >= words.length) return null;
  final w = words[i];
  int suffix(int j) => _anyAt(words, j, lex.timeSuffixes);
  final numeric = _numericTime(_bare(w)) ?? _numericTime(w);
  if (numeric != null) return _Match(numeric, 1 + suffix(i + 1));
  if (lex.hourLetter != null) {
    final m = RegExp('^(\\d{1,2})${RegExp.escape(lex.hourLetter!)}(\\d{2})?\$')
        .firstMatch(_bare(w));
    final t = m != null ? _clock(m[1]!, m[2]) : null;
    if (t != null) return _Match(t, 1);
  }
  final hour = RegExp(r'^(\d{1,2})$').firstMatch(w);
  if (hour != null && suffix(i + 1) > 0) {
    final t = _clock(hour[1]!, null);
    if (t != null) return _Match(t, 1 + suffix(i + 1));
  }
  return null;
}

_Match? _matchTime(List<String> words, int i, QuickAddLexicon lex) {
  final noon = _anyAt(words, i, lex.noon);
  if (noon > 0) return _Match(12 * 60, noon);
  final midnight = _anyAt(words, i, lex.midnight);
  if (midnight > 0) return _Match(0, midnight);

  for (final (prefix, bareHour) in lex.timePrefixes) {
    final p = _phraseAt(words, i, prefix);
    if (p == 0) continue;
    final j = i + p;
    final word = _anyAt(words, j, [...lex.noon, ...lex.midnight]);
    if (word > 0) {
      return _Match(_anyAt(words, j, lex.noon) > 0 ? 12 * 60 : 0, p + word);
    }
    final token = _timeTokenAt(words, j, lex);
    if (token != null) return _Match(token.value, p + token.consumed);
    final hour = bareHour && j < words.length
        ? RegExp(r'^(\d{1,2})$').firstMatch(words[j])
        : null;
    final t = hour != null ? _clock(hour[1]!, null) : null;
    if (t != null) return _Match(t, p + 1);
  }

  for (final prefix in lex.gluedTimePrefixes) {
    final w = words[i];
    if (!w.startsWith(prefix)) continue;
    final m = RegExp(r'^(\d{1,2})(?:[:.](\d{2}))?$')
        .firstMatch(w.substring(prefix.length));
    final t = m != null ? _clock(m[1]!, m[2]) : null;
    if (t != null) return _Match(t, 1);
  }
  return _timeTokenAt(words, i, lex);
}

T? _firstOf<T>(
  List<QuickAddLexicon> lexicons,
  T? Function(QuickAddLexicon) match,
) {
  for (final lex in lexicons) {
    final found = match(lex);
    if (found != null) return found;
  }
  return null;
}

class _Matched {
  _Matched(
    this.startWord,
    this.consumed,
    this.value,
    this.phrase,
    this.start,
    this.end,
  );
  final int startWord, consumed, value;
  final String phrase;
  final int start, end;
}

QuickAddResult parseQuickAdd(
  String text,
  int now,
  QuickAddLexicons lexiconSet, [
  QuickAddContext ctx = const QuickAddContext(),
]) {
  final tz = ctx.zone;
  final lexicons = lexiconSet.forLanguage(ctx.language);
  final tokens = RegExp(r'\S+').allMatches(text).toList();
  final words = [for (final m in tokens) m[0]!];
  final wordStarts = [for (final m in tokens) m.start];
  final lower = [for (final w in words) w.toLowerCase()];
  final plain = _plainWords(text);
  final unlinked = {for (final p in ctx.unlinked) ..._wordsOf(plain, p)};
  // An unlinked word is blank to the matchers, so no phrase takes it in.
  final folded = [
    for (final (i, w) in words.indexed) unlinked.contains(i) ? '' : fold(w),
  ];

  int? priority;
  String? projectName;
  String? resolvedProjectId;
  final labels = <String>[];
  final matches = <(ChipKind, Span)>[];
  String? recurrence;
  int? dueDay;
  int? dueTime;
  var explicitTime = false;
  Span? dateMatch;
  _Matched? matchedDate;
  _Matched? matchedTime;
  final consumed = <int>{};
  final prio = RegExp(r'^p[1-4]$');

  for (var i = 0; i < words.length;) {
    final w = words[i];
    final lw = lower[i];

    if (unlinked.contains(i)) {
      i += 1;
      continue;
    }
    if (prio.hasMatch(lw)) {
      priority = int.parse(lw[1]);
      matches.add((
        ChipKind.priority,
        Span(wordStarts[i], wordStarts[i] + w.length, w),
      ));
      consumed.add(i);
      i += 1;
      continue;
    }
    if (w.startsWith('#') && w.length > 1) {
      String nameOf(int n) => words.sublist(i, i + n).join(' ').substring(1);
      var count = 1;
      String? resolvedId;
      if (ctx.projectIdByName != null) {
        for (var n = words.length - i; n >= 1; n--) {
          final id = ctx.projectIdByName!(nameOf(n));
          if (id != null) {
            count = n;
            resolvedId = id;
            break;
          }
        }
      }
      final end = wordStarts[i + count - 1] + words[i + count - 1].length;
      if (ctx.projectIdByName == null || resolvedId != null) {
        projectName = nameOf(count);
        matches.add((
          ChipKind.project,
          Span(wordStarts[i], end, text.substring(wordStarts[i], end)),
        ));
        resolvedProjectId = resolvedId;
        for (var k = i; k < i + count; k++) {
          consumed.add(k);
        }
      }
      i += count;
      continue;
    }
    if (w.startsWith('@') && w.length > 1) {
      final labelName = w.substring(1);
      if (ctx.isKnownLabel == null || ctx.isKnownLabel!(labelName)) {
        labels.add(labelName);
        matches.add((
          ChipKind.label,
          Span(wordStarts[i], wordStarts[i] + w.length, w),
        ));
        consumed.add(i);
      }
      i += 1;
      continue;
    }

    final rec = _firstOf(lexicons, (lex) => _matchRecurrence(folded, i, lex));
    if (rec != null) {
      recurrence = rec.$1;
      final end = wordStarts[i + rec.$2 - 1] + words[i + rec.$2 - 1].length;
      matches.add((
        ChipKind.recurrence,
        Span(wordStarts[i], end, text.substring(wordStarts[i], end)),
      ));
      for (var k = 0; k < rec.$2; k++) {
        consumed.add(i + k);
      }
      i += rec.$2;
      continue;
    }
    final date = ctx.disableDates
        ? null
        : _firstOf(lexicons, (lex) => _matchDate(folded, i, now, tz, lex));
    if (date != null && matchedDate == null) {
      final last = i + date.consumed - 1;
      matchedDate = _Matched(
        i,
        date.consumed,
        date.value,
        lower.sublist(i, i + date.consumed).join(' '),
        wordStarts[i],
        wordStarts[last] + words[last].length,
      );
      i += date.consumed;
      continue;
    }
    final time = ctx.disableDates
        ? null
        : _firstOf(lexicons, (lex) => _matchTime(folded, i, lex));
    if (time != null && matchedTime == null) {
      final last = i + time.consumed - 1;
      matchedTime = _Matched(
        i,
        time.consumed,
        time.value,
        lower.sublist(i, i + time.consumed).join(' '),
        wordStarts[i],
        wordStarts[last] + words[last].length,
      );
      i += time.consumed;
      continue;
    }
    i += 1;
  }

  void take(_Matched m) {
    for (var k = 0; k < m.consumed; k++) {
      consumed.add(m.startWord + k);
    }
  }

  if (matchedDate != null && matchedTime != null) {
    final adjacent =
        matchedDate.startWord + matchedDate.consumed == matchedTime.startWord ||
        matchedTime.startWord + matchedTime.consumed == matchedDate.startWord;
    dueDay = matchedDate.value;
    dueTime = matchedTime.value;
    explicitTime = true;
    take(matchedDate);
    take(matchedTime);
    if (adjacent) {
      final s = matchedDate.start < matchedTime.start
          ? matchedDate.start
          : matchedTime.start;
      final e = matchedDate.end > matchedTime.end
          ? matchedDate.end
          : matchedTime.end;
      dateMatch = Span(s, e, text.substring(s, e).toLowerCase().trim());
    } else {
      dateMatch = Span(matchedDate.start, matchedDate.end, matchedDate.phrase);
      matches.add((
        ChipKind.due,
        Span(matchedTime.start, matchedTime.end, matchedTime.phrase),
      ));
    }
  } else if (matchedDate != null) {
    dueDay = matchedDate.value;
    dateMatch = Span(matchedDate.start, matchedDate.end, matchedDate.phrase);
    take(matchedDate);
  } else if (matchedTime != null) {
    dueTime = matchedTime.value;
    explicitTime = true;
    dateMatch = Span(matchedTime.start, matchedTime.end, matchedTime.phrase);
    take(matchedTime);
  }

  if (dateMatch != null) matches.add((ChipKind.due, dateMatch));

  final titleWords = [
    for (var i = 0; i < words.length; i++)
      if (!consumed.contains(i)) words[i],
  ];

  final day =
      dueDay ??
      (recurrence != null ? _firstRuleDay(recurrence, now, tz) : null);
  int? dueAt;
  if (day != null) {
    dueAt = dueTime != null ? _atMinutes(day, dueTime, tz) : endOfDay(day, tz);
  } else if (dueTime != null) {
    dueAt = _atMinutes(now, dueTime, tz);
  }
  if (recurrence != null && dueAt != null) {
    recurrence = anchorMonthDay(recurrence, dueAt, tz);
  }

  final title = titleWords.join(' ').trim();
  final chips = <ParsedChip>[
    if (dueAt != null)
      ParsedChip(
        ChipKind.due,
        formatDue(dueAt, zone: tz, withTime: explicitTime),
      ),
    if (recurrence != null)
      ParsedChip(ChipKind.recurrence, formatRule(recurrence) ?? recurrence),
    if (projectName != null) ParsedChip(ChipKind.project, '#$projectName'),
    for (final l in {for (final l in labels) l.toLowerCase(): l}.values)
      ParsedChip(ChipKind.label, '@$l'),
    if (priority != null) ParsedChip(ChipKind.priority, 'P$priority'),
  ];

  return QuickAddResult(
    title: title,
    chips: chips,
    labels: labels,
    priority: priority,
    dueAt: dueAt,
    explicitTime: explicitTime,
    recurrence: recurrence,
    projectId: resolvedProjectId,
    projectName: projectName,
    dateMatch: dateMatch,
    matches: matches,
  );
}
