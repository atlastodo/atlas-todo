// A tiny HTML builder: pages are Dart values, and text and attribute values are always escaped, so
// no page can break its markup.

/// A piece of a page.
sealed class Node {
  const Node();
  void writeTo(StringBuffer out);

  @override
  String toString() {
    final out = StringBuffer();
    writeTo(out);
    return out.toString();
  }
}

/// Text, escaped.
class Text extends Node {
  const Text(this.text);
  final String text;
  @override
  void writeTo(StringBuffer out) => out.write(escape(text));
}

/// An element. [children] are [Node]s or strings (text).
class El extends Node {
  const El(this.tag, {this.attrs = const {}, this.children = const []});
  final String tag;
  final Map<String, String?> attrs;
  final List<Object> children;

  static const _void = {'meta', 'link', 'img', 'source', 'br', 'hr'};

  /// Block elements start on a line of their own, so the output stays readable.
  static const _block = {
    'html',
    'head',
    'body',
    'main',
    'nav',
    'footer',
    'section',
    'div',
    'ul',
    'ol',
    'li',
    'p',
    'h1',
    'h2',
    'h3',
    'meta',
    'link',
    'title',
    'picture',
    'source',
    'img',
  };

  @override
  void writeTo(StringBuffer out) {
    if (_block.contains(tag)) out.write('\n');
    out.write('<$tag');
    for (final MapEntry(:key, :value) in attrs.entries) {
      if (value == null) continue;
      out.write(
        value.isEmpty && key != 'alt' ? ' $key' : ' $key="${escape(value)}"',
      );
    }
    out.write('>');
    if (_void.contains(tag)) return;
    for (final c in children) {
      (c is Node ? c : Text('$c')).writeTo(out);
    }
    out.write('</$tag>');
  }
}

String escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

// The elements the pages use.
El h1(Object c) => El('h1', children: [c]);
El h2(Object c, {String? id}) => El('h2', attrs: {'id': id}, children: [c]);
El h3(Object c) => El('h3', children: [c]);
El p(List<Object> c, {String? cls}) =>
    El('p', attrs: {'class': cls}, children: c);
El a(String href, Object c) => El('a', attrs: {'href': href}, children: [c]);
El strong(Object c) => El('strong', children: [c]);
El code(Object c) => El('code', children: [c]);
El li(List<Object> c) => El('li', children: c);
El ul(List<El> items, {String? cls}) =>
    El('ul', attrs: {'class': cls}, children: items);
El ol(List<El> items) => El('ol', children: items);
El section(List<Object> c, {String? cls}) =>
    El('section', attrs: {'class': cls}, children: c);
