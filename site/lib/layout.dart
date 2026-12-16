// The frame every page shares: head (title, social cards, icons), the top nav and the footer.

import 'html.dart';

const siteUrl = 'https://atlastodo.dev';
const appUrl = 'https://app.atlastodo.dev';
const repoUrl = 'https://github.com/atlastodo/atlas-todo';
const coreRepoUrl = 'https://github.com/atlastodo/atlas';

/// One page of the site.
class Page {
  const Page({
    required this.file,
    required this.title,
    required this.content,
    this.description,
    this.image = 'icon.png',
    this.bodyClass,
    this.largeCard = false,
  });

  /// Where it is written, e.g. `privacy.html`.
  final String file;

  /// The page's own title; the site's name is added after it (except on the home page).
  final String title;
  final String? description;

  /// The social card's image, from `static/`.
  final String image;
  final String? bodyClass;
  final bool largeCard;
  final List<Object> content;

  bool get home => file == 'index.html';
  String get fullTitle => home ? title : '$title · Atlas Todo';
  String get url => home ? '$siteUrl/' : '$siteUrl/$file';
}

El _meta(Map<String, String> attrs) => El('meta', attrs: attrs);

String render(Page page) {
  final head = El(
    'head',
    children: [
      _meta({'charset': 'utf-8'}),
      _meta({
        'name': 'viewport',
        'content': 'width=device-width, initial-scale=1',
      }),
      El('title', children: [page.fullTitle]),
      if (page.description != null)
        _meta({'name': 'description', 'content': page.description!}),
      _meta({
        'name': 'theme-color',
        'content': '#ffffff',
        'media': '(prefers-color-scheme: light)',
      }),
      _meta({
        'name': 'theme-color',
        'content': '#09090b',
        'media': '(prefers-color-scheme: dark)',
      }),
      El(
        'link',
        attrs: {'rel': 'icon', 'href': 'favicon.svg', 'type': 'image/svg+xml'},
      ),
      El('link', attrs: {'rel': 'apple-touch-icon', 'href': 'icon.png'}),
      _meta({'property': 'og:type', 'content': 'website'}),
      _meta({'property': 'og:site_name', 'content': 'Atlas Todo'}),
      _meta({'property': 'og:title', 'content': page.fullTitle}),
      if (page.description != null)
        _meta({'property': 'og:description', 'content': page.description!}),
      _meta({'property': 'og:url', 'content': page.url}),
      _meta({'property': 'og:image', 'content': '$siteUrl/${page.image}'}),
      if (page.largeCard)
        _meta({'name': 'twitter:card', 'content': 'summary_large_image'}),
      El('link', attrs: {'rel': 'stylesheet', 'href': 'style.css'}),
    ],
  );
  final nav = El(
    'nav',
    children: [
      El(
        'a',
        attrs: {'class': 'brand', 'href': './'},
        children: [
          El('img', attrs: {'src': 'favicon.svg', 'alt': ''}),
          'Atlas Todo',
        ],
      ),
      a('privacy.html', 'Privacy'),
      a(repoUrl, 'GitHub'),
      a(appUrl, 'Open app'),
    ],
  );
  final footer = El(
    'footer',
    children: [
      ul([
        li([a('privacy.html', 'Privacy')]),
        li([a('delete-account.html', 'Delete account')]),
        li([a('$repoUrl/issues', 'Report a bug')]),
        li([a(repoUrl, 'GitHub')]),
      ]),
    ],
  );
  final body = El(
    'body',
    attrs: {'class': page.bodyClass},
    children: [
      El('main', children: [nav, ...page.content]),
      footer,
    ],
  );
  final html = El('html', attrs: {'lang': 'en'}, children: [head, body]);
  return '<!doctype html>$html\n';
}
