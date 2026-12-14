// Port of todo-core's importTodoist.ts and importTicktick.ts (Atlas Todo, AGPL-3.0-only): a
// Todoist CSV (or backup zip) or a TickTick CSV converted to an export bundle that `importBundle`
// merges. Ids derive from the importing user and the source, so importing again updates.

import 'dart:convert';

import 'package:archive/archive.dart';

import '../sync/mapping.dart' show derivedUuid;
import 'recurrence.dart';
import 'zoned_time.dart';

const importColors = [
  '#6366f1', '#3b82f6', '#06b6d4', '#10b981', '#84cc16', '#f59e0b', //
  '#f97316', '#ef4444', '#ec4899', '#8b5cf6', '#14b8a6', '#a855f7',
];
String defaultColorForIndex(int n) => importColors[n % importColors.length];

typedef BundleEntity = Map<String, Object?>; // {id, fields}

class ImportWarning {
  const ImportWarning(this.code, [this.detail]);
  final String code;
  final String? detail;
  @override
  String toString() => detail == null ? code : '$code: $detail';
}

class ImportResult {
  ImportResult(this.bundle, this.counts, this.warnings);
  final Map<String, Object?> bundle;
  final Map<String, int> counts;
  final List<ImportWarning> warnings;
}

class ImportFailure implements Exception {
  const ImportFailure(this.code);
  final String code;
  @override
  String toString() => 'ImportFailure($code)';
}

class _Warnings {
  final list = <ImportWarning>[];
  final _seen = <String>{};
  void call(String code, [String? detail]) {
    if (_seen.add('$code:${detail ?? ''}')) {
      list.add(ImportWarning(code, detail));
    }
  }
}

// ─── CSV ─────────────────────────────────────────────────────────────────────

/// RFC 4180: a quoted cell may span lines. A leading BOM is stripped.
List<List<String>> parseCsvRows(String text) {
  final src = text.startsWith('﻿') ? text.substring(1) : text;
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < src.length; i++) {
    final c = src[i];
    if (quoted) {
      if (c != '"') {
        field.write(c);
      } else if (i + 1 < src.length && src[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = false;
      }
      continue;
    }
    if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n') {
      row.add(field.toString());
      rows.add(row);
      row = <String>[];
      field.clear();
    } else if (c != '\r') {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

Map<String, Object?> _bundle(
  int now,
  Map<String, Map<String, BundleEntity>> maps,
  List<BundleEntity> tasks, [
  List<BundleEntity> comments = const [],
]) => {
  'app': 'atlas-todo',
  'version': 1,
  'exportedAt': now,
  'entities': {
    if (maps['project']!.isNotEmpty)
      'project': maps['project']!.values.toList(),
    if (maps['section']!.isNotEmpty)
      'section': maps['section']!.values.toList(),
    if (maps['label']!.isNotEmpty) 'label': maps['label']!.values.toList(),
    if (tasks.isNotEmpty) 'task': tasks,
    if (comments.isNotEmpty) 'comment': comments,
  },
};

Map<String, Object?> _fields(BundleEntity e) =>
    e['fields'] as Map<String, Object?>;

// ─── Todoist ─────────────────────────────────────────────────────────────────

String todoistUuid(String userId, String kind, String key) =>
    derivedUuid('todoist:$userId:$kind', key);

/// "Work [2203306141].csv" → "Work".
String todoistProjectName(String fileName) {
  final base = fileName.split(RegExp(r'[\\/]')).last;
  var name = base.replaceFirst(RegExp(r'\.csv$', caseSensitive: false), '');
  final t = name.trimRight();
  if (t.endsWith(']')) {
    final close = t.lastIndexOf(']', t.length - 2);
    final open = t.indexOf('[', close + 1);
    if (open != -1) name = t.substring(0, open);
  }
  return name.trim();
}

/// The CSV files of a picked file: every CSV in a backup zip, or the file itself.
List<({String name, String text})> readTodoistFiles(
  String name,
  List<int> bytes,
) {
  final zip =
      bytes.length > 3 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4b &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;
  if (!zip) {
    return [(name: name, text: utf8.decode(bytes, allowMalformed: true))];
  }
  try {
    final arc = ZipDecoder().decodeBytes(bytes);
    // The decoder is lenient: a damaged zip reads as no entries at all.
    if (arc.files.isEmpty) throw const ImportFailure('not-todoist-backup');
    final files = [
      for (final f in arc.files)
        if (f.isFile &&
            RegExp(r'\.csv$', caseSensitive: false).hasMatch(f.name) &&
            !RegExp(r'(^|/)(__MACOSX/|\._)').hasMatch(f.name))
          (
            name: f.name,
            text: utf8.decode(f.content as List<int>, allowMalformed: true),
          ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return files;
  } on ImportFailure {
    rethrow;
  } on Object {
    throw const ImportFailure('not-todoist-backup');
  }
}

int _atlasPriority(String raw) {
  final p = int.tryParse(raw);
  return p != null && p >= 1 && p <= 4 ? p : 4;
}

({String title, List<String> labels}) _splitLabels(String content) {
  final labels = <String>[];
  final title = content
      .replaceAllMapped(RegExp(r'(^|\s)@([^\s@]+)'), (m) {
        labels.add(m[2]!);
        return m[1]!;
      })
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return (title: title, labels: labels);
}

class _Civil {
  const _Civil(this.year, this.month, this.day);
  final int year, month, day; // month 0-indexed
}

const _months = {
  'jan': 0,
  'january': 0,
  'feb': 1,
  'february': 1,
  'mar': 2,
  'march': 2,
  'apr': 3,
  'april': 3, //
  'may': 4,
  'jun': 5,
  'june': 5,
  'jul': 6,
  'july': 6,
  'aug': 7,
  'august': 7,
  'sep': 8,
  'sept': 8,
  'september': 8,
  'oct': 9,
  'october': 9,
  'nov': 10,
  'november': 10,
  'dec': 11,
  'december': 11,
};
const _weekdays = {
  'mon': 0,
  'monday': 0,
  'tue': 1,
  'tues': 1,
  'tuesday': 1,
  'wed': 2,
  'wednesday': 2,
  'thu': 3, //
  'thur': 3,
  'thurs': 3,
  'thursday': 3,
  'fri': 4,
  'friday': 4,
  'sat': 5,
  'saturday': 5,
  'sun': 6,
  'sunday': 6,
};

int _civilDays(_Civil d) =>
    DateTime.utc(d.year, d.month + 1, d.day).millisecondsSinceEpoch ~/ dayMs;
_Civil _fromDays(int n) {
  final d = DateTime.fromMillisecondsSinceEpoch(n * dayMs, isUtc: true);
  return _Civil(d.year, d.month - 1, d.day);
}

int _weekdayMon0(_Civil d) =>
    DateTime.utc(d.year, d.month + 1, d.day).weekday - 1;
int _daysInMonth(int y, int m0) => DateTime.utc(y, m0 + 2, 0).day;

_Civil? _validDate(int year, int month, int day) {
  if (year < 1 ||
      year > 9999 ||
      month < 0 ||
      month > 11 ||
      day < 1 ||
      day > _daysInMonth(year, month)) {
    return null;
  }
  return _Civil(year, month, day);
}

_Civil? _nearestYear(int month, int day, _Civil today) {
  _Civil? best;
  for (final y in [today.year - 1, today.year, today.year + 1]) {
    final d = _validDate(y, month, day);
    if (d == null) continue;
    if (best == null ||
        (_civilDays(d) - _civilDays(today)).abs() <
            (_civilDays(best) - _civilDays(today)).abs()) {
      best = d;
    }
  }
  return best;
}

({String rest, ({int hour, int minute})? time})? _splitTime(String phrase) {
  final m = RegExp(r'(^| )(?:(at|@) ?)?(\d{1,2})(?:[:.](\d{2}))? ?(am|pm)?$')
      .firstMatch(phrase);
  if (m == null || (m[2] == null && m[4] == null && m[5] == null)) {
    return (rest: phrase, time: null);
  }
  var hour = int.parse(m[3]!);
  final minute = int.parse(m[4] ?? '0');
  if (m[5] != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (m[5] == 'pm' ? 12 : 0);
  }
  if (hour > 23 || minute > 59) return null;
  return (
    rest: phrase.substring(0, m.start).trim(),
    time: (hour: hour, minute: minute),
  );
}

_Civil? _parseMonthDay(String phrase, _Civil today) {
  final mf = RegExp(
    r'^([a-z]+)\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?$',
  ).firstMatch(phrase);
  final df = RegExp(
    r'^(\d{1,2})(?:st|nd|rd|th)?\s+([a-z]+)\.?(?:,?\s+(\d{4}))?$',
  ).firstMatch(phrase);
  final String? name, day, year;
  if (mf != null) {
    (name, day, year) = (mf[1], mf[2], mf[3]);
  } else if (df != null) {
    (name, day, year) = (df[2], df[1], df[3]);
  } else {
    return null;
  }
  final month = _months[name];
  if (month == null) return null;
  return year != null
      ? _validDate(int.parse(year), month, int.parse(day!))
      : _nearestYear(month, int.parse(day!), today);
}

_Civil? _parseCivilDate(String phrase, _Civil today) {
  if (phrase.isEmpty || phrase == 'today' || phrase == 'tod') return today;
  if (phrase == 'tomorrow' || phrase == 'tom') {
    return _fromDays(_civilDays(today) + 1);
  }
  if (phrase == 'yesterday') return _fromDays(_civilDays(today) - 1);
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(phrase);
  if (iso != null) {
    return _validDate(
      int.parse(iso[1]!),
      int.parse(iso[2]!) - 1,
      int.parse(iso[3]!),
    );
  }
  final wd = RegExp(r'^(next\s+)?([a-z]+)$').firstMatch(phrase);
  if (wd != null && _weekdays.containsKey(wd[2])) {
    final target = _weekdays[wd[2]]!;
    var delta = (target - _weekdayMon0(today) + 7) % 7;
    if (delta == 0 && wd[1] != null) delta = 7;
    return _fromDays(_civilDays(today) + delta);
  }
  return _parseMonthDay(phrase, today);
}

({Rule rule, ({int month, int day})? yearDay})? _parseEvery(
  String body,
  int interval,
  RecurMode mode,
) {
  Rule rule(Freq f, {int? n, List<int> byday = const [], int? bymonthday}) =>
      Rule(
        freq: f,
        interval: n ?? interval,
        byday: byday,
        bymonthday: bymonthday,
        mode: mode,
      );
  final unit = RegExp(r'^(?:(\d+)\s+)?(day|week|month|year)s?$')
      .firstMatch(body);
  if (unit != null) {
    final base = unit[1] != null ? int.tryParse(unit[1]!) : 1;
    if (base == null || base < 1 || base > 1000) return null;
    final n = base * interval;
    const units = {
      'day': Freq.daily,
      'week': Freq.weekly,
      'month': Freq.monthly,
      'year': Freq.yearly,
    };
    return n >= 1 && n <= 1000
        ? (rule: rule(units[unit[2]]!, n: n), yearDay: null)
        : null;
  }
  if (body == 'weekday' || body == 'workday') {
    return (rule: rule(Freq.weekly, byday: [0, 1, 2, 3, 4]), yearDay: null);
  }
  if (body == 'weekend') {
    return (rule: rule(Freq.weekly, byday: [5, 6]), yearDay: null);
  }
  final days = body
      .split(RegExp(r' ?(?:,|\band\b) ?'))
      .where((d) => d.isNotEmpty)
      .toList();
  if (days.isNotEmpty && days.every(_weekdays.containsKey)) {
    final byday = {for (final d in days) _weekdays[d]!}.toList()..sort();
    return (rule: rule(Freq.weekly, byday: byday), yearDay: null);
  }
  final md = RegExp(r'^(\d{1,2})(?:st|nd|rd|th)?(?:\s+of\s+the\s+month)?$')
      .firstMatch(body);
  if (md != null) {
    final day = int.parse(md[1]!);
    return day >= 1 && day <= 31
        ? (rule: rule(Freq.monthly, bymonthday: day), yearDay: null)
        : null;
  }
  final yearly = _parseMonthDay(body, const _Civil(2024, 0, 1));
  if (yearly != null && !RegExp(r'\d{4}').hasMatch(body)) {
    return (
      rule: rule(Freq.yearly),
      yearDay: (month: yearly.month, day: yearly.day),
    );
  }
  return null;
}

/// A Todoist due string as a due instant (and an Atlas rule when it repeats); `unsupported` names
/// what could not be kept ('recurrence' or 'date'); null for an empty string.
({int? dueAt, String? recurrence, String? unsupported})? parseTodoistDate(
  String raw,
  int now, [
  TimeZoneRules? zone,
]) {
  var phrase = raw.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (phrase.isEmpty) return null;
  final p = zonedParts(now, zone);
  final today = _Civil(p.year, p.month, p.day);
  int instant(_Civil d, ({int hour, int minute})? t) => t != null
      ? makeInstant(d.year, d.month, d.day, t.hour, t.minute, 0, zone)
      : endOfDay(makeInstant(d.year, d.month, d.day, 12, 0, 0, zone), zone);
  const bad = (dueAt: null, recurrence: null, unsupported: 'date');
  const badRule = (dueAt: null, recurrence: null, unsupported: 'recurrence');

  final isoTime = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})t(\d{2}):(\d{2})(?::\d{2})?(z)?$',
  ).firstMatch(phrase);
  if (isoTime != null) {
    final d = _validDate(
      int.parse(isoTime[1]!),
      int.parse(isoTime[2]!) - 1,
      int.parse(isoTime[3]!),
    );
    final h = int.parse(isoTime[4]!), mi = int.parse(isoTime[5]!);
    if (d == null || h > 23 || mi > 59) return bad;
    if (isoTime[6] != null) {
      return (
        dueAt: DateTime.utc(
          d.year,
          d.month + 1,
          d.day,
          h,
          mi,
        ).millisecondsSinceEpoch,
        recurrence: null,
        unsupported: null,
      );
    }
    return (
      dueAt: instant(d, (hour: h, minute: mi)),
      recurrence: null,
      unsupported: null,
    );
  }
  if (!RegExp(r'^(every!?|daily|weekly|monthly|yearly|annually)\b')
      .hasMatch(phrase)) {
    final split = _splitTime(phrase);
    final d = split == null ? null : _parseCivilDate(split.rest, today);
    return d == null
        ? bad
        : (dueAt: instant(d, split!.time), recurrence: null, unsupported: null);
  }
  var start = today;
  final starting = RegExp(r' (?:starting(?: on)?|from) ').firstMatch(phrase);
  final startText = starting == null ? '' : phrase.substring(starting.end);
  if (starting != null && startText.isNotEmpty) {
    final d = _parseCivilDate(startText, today);
    if (d == null) return badRule;
    start = d;
    phrase = phrase.substring(0, starting.start);
  }
  if (RegExp(r'\b(until|ending|ends|for)\b').hasMatch(phrase)) return badRule;
  final split = _splitTime(phrase);
  if (split == null) return badRule;
  const words = {
    'daily': Freq.daily,
    'weekly': Freq.weekly,
    'monthly': Freq.monthly,
    'yearly': Freq.yearly,
    'annually': Freq.yearly,
  };
  ({Rule rule, ({int month, int day})? yearDay})? parsed;
  if (words.containsKey(split.rest)) {
    parsed = (rule: Rule(freq: words[split.rest]!), yearDay: null);
  } else {
    final every = RegExp(r'^every(!?) (?:(other) )?(.+)$')
        .firstMatch(split.rest);
    parsed = every == null
        ? null
        : _parseEvery(
            every[3]!,
            every[2] != null ? 2 : 1,
            every[1]!.isNotEmpty
                ? RecurMode.afterCompletion
                : RecurMode.onSchedule,
          );
  }
  if (parsed == null) return badRule;
  final rule = parsed.rule;
  var first = start;
  if (rule.freq == Freq.weekly && rule.byday.isNotEmpty) {
    final delta = rule.byday
        .map((d) => (d - _weekdayMon0(start) + 7) % 7)
        .reduce((a, b) => a < b ? a : b);
    first = _fromDays(_civilDays(start) + delta);
  } else if (rule.freq == Freq.monthly && rule.bymonthday != null) {
    final day = rule.bymonthday!;
    _Civil clamp(int y, int m) =>
        _Civil(y, m, day < _daysInMonth(y, m) ? day : _daysInMonth(y, m));
    first = clamp(start.year, start.month);
    if (_civilDays(first) < _civilDays(start)) {
      final next = DateTime.utc(start.year, start.month + 2, 1);
      first = clamp(next.year, next.month - 1);
    }
  } else if (parsed.yearDay != null) {
    for (var y = start.year; y <= start.year + 8; y++) {
      final d = _validDate(y, parsed.yearDay!.month, parsed.yearDay!.day);
      if (d != null && _civilDays(d) >= _civilDays(start)) {
        first = d;
        break;
      }
    }
  }
  final dueAt = instant(first, split.time);
  return (
    dueAt: dueAt,
    recurrence: anchorMonthDay(ruleToString(rule), dueAt, zone),
    unsupported: null,
  );
}

ImportResult todoistToBundle(
  List<({String name, String text})> files, {
  required String userId,
  TimeZoneRules? Function(String name)? zoneByName,
  TimeZoneRules? zone,
  int? now,
}) {
  final at = now ?? DateTime.now().millisecondsSinceEpoch;
  String idFor(String kind, String key) => todoistUuid(userId, kind, key);
  final warn = _Warnings();
  final maps = {
    'project': <String, BundleEntity>{},
    'section': <String, BundleEntity>{},
    'label': <String, BundleEntity>{},
  };
  final projects = maps['project']!,
      sections = maps['section']!,
      labels = maps['label']!;
  final tasks = <BundleEntity>[], comments = <BundleEntity>[];
  final counts = {
    'projects': 0,
    'sections': 0,
    'labels': 0,
    'tasks': 0,
    'subtasks': 0,
    'comments': 0,
  };
  final usedKeys = <String>{};
  var todoistFiles = 0;

  for (final file in files) {
    final rows = parseCsvRows(file.text);
    final headerIndex = rows.indexWhere((r) {
      final cells = r.map((c) => c.trim().toUpperCase()).toList();
      return cells.contains('TYPE') && cells.contains('CONTENT');
    });
    if (headerIndex == -1) {
      warn('notTodoist', file.name);
      continue;
    }
    todoistFiles++;
    final header = rows[headerIndex]
        .map((h) => h.trim().toUpperCase())
        .toList();
    final records = [
      for (final cells in rows.skip(headerIndex + 1))
        if (cells.any((c) => c.trim().isNotEmpty))
          {
            for (var i = 0; i < header.length; i++)
              header[i]: (i < cells.length ? cells[i] : '').replaceAll(
                RegExp(r'\r\n?'),
                '\n',
              ),
          },
    ];
    final projectName = todoistProjectName(file.name).isEmpty
        ? 'Todoist'
        : todoistProjectName(file.name);
    final isInbox = projectName.toLowerCase() == 'inbox';
    var projectKey = projectName;
    if (usedKeys.contains(projectKey)) {
      projectKey = '$projectName\u0000${file.name}';
    }
    usedKeys.add(projectKey);
    String? projectId;
    if (!isInbox) {
      projectId = idFor('project', projectKey);
      projects[projectId] = {
        'id': projectId,
        'fields': <String, Object?>{
          'name': projectName,
          'kind': 'project',
          'icon': 'hash',
          'color': defaultColorForIndex(projects.length),
          'sort_order': projects.length,
        },
      };
    }
    var sectionName = '';
    String? sectionId;
    var sectionCount = 0, taskOrder = 0;
    var stack = <({int indent, String id, String key})>[];
    ({String id, String key})? lastTask;
    var lastComments = 0;
    final seenKeys = <String, int>{};
    for (final rec in records) {
      final type = (rec['TYPE'] ?? '').trim().toLowerCase();
      final content = (rec['CONTENT'] ?? '').trim();
      if (type == 'meta') {
        final view = RegExp(r'view_style=(\w+)').firstMatch(content)?[1];
        if (projectId != null && view == 'board') {
          _fields(projects[projectId]!)['default_view'] = 'board';
        }
        continue;
      }
      if (type == 'section') {
        sectionName = content;
        stack = [];
        lastTask = null;
        taskOrder = 0;
        if (projectId == null || content.isEmpty) {
          sectionId = null;
          continue;
        }
        sectionId = idFor('section', '$projectKey\u0000$content');
        sections.putIfAbsent(
          sectionId,
          () => {
            'id': sectionId,
            'fields': <String, Object?>{
              'project_id': projectId,
              'name': content,
              'sort_order': sectionCount++,
            },
          },
        );
        continue;
      }
      if (type == 'note') {
        if (lastTask == null) {
          warn('projectNote');
          continue;
        }
        if (content.isEmpty) continue;
        comments.add({
          'id': idFor('comment', '${lastTask.key}\u0000$lastComments'),
          'fields': <String, Object?>{
            'task_id': lastTask.id,
            'author_id': userId,
            'body': content,
            'created_at': at + lastComments,
          },
        });
        lastComments++;
        counts['comments'] = counts['comments']! + 1;
        continue;
      }
      if (type != 'task' || content.isEmpty) continue;
      final rawIndent = int.tryParse(rec['INDENT'] ?? '') ?? 1;
      final indent = rawIndent < 1 ? 1 : rawIndent;
      while (stack.isNotEmpty && stack.last.indent >= indent) {
        stack.removeLast();
      }
      final parent = stack.isEmpty ? null : stack.last;
      final baseKey =
          '$projectKey\u0000$sectionName\u0000${parent?.key ?? ''}\u0000$content';
      final dup = seenKeys[baseKey] ?? 0;
      seenKeys[baseKey] = dup + 1;
      final key = '$baseKey\u0000$dup';
      final taskId = idFor('task', key);
      final split = _splitLabels(content);
      final labelIds = [
        for (final name in split.labels)
          () {
            final id = idFor('label', name.toLowerCase());
            labels.putIfAbsent(
              id,
              () => {
                'id': id,
                'fields': <String, Object?>{
                  'name': name,
                  'color': defaultColorForIndex(labels.length),
                },
              },
            );
            return id;
          }(),
      ];
      final f = <String, Object?>{};
      if (projectId != null) f['project_id'] = projectId;
      if (sectionId != null) f['section_id'] = sectionId;
      if (parent != null) {
        f['parent_id'] = parent.id;
        counts['subtasks'] = counts['subtasks']! + 1;
      }
      f['title'] = split.title.isEmpty ? content : split.title;
      final description = (rec['DESCRIPTION'] ?? '').trim();
      if (description.isNotEmpty) f['notes'] = description;
      f['priority'] = _atlasPriority((rec['PRIORITY'] ?? '').trim());
      f['is_completed'] = false;
      final rawZone = (rec['TIMEZONE'] ?? '').trim();
      var z = zone;
      if (rawZone.isNotEmpty) {
        final named = zoneByName?.call(rawZone);
        if (named != null) {
          z = named;
        } else {
          warn('timezone', rawZone);
        }
      }
      final dateText = (rec['DATE'] ?? '').trim(),
          deadlineText = (rec['DEADLINE'] ?? '').trim();
      final dueText = dateText.isNotEmpty ? dateText : deadlineText;
      if (dateText.isNotEmpty && deadlineText.isNotEmpty) warn('deadline');
      final date = parseTodoistDate(dueText, at, z);
      if (date != null && date.unsupported != null) {
        warn(date.unsupported!, dueText);
      } else if (date != null) {
        f['due_at'] = date.dueAt;
        if (date.recurrence != null) f['recurrence'] = date.recurrence;
      }
      final duration = num.tryParse(rec['DURATION'] ?? '');
      if (duration != null && duration.isFinite && duration > 0) {
        final unit = (rec['DURATION_UNIT'] ?? '').trim().toLowerCase();
        if (unit.isEmpty || unit.startsWith('minute')) {
          f['estimate_min'] = duration.round();
        } else {
          warn('duration');
        }
      }
      if ((rec['RESPONSIBLE'] ?? '').trim().isNotEmpty) warn('assignee');
      if (labelIds.isNotEmpty) f['label_ids'] = labelIds;
      f['sort_order'] = taskOrder++;
      f['created_at'] = at;
      f['updated_at'] = at;
      tasks.add({'id': taskId, 'fields': f});
      counts['tasks'] = counts['tasks']! + 1;
      stack.add((indent: indent, id: taskId, key: key));
      lastTask = (id: taskId, key: key);
      lastComments = 0;
    }
  }
  if (todoistFiles == 0) throw const ImportFailure('not-todoist-csv');
  counts['projects'] = projects.length;
  counts['sections'] = sections.length;
  counts['labels'] = labels.length;
  return ImportResult(_bundle(at, maps, tasks, comments), counts, warn.list);
}

// ─── TickTick ────────────────────────────────────────────────────────────────

String ticktickUuidV2(String userId, String kind, String key) =>
    derivedUuid('ticktick:v2:$userId:$kind', key);

const _ticktickPriority = {'0': 4, '1': 3, '3': 2, '5': 1};

int? parseTicktickDate(String raw) {
  final m = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})?$',
  ).firstMatch(raw.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!),
      mo = int.parse(m[2]!),
      d = int.parse(m[3]!),
      h = int.parse(m[4]!),
      mi = int.parse(m[5]!),
      s = int.parse(m[6] ?? '0');
  if (mo < 1 || mo > 12 || d < 1 || d > _daysInMonth(y, mo - 1)) return null;
  if (h > 23 || mi > 59 || s > 59) return null;
  var ms = DateTime.utc(y, mo, d, h, mi, s).millisecondsSinceEpoch;
  final z = m[7];
  if (z != null && z != 'Z') {
    final sign = z[0] == '-' ? -1 : 1;
    final digits = z.substring(1).replaceAll(':', '');
    final oh = int.parse(digits.substring(0, 2)),
        om = int.parse(digits.substring(2));
    if (oh > 14 || om > 59) return null;
    ms -= sign * (oh * 60 + om) * 60000;
  }
  return ms;
}

ImportResult ticktickToBundle(
  String text, {
  required String userId,
  TimeZoneRules? Function(String name)? zoneByName,
  TimeZoneRules? zone,
  int? now,
}) {
  final at = now ?? DateTime.now().millisecondsSinceEpoch;
  String idFor(String kind, String key) => ticktickUuidV2(userId, kind, key);
  final rows = parseCsvRows(text);
  final headerIndex = rows.indexWhere(
    (r) => r.contains('Title') && r.contains('List Name'),
  );
  if (headerIndex == -1) throw const ImportFailure('not-ticktick-csv');
  final header = rows[headerIndex].map((h) => h.trim()).toList();
  final records = [
    for (final cells in rows.skip(headerIndex + 1))
      {
        for (var i = 0; i < header.length; i++)
          header[i]: (i < cells.length ? cells[i] : '').trim(),
      },
  ];
  final warn = _Warnings();
  final maps = {
    'project': <String, BundleEntity>{},
    'section': <String, BundleEntity>{},
    'label': <String, BundleEntity>{},
  };
  final projects = maps['project']!,
      sections = maps['section']!,
      labels = maps['label']!;
  final sectionOrder = <String, num>{};
  final tasks =
      <({BundleEntity entity, String bucket, num order, int index})>[];
  final counts = {
    'projects': 0,
    'sections': 0,
    'labels': 0,
    'tasks': 0,
    'notes': 0,
    'subtasks': 0,
    'completed': 0,
    'abandoned': 0,
  };
  void bump(String k) => counts[k] = counts[k]! + 1;
  final known = {
    for (final r in records)
      if ((r['taskId'] ?? '').isNotEmpty) r['taskId']!,
  };

  for (final (index, rec) in records.indexed) {
    final sourceId = rec['taskId'] ?? '';
    if (sourceId.isEmpty) {
      warn('noTaskId');
      continue;
    }
    final listName = rec['List Name'] ?? '',
        folderName = rec['Folder Name'] ?? '';
    if (folderName.isNotEmpty) warn('folder', folderName);
    final isInbox = listName.isEmpty || listName.toLowerCase() == 'inbox';
    final listKey = folderName.isNotEmpty ? '$folderName/$listName' : listName;
    String? projectId;
    if (!isInbox) {
      projectId = idFor('project', listKey);
      projects.putIfAbsent(
        projectId,
        () => {
          'id': projectId,
          'fields': <String, Object?>{
            'name': listName,
            'kind': 'project',
            'icon': 'hash',
            'color': defaultColorForIndex(projects.length),
            'sort_order': projects.length,
          },
        },
      );
    }
    final columnName = rec['Column Name'] ?? '';
    String? sectionId;
    if (projectId != null && columnName.isNotEmpty) {
      sectionId = idFor('section', '$listKey\u0000$columnName');
      if (!sections.containsKey(sectionId)) {
        sections[sectionId] = {
          'id': sectionId,
          'fields': <String, Object?>{
            'project_id': projectId,
            'name': columnName,
            'sort_order': 0,
          },
        };
        final colOrd = num.tryParse(rec['Column Order'] ?? '');
        sectionOrder[sectionId] = colOrd != null && colOrd.isFinite
            ? colOrd
            : 0;
      }
    }
    final labelIds = [
      for (final tag
          in (rec['Tags'] ?? '')
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty))
        () {
          final id = idFor('label', tag.toLowerCase());
          labels.putIfAbsent(
            id,
            () => {
              'id': id,
              'fields': <String, Object?>{
                'name': tag,
                'color': defaultColorForIndex(labels.length),
              },
            },
          );
          return id;
        }(),
    ];
    final content = rec['Content'] ?? '';
    final isNote = (rec['Kind'] ?? '').toUpperCase() == 'NOTE';
    final firstLine = content.split('\n').first.trim();
    final title = (rec['Title'] ?? '').isNotEmpty
        ? rec['Title']!
        : (firstLine.isNotEmpty ? firstLine : 'Untitled');
    final created = parseTicktickDate(rec['Created Time'] ?? '') ?? at;
    final completedAt = parseTicktickDate(rec['Completed Time'] ?? '');
    final status = rec['Status'] ?? '0';
    var z = zone;
    final tzName = rec['Timezone'] ?? '';
    if (tzName.isNotEmpty) {
      final named = zoneByName?.call(tzName);
      if (named == null) {
        warn('timezone', tzName);
      } else {
        z = named;
      }
    }
    final allDay = (rec['Is All Day'] ?? '').toLowerCase() == 'true';
    final f = <String, Object?>{};
    if (projectId != null) f['project_id'] = projectId;
    if (sectionId != null) f['section_id'] = sectionId;
    final parentSource = rec['parentId'] ?? '';
    if (parentSource.isNotEmpty) {
      if (known.contains(parentSource)) {
        f['parent_id'] = idFor('task', parentSource);
        bump('subtasks');
      } else {
        warn('missingParent');
      }
    }
    f['title'] = title;
    if (content.isNotEmpty) f['notes'] = content;
    f['priority'] = _ticktickPriority[rec['Priority'] ?? ''] ?? 4;
    f['is_completed'] = status == '2';
    if (status == '2') {
      f['completed_at'] = completedAt ?? created;
      bump('completed');
    } else if (status == '-1') {
      f['archived_at'] = completedAt ?? created;
      bump('abandoned');
    }
    final due = parseTicktickDate(rec['Due Date'] ?? '');
    final dueAt = due == null ? null : (allDay ? endOfDay(due, z) : due);
    if (dueAt != null) f['due_at'] = dueAt;
    final start = parseTicktickDate(rec['Start Date'] ?? '');
    if (start != null) f['start_at'] = allDay ? startOfDay(start, z) : start;
    final repeat = (rec['Repeat'] ?? '')
        .replaceFirst(RegExp(r'^RRULE:', caseSensitive: false), '')
        .trim();
    if (repeat.isNotEmpty) {
      final rule = parseRule(repeat);
      if (rule == null) {
        warn('repeat', repeat);
      } else {
        f['recurrence'] = dueAt == null
            ? ruleToString(rule)
            : anchorMonthDay(ruleToString(rule), dueAt, z);
      }
    }
    if ((rec['Reminder'] ?? '').isNotEmpty) warn('reminders');
    if ((rec['Is Check list'] ?? '').toUpperCase() == 'Y') warn('checklist');
    if (labelIds.isNotEmpty) f['label_ids'] = labelIds;
    f['created_at'] = created;
    f['updated_at'] = created;
    bump('tasks');
    if (isNote) bump('notes');
    tasks.add((
      entity: {'id': idFor('task', sourceId), 'fields': f},
      bucket: '${projectId ?? ''}|${sectionId ?? ''}',
      order: () {
        final ord = num.tryParse(rec['Order'] ?? '');
        return ord != null && ord.isFinite ? ord : 0;
      }(),
      index: index,
    ));
  }
  final buckets =
      <
        String,
        List<({BundleEntity entity, String bucket, num order, int index})>
      >{};
  for (final t in tasks) {
    (buckets[t.bucket] ??= []).add(t);
  }
  for (final list in buckets.values) {
    list.sort(
      (a, b) =>
          a.order != b.order ? a.order.compareTo(b.order) : a.index - b.index,
    );
    for (final (rank, t) in list.indexed) {
      _fields(t.entity)['sort_order'] = rank;
    }
  }
  final byProject = <String, List<BundleEntity>>{};
  for (final s in sections.values) {
    (byProject['${_fields(s)['project_id']}'] ??= []).add(s);
  }
  for (final list in byProject.values) {
    list.sort(
      (a, b) =>
          (sectionOrder[a['id']] ?? 0).compareTo(sectionOrder[b['id']] ?? 0),
    );
    for (final (rank, s) in list.indexed) {
      _fields(s)['sort_order'] = rank;
    }
  }
  counts['projects'] = projects.length;
  counts['sections'] = sections.length;
  counts['labels'] = labels.length;
  return ImportResult(
    _bundle(at, maps, [for (final t in tasks) t.entity]),
    counts,
    warn.list,
  );
}
