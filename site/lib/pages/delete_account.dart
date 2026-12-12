// The account-deletion page the Play listing links to.

import '../html.dart';
import '../layout.dart';

final deleteAccount = Page(
  file: 'delete-account.html',
  title: 'Delete your account',
  content: [
    h1('Delete your Atlas Todo account'),
    p([
      'Deletion has a 30-day grace period: sign in during those 30 days to cancel it.',
    ], cls: 'lede'),
    section(cls: 'card', [
      h2('In the app'),
      ol([
        li([
          'Open Atlas Todo on Android or the Linux desktop, or the web app at app.atlastodo.dev, '
              'and sign in.',
        ]),
        li(['Go to ', strong('Settings'), ' → ', strong('Account'), '.']),
        li([
          'Tap ',
          strong('Delete account'),
          ' and confirm with your password or passkey.',
        ]),
      ]),
    ]),
    h2('Without the app'),
    p([
      'If you can no longer use the app, email ',
      a('mailto:privacy@atlastodo.dev', 'privacy@atlastodo.dev'),
      ' from the address you signed up with and ask us to delete the account.',
    ]),
    h2('What is deleted'),
    p([
      'Your account is scheduled for deletion and permanently removed after 30 days. Sign in during '
          'those 30 days to cancel. After that, everything tied to the account is deleted: your email '
          'address and login data, sessions, keys, all your encrypted tasks and other content, and your '
          'attachments. Projects you shared stay available to their other members. Nothing is kept '
          'after the 30 days.',
    ]),
    p([
      'This applies to accounts on app.atlastodo.dev. If your account is on a server someone else '
          "runs, ask that server's operator.",
    ]),
  ],
);
