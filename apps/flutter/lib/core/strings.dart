// L10N-1: the app's language (pure Dart; the UI passes the asset reader). The catalogs are atlas-todo's own (`todo-core/src/locales`, AGPL-3.0-only),
// looked up by their English text, so a string here worded as in the original gets the original's
// translation; `assets/locales/extra/<lang>.json` adds this port's own strings, by English text too.
// English is the base and the fallback for anything not translated.

import 'dart:convert';

const appLanguages = {
  'en': 'English',
  'da': 'Dansk',
  'de': 'Deutsch',
  'es': 'Español',
  'fr': 'Français',
  'it': 'Italiano',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'pt': 'Português (Brasil)',
};

class Strings {
  static String _lang = 'en';
  static Map<String, String> _table = const {};
  static final _english = <String, String>{}; // key → English, from en.json

  static String get language => _lang;

  /// Flattens a nested catalog into `a.b.c` → text.
  static Map<String, String> _flatten(
    Object? o, [
    String prefix = '',
    Map<String, String>? out,
  ]) {
    out ??= {};
    if (o is Map) {
      for (final e in o.entries) {
        _flatten(
          e.value,
          prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}',
          out,
        );
      }
    } else if (o is String) {
      out[prefix] = o;
    }
    return out;
  }

  /// Loads [lang] (falling back to English for an unknown code) through [read] (an asset path to its text).
  static Future<void> load(
    String lang,
    Future<String> Function(String path) read,
  ) async {
    final b = (loadString: read);
    if (!appLanguages.containsKey(lang)) lang = 'en';
    if (_english.isEmpty) {
      _english.addAll(
        _flatten(jsonDecode(await b.loadString('assets/locales/en.json'))),
      );
    }
    if (lang == 'en') {
      _lang = 'en';
      _table = const {};
      return;
    }
    final target = _flatten(
      jsonDecode(await b.loadString('assets/locales/$lang.json')),
    );
    final table = <String, String>{};
    // The first key with a given English text decides its translation.
    for (final e in _english.entries) {
      final t = target[e.key];
      if (t != null && t.isNotEmpty) table.putIfAbsent(e.value, () => t);
    }
    // L10N-2: a plural's extra forms (Polish few/many), under its English "other" text.
    for (final e in _english.entries) {
      if (!e.key.endsWith('_other')) continue;
      final base = e.key.substring(0, e.key.length - '_other'.length);
      for (final form in const ['few', 'many']) {
        final t = target['${base}_$form'];
        if (t != null && t.isNotEmpty) {
          table.putIfAbsent('${e.value}#$form', () => t);
        }
      }
    }
    try {
      final extra = jsonDecode(
        await b.loadString('assets/locales/extra/$lang.json'),
      ) as Map<String, dynamic>;
      for (final e in extra.entries) {
        if (e.value is String && (e.value as String).isNotEmpty) {
          table[e.key] = e.value as String;
        }
      }
    } on Object {
      // No supplement for this language.
    }
    _lang = lang;
    _table = table;
  }

  /// For tests: a table set directly.
  static void use(String lang, Map<String, String> table) {
    _lang = lang;
    _table = table;
  }

  static String lookup(String en) => _table[en] ?? en;

  /// Whether [en] has a translation in the current language (English always has).
  static bool has(String en) => _lang == 'en' || _table.containsKey(en);

  /// The plural form [n] takes in the current language: one, few, many or other (L10N-2).
  static String pluralForm(int n) {
    switch (_lang) {
      case 'fr' || 'pt':
        return n == 0 || n == 1 ? 'one' : 'other';
      case 'pl':
        if (n == 1) return 'one';
        final d = n % 10, h = n % 100;
        return d >= 2 && d <= 4 && (h < 12 || h > 14) ? 'few' : 'many';
      default:
        return n == 1 ? 'one' : 'other';
    }
  }
}

/// [en] in the app's language; `{{name}}` placeholders take [args].
String tr(String en, [Map<String, Object?> args = const {}]) =>
    _fill(Strings.lookup(en), args);

/// [en] where English has one word for two meanings (L10N-1): the supplement's `en#context`.
String trc(String en, String context) =>
    Strings._table['$en#$context'] ?? tr(en);

String _fill(String s, Map<String, Object?> args) {
  for (final e in args.entries) {
    s = s.replaceAll('{{${e.key}}}', '${e.value}');
  }
  return s;
}

/// A count in the app's language: [one] or [other] (English, with `{{count}}`), in the form the
/// language's plural rules give [n] (L10N-2); [args] fill the other placeholders.
String trn(
  String one,
  String other,
  int n, [
  Map<String, Object?> args = const {},
]) {
  final form = Strings.pluralForm(n);
  final s = switch (form) {
    'one' => Strings.lookup(one),
    'few' || 'many' => Strings._table['$other#$form'] ?? Strings.lookup(other),
    _ => Strings.lookup(other),
  };
  return _fill(s, {...args, 'count': n});
}
