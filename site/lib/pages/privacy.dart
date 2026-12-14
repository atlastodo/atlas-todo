// The privacy notice (the Play listing links to it). Its history is this file's history.

import '../html.dart';
import '../layout.dart';

final privacy = Page(
  file: 'privacy.html',
  title: 'Privacy notice',
  content: [
    h1('Privacy notice'),
    p(['Last updated 14 December 2026'], cls: 'muted'),
    p([
      'This notice covers the Atlas Todo apps (web, Android and Linux desktop) and the server at ',
      strong('app.atlastodo.dev'),
      ', which the Atlas Todo project runs. If you use the apps with a server someone else runs, '
          "that server's operator decides what happens to your data there, and this notice applies "
          'only to the apps themselves.',
    ]),
    section(cls: 'callout', [
      h2('The short version'),
      ul([
        li([
          'Your tasks and everything in them are end-to-end encrypted on your device. We store them '
              'but cannot read them.',
        ]),
        li([
          'We need your email address to run your account. We never sell or share it.',
        ]),
        li([
          'No ads, no analytics, no tracking, no third-party SDKs that collect data.',
        ]),
        li([
          'You can delete your account and all its data from the app at any time.',
        ]),
      ]),
    ]),
    El(
      'div',
      attrs: {'class': 'toc', 'role': 'navigation', 'aria-label': 'Contents'},
      children: [
        strong('Contents'),
        ul([
          for (final (id, label) in _sections) li([a('#$id', label)]),
        ]),
      ],
    ),
    h2('What we store', id: 'store'),
    h3('Account data'),
    ul([
      li(['Your email address and optional display name.']),
      li([
        'A hash of a login value derived from your password. Your password itself never leaves your '
            'device.',
      ]),
      li([
        'When the account was created, its active sessions (sign-in tokens) and the dates they were '
            'used.',
      ]),
      li(['Your public keys and your encrypted (wrapped) private keys.']),
    ]),
    h3('Your content, encrypted'),
    p([
      'Task titles, notes, dates, priorities, recurrence, reminders, projects, sections, labels, '
          'comments, saved filters, settings, focus sessions, habits and attachments (including their '
          'file names) are encrypted on your device with AES-256-GCM before they are sent. The server '
          'stores the encrypted data and passes it between your devices and the people you share '
          'projects with. We do not have the keys and cannot decrypt it.',
    ]),
    h3('Metadata the server can see'),
    p([
      'To sync and to enforce sharing, the server can see, for every change you make:',
    ]),
    ul([
      li([
        'the item\'s random id, whether it is a project, an attachment, a membership or a sealed '
            'todo item (',
        code('todo.sealed'),
        '), and an opaque field tag per field — so the server sees that the same field of an item '
            'changed again and how many fields an item has, not which field it is (except a '
            'project\'s ',
        code('deleted_at'),
        ' and ',
        code('archived_at'),
        ' names, which keep archiving and deleting a shared project owner-only, and an '
            'attachment\'s blob hashes);',
      ]),
      li([
        'when the change was made, the approximate (padded) size of the encrypted value, and which '
            'account pushed it;',
      ]),
      li([
        'which shared project an item belongs to (none for your own unshared items), and who is a '
            'member of which shared project and with which role;',
      ]),
      li(['the size and hash of each encrypted attachment.']),
    ]),
    p([
      'Data written before sync protocol 7 (from 0.1 apps) keeps its older plaintext item kinds, '
          'field names and links (including which project a task belongs to and who it is assigned '
          'to) until your app migrates it on first sync after updating. The full technical list is '
          'in ',
      a('$coreRepoUrl/blob/main/SECURITY.md', 'SECURITY.md'),
      '.',
    ]),
    h3('Bug reports'),
    p([
      'From version 0.2 the apps send no bug or crash reports. Up to 0.1 you could choose to send '
          'one from the app; it contained technical diagnostics (app version, platform, error message '
          'and stack trace) and never your task content, and only the newest reports are kept.',
    ]),
    h3('IP addresses'),
    p([
      'Your IP address is used in memory for rate limiting (to stop password guessing and abuse) '
          'and is not written to the database. The server is reached through Cloudflare, which '
          'processes connection data as our network provider; see ',
      a(
        'https://www.cloudflare.com/privacypolicy/',
        "Cloudflare's privacy policy",
      ),
      '.',
    ]),
    h3('On your device'),
    p([
      'The apps keep a local copy of your synced data so they work offline. That copy is stored in '
          "the app's private storage on your device and is not encrypted by the app beyond what your "
          'operating system provides.',
    ]),
    h3('Update checks'),
    p([
      'The apps contain no analytics or tracking and talk only to the server you sign in to. From '
          'version 0.2 they make no other connections: no update checks, and the fonts ship inside the '
          'app. Versions up to 0.1 had two exceptions that send no account data or content: when it '
          "starts, the Android app asks Expo's update service (",
      code('u.expo.dev'),
      ', run by Expo) whether a newer version of the app\'s code is available, and the Linux desktop '
          'app, unless installed through Nix, asks the GitHub Releases API once a day whether a new '
          'release exists (start it with ',
      code('--no-update'),
      ' or set ',
      code('ATLAS_DISABLE_UPDATE=1'),
      ' to turn that off). Both services see your IP address when the app asks.',
    ]),
    h2('Why we process it', id: 'why'),
    p([
      'We process this data only to provide the service you signed up for: to run your account, '
          'sync your data between your devices and the people you share with, and keep the service '
          'secure (legal basis: performance of a contract and our legitimate interest in security, GDPR '
          'Art. 6(1)(b) and (f)).',
    ]),
    h2('Sharing', id: 'sharing'),
    p([
      'We do not sell, rent or share your data with anyone, and we do not use it for advertising. '
          'The only other party involved is Cloudflare, which carries the network traffic. The server '
          'itself runs on hardware we operate in Denmark (EU). Members of a project you share can see '
          "that project's content, as you would expect.",
    ]),
    h2('How long we keep it', id: 'retention'),
    ul([
      li(['Your data is kept while your account exists.']),
      li([
        'When you delete your account, it is scheduled for deletion and permanently removed after '
            '30 days, together with your encrypted content, keys, sessions and attachments. Signing in '
            'during those 30 days lets you cancel the deletion.',
      ]),
      li(['Old sync history is pruned automatically.']),
    ]),
    h2('Your rights', id: 'rights'),
    p([
      "You can export your data from the app's settings and delete your account (",
      a('delete-account.html', 'how'),
      '). Under the GDPR you also have the right to access, correct, restrict or object to '
          'processing, and to complain to a supervisory authority (in Denmark: ',
      a('https://www.datatilsynet.dk', 'Datatilsynet'),
      ').',
    ]),
    h2('Children', id: 'children'),
    p(['Atlas Todo is not directed at children under 13.']),
    h2('Changes', id: 'changes'),
    p([
      'We will update this page when the way we handle data changes. The history of this page is '
          'public in the ',
      a(
        '$repoUrl/commits/main/site/lib/pages/privacy.dart',
        "project's repository",
      ),
      '.',
    ]),
    h2('Contact', id: 'contact'),
    p([
      'Questions or requests about your data: ',
      a('mailto:privacy@atlastodo.dev', 'privacy@atlastodo.dev'),
      '.',
    ]),
  ],
);

const _sections = [
  ('store', 'What we store'),
  ('why', 'Why we process it'),
  ('sharing', 'Sharing'),
  ('retention', 'How long we keep it'),
  ('rights', 'Your rights'),
  ('children', 'Children'),
  ('changes', 'Changes'),
  ('contact', 'Contact'),
];
