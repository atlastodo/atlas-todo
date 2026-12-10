// L10N-4: names sorted and searched in the app language's alphabet. Accents and ligatures fold onto
// their base letters, except the letters a language counts as its own, which sort in their place
// and only match themselves.

/// What a letter folds onto when the language does not count it as its own.
const _fold = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'ĉ': 'c',
  'ċ': 'c',
  'ď': 'd',
  'đ': 'd',
  'ð': 'd',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ĕ': 'e',
  'ė': 'e',
  'ę': 'e',
  'ě': 'e',
  'ĝ': 'g',
  'ğ': 'g',
  'ġ': 'g',
  'ģ': 'g',
  'ĥ': 'h',
  'ħ': 'h',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ĩ': 'i',
  'ī': 'i',
  'ĭ': 'i',
  'į': 'i',
  'ı': 'i',
  'ĵ': 'j',
  'ķ': 'k',
  'ĺ': 'l',
  'ļ': 'l',
  'ľ': 'l',
  'ŀ': 'l',
  'ł': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ņ': 'n',
  'ň': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'ŏ': 'o',
  'ő': 'o',
  'œ': 'oe',
  'ŕ': 'r',
  'ŗ': 'r',
  'ř': 'r',
  'ś': 's',
  'ŝ': 's',
  'ş': 's',
  'š': 's',
  'ß': 'ss',
  'ţ': 't',
  'ť': 't',
  'ŧ': 't',
  'þ': 'th',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ũ': 'u',
  'ū': 'u',
  'ŭ': 'u',
  'ů': 'u',
  'ű': 'u',
  'ų': 'u',
  'ŵ': 'w',
  'ý': 'y',
  'ÿ': 'y',
  'ŷ': 'y',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
};

/// A language's own letters: each sorts after the letter named, in this order, and is told apart
/// from it. A letter mapped to another of the list counts as that one (Danish ä as æ).
const _own = <String, List<(String letter, String after, List<String> also)>>{
  'da': [
    ('æ', 'z', ['ä']),
    ('ø', 'z', ['ö']),
    ('å', 'z', []),
  ],
  'es': [('ñ', 'n', [])],
  'pl': [
    ('ą', 'a', []),
    ('ć', 'c', []),
    ('ę', 'e', []),
    ('ł', 'l', []),
    ('ń', 'n', []),
    ('ó', 'o', []),
    ('ś', 's', []),
    ('ź', 'z', []),
    ('ż', 'z', []),
  ],
};

/// For [language]: each own letter (and its aliases) → (its letter, after, its rank after that).
final _ownTables = <String, Map<String, (String, String, int)>>{};

Map<String, (String, String, int)> _ownOf(String language) =>
    _ownTables.putIfAbsent(language, () {
      final out = <String, (String, String, int)>{};
      final ranks = <String, int>{};
      for (final (letter, after, also)
          in _own[language.split('-').first] ??
              const <(String, String, List<String>)>[]) {
        final rank = ranks[after] = (ranks[after] ?? 0) + 1;
        for (final c in [letter, ...also]) {
          out[c] = (letter, after, rank);
        }
      }
      return out;
    });

/// [text] for matching in [language]: lower case, accents folded, the language's own letters kept.
String searchFold(String text, String language) {
  final own = _ownOf(language);
  final b = StringBuffer();
  for (final ch in text.toLowerCase().split('')) {
    final o = own[ch];
    b.write(o != null ? o.$1 : (_fold[ch] ?? ch));
  }
  return b.toString();
}

/// [text]'s sort key in [language]: as [searchFold], with each own letter just after its base.
String sortKey(String text, String language) {
  final own = _ownOf(language);
  final b = StringBuffer();
  for (final ch in text.toLowerCase().split('')) {
    final o = own[ch];
    if (o != null) {
      // After every letter that follows the base: U+FFF0 and up sort above all text.
      b
        ..write(o.$2)
        ..writeCharCode(0xFFF0 + o.$3);
    } else {
      b.write(_fold[ch] ?? ch);
    }
  }
  return b.toString();
}

/// Compares two names in [language]'s alphabet; a tie puts the plain letter, then lower case, first.
int compareText(String a, String b, String language) {
  final c = sortKey(a, language).compareTo(sortKey(b, language));
  if (c != 0) return c;
  final l = a.toLowerCase().compareTo(b.toLowerCase());
  return l != 0 ? l : b.compareTo(a);
}
