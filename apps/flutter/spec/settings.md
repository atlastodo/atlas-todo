# Settings

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/SettingsScreen.tsx`, `screens/settings/*`, `nav/settingsNav.ts`, `hooks/usePreferences.ts`.
Flutter: `lib/ui/screens/settings.dart` (SettingsScreen), `lib/data/store.dart` (Preferences).

One section at a time on wide screens (a section list on the left), and on phones a horizontal pill bar switching sections in place (SE-P-1). Sections in scope:

- **SE-1 Appearance**: theme (System/Light/Dark), accent (6), language (L10N-1).
- **SE-1b Readable colours** ("Bold selection", picked from the schemes in `theme.dart`): every
  text colour reads at 4.5:1 or more against the surface it sits on, in both themes and with every
  accent: body, secondary and faint text, accent text and links, overdue red, done green. Text and
  icons on an accent fill are white, and the fill is dark enough for that (the accent's 600 shade).
  A chosen option (choice and filter chips, segmented controls) is a solid accent fill with white
  text, so it stands out from the outlined ones around it; colour marks it, not weight (no bold).
  The phone tab bar's chosen tab is a solid accent pill behind a white icon, its label (on the bar,
  under the pill) in the accent's text shade. The same holds on highlighted surfaces: secondary,
  faint and overdue text read at 4.5:1 on hover, a selected sidebar item and a selected task row. Material's
  controls take these from the app's theme, never from Flutter's generated palette, and no screen
  restyles them on its own. Test `theme_test`.
- **SE-2 Sidebar**: which smart lists show in the sidebar, and **Projects in menu** ("Choose which
  projects appear in the sidebar."): a fold-out list with a switch per project and folder, all on
  by default, so a project shared with you shows up. One switched off leaves the sidebar's and the
  phone menu's project tree (a folder takes what is inside with it), never Projects, pickers or
  favourites. Synced as `project_pinned` (project id → on), a setting of the user's own, not of the
  project, so one member's choice never hides it for the others. Test `settings_screen_test`.
- **SE-3 Tasks & gestures**: default view, **swipe right action**, **swipe left action**, toast duration,
  **smart dates in quick add** (off: date and time phrases stay in the title), **haptic feedback**.
- **SE-P-1** On phones a horizontal, scrolling pill bar under the header switches sections in place
  (no pushed page). Test: `settings_screen_test`.
- **SE-4 Calendar & time**: week start, show week numbers, **time format** (24-hour, 12-hour, or
  Auto: the device clock, else the region's), **date format** (Auto/Short/Medium/Long, each with a
  preview; Auto is Medium) and **region format** (15 regions after todo-core's `regions.ts`, or the
  app's own "8 Oct" English). The region decides day/month order and month names in due chips and
  full dates. Older `use_24h` settings carry over. Tests: `format_test`.
- **SE-5 Features**: Habits, Stats and Focus timer (FO-1, FO-4) on/off (hides their nav entries; turning one off
  leaves its open view for Today).
- **SE-6 Labels**: rename, recolour, delete labels.
- **SE-7 Data**: export JSON, import JSON, delete everything.
- **SE-7b** A new install starts empty: no sample tasks, projects or habits, with or without an
  account, so creating an account or signing in on a new device never brings samples along. A
  released app has no way to load samples; only a debug build (`flutter run`) offers Restore demo
  data, for development (it empties the trash too). Test: `sidebar_polish_test`.
- **SE-7c Dev builds** (debug builds: devenv's `flutter:linux`, `flutter:android`, `flutter:web`)
  never touch a real install's data or account. Each is an app of its own: on Android the id
  `….dev` named "Atlas Todo Dev", beside the real app; on Linux the application id
  `dev.sejder.atlastodo.dev`, so its own data folder, with the window titled "Atlas Todo Dev"; on
  the web its own origin (the dev server's port). A dev build's first launch starts signed out
  with the sample data instead of empty, and keeps your changes between launches; Restore demo
  data starts over. It only talks to a server once you sign in, suggesting the local dev server.
  Test: `demo_test`.
- **SE-8 About**: version, licence (AGPL-3.0-only), keyboard shortcuts (not on phones, N-10). The
  version is the running build's own (`X.Y.Z` or `X.Y.Z-rc.N`, with its build number), so it says
  which build a device or a web server is running.
- **SE-8b** About also lists the **Third-party licences** (Show: the licence of every package,
  font and engine the build ships, Inter's among them) and the **Source code**: the repository's
  address (`https://github.com/atlastodo/atlas-todo`), shown and copied with Copy, as the AGPL
  asks of a program people use over a network or install.
- **SE-9** In every section a row's control sits at the row's right edge, wide or narrow (narrow:
  under the label, still at the right). Every dropdown has the same width, its value centred in it
  and its arrow at its right, so the dropdowns line up down the page whatever their values. Test:
  `settings_screen_test`.

- **SE-H-1** Haptic feedback (on by default) gates every vibration: tab switches, opening the menu
  and the task menu, completing a task, checking in a habit, swipe thresholds, drag lift and drop.

Checklist: ✅ SE-1…SE-9, SE-1b, SE-7b, SE-7c, SE-8b, SE-P-1 (`settings_screen_test`, `theme_test`, `sidebar_polish_test`, `demo_test`), SE-H-1 (`haptics_test`), TZ-1…2 (`timezone_test`), DT-1…4 (`transfer_test`, `account_security_test`, `passkeys_test`), DT-5 (manual), DT-6 (`storage_test`), IM-1…3 (`importers_test`), OB-1…4 (`onboarding_test`), L10N-1…4 (`i18n_test`, `collate_test`), AD-1…4 (`admin_test`). Wide
screens show the section list beside the section; phones switch sections in place via a horizontal pill bar (SE-P-1).

## Time zone

- **TZ-1** Settings → Formatting → Time zone opens a searchable list of IANA zones (with their
  current UTC offset), "Follow the device" first. A pinned zone (`timezone`, synced) sets where days
  start and end and how every time is shown, and every date and time picked (the due and start
  dialogs and their times, a reminder's day and time) is that zone's; '' follows the device.
  Test: `timezone_test`.
- **TZ-2** While following the device, the device zone last seen is kept (`last_seen_timezone`,
  synced, seeded silently on first run). When the device reports a different zone (at start or on
  returning to the foreground) a dialog says "Your device moved from X to Y" and offers Reschedule
  (every open task's due instant moves so it reads the same on the clock, `shiftWallClockToZone`)
  or Keep as-is; either answer records the new zone. Tests `timezone_test`.

## Export and import

- **DT-1** Settings → Data → Export… writes atlas-todo's bundle (`{app: "atlas-todo", version: 1,
  exportedAt, entities: {kind: [{id, fields}]}}`, todo-core `dataTransfer.ts`) to a file named
  `atlas-todo-export-YYYY-MM-DD.json` where the user picks: the desktop's save dialog, Android's
  "save to…" picker (no storage permission), a download on the web. Cancelling saves nothing; a
  file that cannot be written says so. There is no clipboard fallback.
- **DT-2** Signed in, the export first asks for the account password (the file is plaintext); it
  must open the account's root key slot. A passkey-only account confirms with its passkey instead
  (SY-PK-5; test `passkeys_test`). A wrong one says so and asks again. Offline, the password
  is checked against the slot this device kept from its last check or sign-in (core's
  `passwordCheck`), so exporting works without a connection; only a device that never had one
  online says to try again when online. Test: `account_security_test`.
- **DT-3** Import… opens a file (or takes pasted text where files cannot be opened) and merges it:
  each imported field wins over the device's, nothing the file lacks is deleted (attachments, which
  no file carries, stay as they are, with their files and keys, uploaded or not), unknown kinds and
  non-canonical ids are skipped, and the port's older export format is read too. The merge is one
  undo step; the toast offers Undo. Tests `transfer_test`.
- **DT-3b** On the web a picked file (an import, another app's export, an attachment) is read in
  the page itself, so opening files works under the server's CSP (N-14: no `blob:` in
  `connect-src`). Checked in a browser under that CSP (manual).

- **DT-4** Settings → Data → Start empty → Delete all is guarded, since nothing else in the app
  removes so much at once:
  - the dialog says what goes (how many tasks, projects and habits) and where: signed in, on every
    device signed in to the account and on the server, through sync; otherwise on this device;
  - "Save an export first" is on by default, and the deletion goes ahead only once that export is
    saved (DT-1, with DT-2's password when signed in); cancelling it cancels the deletion;
  - Delete stays disabled until DELETE is typed;
  - afterwards a toast offers Undo, which brings everything back (on every device, signed in).
  Test: `transfer_test`.

- **DT-5** On the web the data lives in the browser, which may delete it to free space (Safari after
  seven days without a visit), unsynced changes with it. Once the app has started and onboarding is
  done, while the browser has not promised to keep it (`navigator.storage.persisted()`), the app
  explains once: "Keep your data on this device" with the reason, **Keep my data** (which calls
  `navigator.storage.persist()`) and **Not now**; after either it is not shown again. A refusal says
  "The browser didn't agree" and that Settings → Data can ask again. Settings → Data shows **Data on
  this device**: protected ("The browser has promised not to delete it on its own.") or at risk
  (the reason, with **Ask again**). Android and the desktop show neither: their storage is not
  evicted. Checked in a browser (manual: widget tests never run as the web).
- **DT-6** A save that fails on this device (the browser's storage full, the disk full) is never
  silent: a banner over the content says "Changes can't be saved on this device" with "The
  storage for Atlas on this device is full. Changes made now are lost when the app closes, unless
  they sync first. Free up space, or remove large attachments." It goes once a save succeeds
  (the app keeps trying with each change). On the web, attachment files are kept in IndexedDB,
  apart from the app's data in localStorage, so they never fill the space the data needs. Test:
  `storage_test` (the banner); the web store is checked in a browser (manual).

## Import from other apps

- **IM-1** Settings → Data → From another app → Todoist… takes one project's CSV export or the
  backup zip (one CSV per project). The file name names the project (Inbox stays the Inbox);
  `view_style=board` keeps the board; section rows start sections; INDENT nests subtasks; `@word`s
  become labels; DESCRIPTION is the notes and note rows become comments; priorities keep their p1–p4;
  dates and the repeats Atlas can follow ("every friday at 16:00", "every! 2 weeks", "every 15th",
  "every jan 5", "… starting oct 20") carry over in the row's time zone; a deadline stands in only
  when there is no date; minute durations become estimates.
- **IM-2** TickTick… takes the CSV backup: lists become projects (Inbox the Inbox), kanban columns
  sections in their column order, tags labels, `parentId` subtasks; priorities 5/3/1/0 map to
  P1/P2/P3/none; completed rows keep their completion time and abandoned ones are archived;
  all-day dates fall at the end of that day in the row's zone; supported RRULEs carry over.
- **IM-3** Before merging, a dialog lists what the file holds and what could not come along
  (unsupported repeats or dates, assignees, reminders, folders…). Ids derive from the user and the
  source, so importing the same file again updates instead of duplicating. The merge is one
  undoable change. A file that is not such an export says so. Tests `importers_test` (ported from
  `importTodoist.test.ts`, `importTicktick.test.ts`).

## Setup wizard

- **OB-1** A first run on a device (nothing saved before) opens the setup wizard over the app,
  until it is finished or skipped (`onboarding_completed`). Steps: Welcome (local-first, private,
  syncs) → when signed out, an account choice (Create an account / Sign in, which show the sign-in
  form and carry on once signed in; or Use this device only) → Make it yours (theme, accent, live
  preview) → Time & home view (home view, week start, time and date format) → Pick your tools
  (focus timer, habits, stats, smart dates, reminders) → You're all set (an optional
  first task, added through quick add).
- **OB-2** Choices apply as they are made. Skip setup closes it for good; Back returns a step (from
  the sign-in form and the step after it, to the account choice). Signing in to an account that already
  exists closes the wizard (marked done): the account brings its own settings. Creating an account
  carries on with the steps. After finishing with reminders on,
  the permissions sheet (RM-5) follows if something is missing. Phones show it full screen.
  You're all set sums up the choices in words (the accent by its name, "Rose", not its key).
- **OB-4** Nothing overflows on a phone down to 320 points wide, with text up to twice its size:
  the step dots wrap, and the buttons share the width and wrap their labels. With the keyboard up
  the buttons stay above it. Test: `onboarding_test`.
- **OB-3** Settings → About → Setup wizard → Run again. Tests `onboarding_test`.

## Language

- **L10N-1** Settings → Appearance → Language picks the app's language from English, Dansk,
  Deutsch, Español, Français, Italiano, Nederlands, Polski and Português (Brasil) (`language`, which
  quick add's second date language also follows). Text comes from `assets/locales/<lang>.json`,
  looked up by their English wording, plus supplementary strings in `assets/locales/extra/<lang>.json`;
  anything untranslated stays English. Where English has one word for two meanings the supplement
  holds the second under `<word>#<context>` ("Archive#place": the screen, not the action). Material's date pickers and dialogs follow too. Switching
  redraws at once. On the web the page's `lang` follows (`pt-BR` for Português), so a screen reader
  pronounces the text in its language (checked in a browser, manual). Tests `i18n_test`.
- **L10N-2** Every text the app shows (labels, buttons, menus, dialogs, toasts, empty states,
  errors, the setup wizard, the command palette, activity lines) goes through the catalogs. A
  sentence with a value in it is one string with a `{{name}}` placeholder, never English pieces
  joined in code, so a language can put the value where it belongs. A count picks its form by the
  language's plural rules: one/other, with 0 counting as one in French and Portuguese, and
  Polish's one/few/many (the original's `_few`/`_many` keys, or `<other text>#few`/`#many` in the
  supplement). Not translated: what the user wrote, names (Atlas Todo, Todoist, TickTick, passkey
  providers), the debug-only demo data, and log lines. Tests `i18n_test`.
  - Month and weekday names come from the app language and keep its case: "december", "onsdag"
    in Danish, "Dezember" in German. Only a label that starts with one capitalises its first
    letter ("Onsdag, 9 december"); a month on its own as a heading is capitalised ("December 2026").
    After a day the month takes the form the language uses there (Polish "9 grudnia"; on its own,
    "Grudzień"). Test `i18n_test`.
- **L10N-4** Sorting by name and searching follow the app language's alphabet (core
  `collate.dart`). Accents and ligatures fold onto their base letters (é → e, ç → c, ß → ss,
  æ → ae, ø → o), so "Éclair" sorts among the E's and "cafe" finds "Café", except for letters the
  language counts as its own: Danish æ, ø, å (ä as æ, ö as ø), after z; Spanish ñ after n; Polish
  ą ć ę ł ń ó ś ź ż, each after its base letter. Those sort in their place and only match
  themselves (in Danish "o" does not find "ø"). Upper and lower case are equal; a tie puts the
  plain letter first. Sort by name in lists, projects, habits and the focus task picker use it.
  Test `collate_test`.
- **L10N-3** Every string the app passes to the catalogs has a translation in every language, and
  each translation keeps its English text's placeholders. Test `i18n_test` (it reads every
  `tr`/`trn` literal in `lib/`, so a new string without translations fails it).

## Admin

The instance's admin tools, as the original's admin panel, straight on the server's `/admin/*`
routes. Tests `admin_test`.

- **AD-1** Settings has an **Admin** section only for an account the server marks as an admin
  (`is_admin` from `GET /auth/me`, asked once a session starts). Anyone else never sees it, and a
  link to it opens Account instead. Its tabs: Error reports, Users, Instance.
- **AD-2 Error reports**: Unresolved / Resolved / All, newest first, each with its kind, message,
  platform, version, who reported it (or "Not signed in") and when. Opening one shows the stack,
  the recent actions and the details, with Copy report, Mark resolved / Reopen and Delete incident
  (confirmed). Clear all deletes what the current filter shows (confirmed, counting them).
- **AD-3 Users**: newest first, searchable by email or name. Each shows its badges (Admin,
  Disabled, Pending deletion with the days left) and when it joined and last signed in. Its
  actions, each confirmed: Make admin / Remove admin, Disable / Enable account, Sign out devices,
  Delete account (scheduled in 30 days). An account whose admin rights come from the server's
  configuration says so and cannot be promoted or demoted here. What the server refuses (the last
  admin, disabling yourself) shows "The change was refused".
- **AD-4 Instance**: Allow new signups (off: only an invite signs someone up); Delete activity
  after (Never / 30 / 90 / 365 days, for every account, AC-4). **Signup invites**: New invite makes
  a single-use code valid 7 days and shows its link (`<this server>/signup?invite=CODE`, SY-A-1b)
  once, with Copy link; pending invites are listed with when they were made and expire, each with
  Revoke. **Admin activity** lists the audit log, newest first: who did what to whom, and when.
