// Port of packages/todo-core/src/filterQuery.ts (Atlas Todo, AGPL-3.0-only).
//
// A small query language for saved filters, e.g. `@work & due:week & p1`, `#home | (p1 & !due:none)`.
// NOT binds tightest, then AND, then OR; adjacency means AND.

import 'zoned_time.dart';

/// What the evaluator needs from a task, so the engine stays independent of the store.
class FilterTask {
  const FilterTask({
    required this.title,
    required this.priority,
    this.dueAt,
    this.isCompleted = false,
    this.labels = const [],
    this.project,
  });
  final String title;
  final int priority;
  final int? dueAt;
  final bool isCompleted;
  final List<String> labels;
  final String? project;
}

sealed class FilterNode {
  const FilterNode();
}

class AndNode extends FilterNode {
  const AndNode(this.left, this.right);
  final FilterNode left, right;
}

class OrNode extends FilterNode {
  const OrNode(this.left, this.right);
  final FilterNode left, right;
}

class NotNode extends FilterNode {
  const NotNode(this.child);
  final FilterNode child;
}

class PriorityNode extends FilterNode {
  const PriorityNode(this.value);
  final int value;
}

class LabelNode extends FilterNode {
  const LabelNode(this.name);
  final String name;
}

class ProjectNode extends FilterNode {
  const ProjectNode(this.name);
  final String name;
}

class DueNode extends FilterNode {
  const DueNode(this.when);
  final String when;
}

class DueWithinNode extends FilterNode {
  const DueWithinNode(this.days);
  final int days;
}

class TextNode extends FilterNode {
  const TextNode(this.value);
  final String value;
}

class FilterParseResult {
  const FilterParseResult.ok(FilterNode this.ast) : error = null, at = null;
  const FilterParseResult.error(String this.error, int this.at) : ast = null;
  final FilterNode? ast;
  final String? error;
  final int? at;
  bool get ok => ast != null;
}

class _Token {
  const _Token(this.kind, this.at, [this.value = '']);
  final String kind; // and | or | not | lparen | rparen | atom
  final int at;
  final String value;
}

const _symbols = {
  '&': 'and',
  '|': 'or',
  '!': 'not',
  '(': 'lparen',
  ')': 'rparen',
};

List<_Token> _tokenize(String input) {
  final tokens = <_Token>[];
  var word = '';
  var wordAt = 0;
  void flush() {
    if (word.isEmpty) return;
    final lower = word.toLowerCase();
    if (lower == 'and' || lower == 'or' || lower == 'not') {
      tokens.add(_Token(lower, wordAt));
    } else {
      tokens.add(_Token('atom', wordAt, word));
    }
    word = '';
  }

  final ws = RegExp(r'\s');
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (ws.hasMatch(ch)) {
      flush();
    } else if (_symbols.containsKey(ch)) {
      flush();
      tokens.add(_Token(_symbols[ch]!, i));
    } else {
      if (word.isEmpty) wordAt = i;
      word += ch;
    }
  }
  flush();
  return tokens;
}

const dueValues = [
  'today',
  'tomorrow',
  'week',
  'month',
  'weekend',
  'next-week',
  'overdue',
  'none',
];
const _dueSynonyms = {
  'this-week': 'week',
  'this-month': 'month',
  'nextweek': 'next-week',
};

class _ParseError implements Exception {
  _ParseError(this.message, this.at);
  final String message;
  final int at;
}

FilterNode _atomToNode(String value, int at) {
  if (RegExp(r'^p[1-4]$', caseSensitive: false).hasMatch(value)) {
    return PriorityNode(int.parse(value[1]));
  }
  if (value == 'overdue') return const DueNode('overdue');
  if (value.startsWith('@')) {
    final name = value.substring(1);
    if (name.isEmpty) throw _ParseError("expected a label name after '@'", at);
    return LabelNode(name);
  }
  if (value.startsWith('#')) {
    final name = value.substring(1);
    if (name.isEmpty) {
      throw _ParseError("expected a project name after '#'", at);
    }
    return ProjectNode(name);
  }
  if (value.toLowerCase().startsWith('due:')) {
    final raw = value.substring(4).toLowerCase();
    final window = RegExp(r'^(\d+)d$').firstMatch(raw);
    if (window != null) {
      final days = int.tryParse(window[1]!);
      if (days == null) {
        throw _ParseError("invalid due window '$raw'", at);
      }
      return DueWithinNode(days);
    }
    final when = _dueSynonyms[raw] ?? raw;
    if (!dueValues.contains(when)) {
      throw _ParseError(
        "unknown due value '$raw' (expected ${dueValues.join(', ')}, or Nd e.g. 7d)",
        at,
      );
    }
    return DueNode(when);
  }
  return TextNode(value);
}

FilterParseResult parseFilter(String input) {
  final tokens = _tokenize(input);
  var pos = 0;
  _Token? peek() => pos < tokens.length ? tokens[pos] : null;
  int nextIndex() => pos < tokens.length ? tokens[pos].at : input.length;
  bool isTermStart(String kind) =>
      kind == 'atom' || kind == 'lparen' || kind == 'not';

  late FilterNode Function() parseOr;

  FilterNode parseTerm() {
    final t = peek();
    if (t == null) throw _ParseError('unexpected end of query', input.length);
    if (t.kind == 'lparen') {
      pos++;
      final inner = parseOr();
      if (peek()?.kind != 'rparen') {
        throw _ParseError("expected ')'", nextIndex());
      }
      pos++;
      return inner;
    }
    if (t.kind == 'atom') {
      pos++;
      return _atomToNode(t.value, t.at);
    }
    throw _ParseError("unexpected '${t.kind}'", t.at);
  }

  FilterNode parseNot() {
    if (peek()?.kind == 'not') {
      pos++;
      return NotNode(parseNot());
    }
    return parseTerm();
  }

  FilterNode parseAnd() {
    var left = parseNot();
    for (;;) {
      final t = peek();
      if (t == null) break;
      if (t.kind == 'and') {
        pos++;
        left = AndNode(left, parseNot());
      } else if (isTermStart(t.kind)) {
        left = AndNode(left, parseNot());
      } else {
        break;
      }
    }
    return left;
  }

  parseOr = () {
    var left = parseAnd();
    while (peek()?.kind == 'or') {
      pos++;
      left = OrNode(left, parseAnd());
    }
    return left;
  };

  try {
    if (tokens.isEmpty) throw _ParseError('empty query', 0);
    final ast = parseOr();
    if (pos < tokens.length) {
      throw _ParseError('unexpected trailing input', nextIndex());
    }
    return FilterParseResult.ok(ast);
  } on _ParseError catch (e) {
    return FilterParseResult.error(e.message, e.at);
  }
}

bool _isOverdue(FilterTask t, int now) =>
    !t.isCompleted && t.dueAt != null && t.dueAt! < now;

bool _matchesDue(
  FilterTask task,
  String when,
  int now,
  TimeZoneRules? tz,
  int weekStartsOn,
) {
  final due = task.dueAt;
  switch (when) {
    case 'none':
      return due == null;
    case 'overdue':
      return _isOverdue(task, now);
    case 'month':
      if (due == null) return false;
      final d = zonedParts(due, tz);
      final n = zonedParts(now, tz);
      return d.year == n.year && d.month == n.month;
    case 'weekend':
      if (due == null) return false;
      final off = dayOffset(due, now, tz);
      final sunday = (7 - zonedParts(now, tz).weekday) % 7;
      return off >= (sunday - 1 < 0 ? 0 : sunday - 1) && off <= sunday;
    case 'next-week':
      if (due == null) return false;
      final off = dayOffset(due, now, tz);
      final start =
          7 -
          (zonedParts(now, tz).weekday - (weekStartsOn % 7 + 7) % 7 + 7) % 7;
      return off >= start && off <= start + 6;
    default:
      if (due == null) return false;
      final off = dayOffset(due, now, tz);
      if (when == 'today') return off == 0;
      if (when == 'tomorrow') return off == 1;
      return off >= 0 && off <= 7;
  }
}

bool evaluateFilter(
  FilterNode node,
  FilterTask task, {
  required int now,
  TimeZoneRules? zone,
  int weekStartsOn = 1,
}) {
  bool ev(FilterNode n) =>
      evaluateFilter(n, task, now: now, zone: zone, weekStartsOn: weekStartsOn);
  return switch (node) {
    AndNode(:final left, :final right) => ev(left) && ev(right),
    OrNode(:final left, :final right) => ev(left) || ev(right),
    NotNode(:final child) => !ev(child),
    PriorityNode(:final value) => task.priority == value,
    TextNode(:final value) => task.title.toLowerCase().contains(
      value.toLowerCase(),
    ),
    DueNode(when: final w) => _matchesDue(task, w, now, zone, weekStartsOn),
    DueWithinNode(:final days) =>
      task.dueAt != null &&
          dayOffset(task.dueAt!, now, zone) >= 0 &&
          dayOffset(task.dueAt!, now, zone) < days,
    LabelNode(:final name) => task.labels.any(
      (l) => l.toLowerCase() == name.toLowerCase(),
    ),
    ProjectNode(:final name) =>
      task.project != null && task.project!.toLowerCase() == name.toLowerCase(),
  };
}
