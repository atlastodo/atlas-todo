import '../html.dart';
import '../layout.dart';

const _pitch =
    'An open-source, end-to-end encrypted to-do app for the web, Android and Linux.';

final home = Page(
  file: 'index.html',
  title: 'Atlas Todo',
  description: _pitch,
  image: 'board.png',
  bodyClass: 'home',
  largeCard: true,
  content: [
    h1('Your tasks, encrypted before they leave your device'),
    p([
      'Atlas Todo is an open-source to-do app for tasks, notes, projects and habits that syncs live '
          'between the web, Android and the Linux desktop, and the server cannot read any of it.',
    ], cls: 'lede'),
    El(
      'div',
      attrs: {'class': 'actions'},
      children: [
        El(
          'a',
          attrs: {'class': 'btn primary', 'href': appUrl},
          children: ['Open the web app'],
        ),
        El(
          'a',
          attrs: {'class': 'btn secondary', 'href': '$repoUrl/releases/latest'},
          children: ['Android APK'],
        ),
      ],
    ),
    p([
      'app.atlastodo.dev is a small test server, free to use and run by the maintainer on their own '
          'hardware and at their own cost, on a best-effort basis. It may be reset or go offline; keep '
          'your own backups or self-host for anything important.',
    ], cls: 'muted note'),
    El(
      'picture',
      attrs: {'class': 'shot'},
      children: [
        El(
          'source',
          attrs: {
            'srcset': 'dark-board.png',
            'media': '(prefers-color-scheme: dark)',
          },
        ),
        El(
          'img',
          attrs: {
            'src': 'board.png',
            'width': '2560',
            'height': '1600',
            'alt':
                'The Atlas Todo web app showing a project as a board, with tasks in columns by section.',
          },
        ),
      ],
    ),
    ul(cls: 'features', [
      li([
        h2('End-to-end encrypted'),
        p([
          'Tasks, notes, projects and habits are encrypted on your devices before they sync, so the '
              'server stores them but cannot read them.',
        ]),
      ]),
      li([
        h2('Works offline'),
        p([
          'Everything is kept on your device and syncs live once you are back online.',
        ]),
      ]),
      li([
        h2('Web, Android, Linux, self-hostable'),
        p([
          'Use it in the browser, on Android or on the Linux desktop, or run your own server with '
              'Docker: see the ',
          a(
            '$coreRepoUrl/blob/main/docs/self-hosting.md',
            'self-hosting guide',
          ),
          '.',
        ]),
      ]),
    ]),
  ],
);
