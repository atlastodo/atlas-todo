## v0.2.0

### Upgrading from 0.1

Atlas Todo 0.2 is a new app (Flutter, for Android, the web and the Linux desktop). It does not
read what 0.1 kept on the device, so:

- **Synced to an account:** your data comes back when you sign in to the new app. If you have not
  signed in with 0.1 for a long time, sign in with 0.1 once before updating: 0.2 refuses the older
  password scheme, and that sign-in upgrades the account.
- **Kept only on this device:** before updating, export it from 0.1 (Settings → Data → Export),
  then in 0.2 use Settings → Data → Import. 0.2 reads 0.1's export file.
- **Android** updates in place from the Play Store or the APK; the steps above still apply.
- **Linux desktop:** the Electron tarball (`atlas-desktop-*.tar.gz`) is replaced by the release
  page's `atlas-todo-X.Y.Z-linux-x86_64.tar.gz`; remove the old one after moving your data. With
  Nix, the flake's `atlas-desktop` package now builds the new app.
- **Web:** the server serves the new app at the same address once it is updated.
- **Shared projects:** a commenter on 0.1 can no longer comment once the server runs 0.2; updating
  the app fixes it.

### Features
- Remove the Countdowns screen
- Group phone action sheets and use two-stage hold for drag and menu
- Two-state sidebar with borderless toggle and native-only phone layout
- The first Backspace after a #project or @label keeps the words too
- The first Backspace after a date, p1 or a repeat keeps the words
- The priority and repeat words are highlighted too
- An archived project can be deleted from the Projects screen
- Show completed in a list's view menu adds a Completed group
- Screen readers hear toasts, sync trouble and the end of a focus phase
- Calendar, Stats and an empty project say what will show there
- Export saves a file on every platform, and a passkey-only account can export
- A desktop entry and icons in the release tarball
- Third-party licences and the source address in About
- The server holds the commenter role
- Keep the session in the platform's secure store
- Say when the server needs a newer app
- Folders open Projects with them expanded
- Refused changes, sign-out warning, restore and server check
- Ask the browser to keep the data
- Dev builds are apps of their own, starting with the demo data
- The instance's admin panel in Settings
- Sort and search in the app language's alphabet, ranked
- Everything deleted waits 30 days in Recently deleted
- Favourites are the user's own, as in the original app
- Choose which projects the sidebar shows
- A chime when a focus phase runs out
- Delete my activity after a chosen time
- Sign up with an invite code
- The address keeps the view and the open task
- Every string the app shows is translated
- One device per install, offline export check, web login form for password managers
- Guard Delete all; signing out can remove the data from the device
- Right-aligned settings, Esc discards quick add, web right-click, sidebar order
- Section selection, toasts with Open and Undo, Esc one layer at a time
- Theme-wide Inter, title hover, version in About, aligned settings, quick add notes, shortcuts everywhere
- Add task in a project opens quick add on wide screens too (QA-15)
- Sync badge and details, the title goes home, no sample data on a new install
- The Flutter app replaces the React Native, Electron and TypeScript apps
- Rebuild the landing site in Dart
- Hybrid post-quantum keys, deliveries and safety numbers

### Fixes
- Fit large text on small phones, and name every button for screen readers
- Keep attachments through an import and Undo, and reminders in step with their task
- Signing in again no longer leaves a black screen
- Never delete on the server what this device only lost or has not seen restored
- Show project counts whole, align the Projects and Habits rows, and name the Archive screen in every language
- Make one next occurrence per recurring task, and keep Undo working after a sync
- Clarify Sign out others, enlarge checkboxes, and polish Sign in again on phone
- Harden sync, sharing, cycle rendering, and pin atlas v0.2.0-rc.10
- Lift add button above toast notifications
- Fix json null clearing, project ownership, folder guard, changes race, and read-only tokens
- Enforce commenter read-only role, preserve remote edits, and fix screen lifecycles
- Harden attachments, store, sync, reminders, habits, and input guards
- Keep the session across restarts on passwordless GNOME keyrings
- 0.2 readiness fixes across Linux desktop, Android, site, tests and specs
- Load devices, passkeys and API tokens immediately after sign-in
- Adding a task in a project keeps the field open for the next
- With reduce motion on, a toast stays its full time
- The page's language follows the app's
- The data and sync state live in IndexedDB, not the 5 MB of localStorage
- One copy of the app runs at a time, so two never save over each other
- Secondary and overdue text read on selected rows, the phone's chosen tab is a solid pill
- An unexpected error says so in words, never raw
- Nothing overflows a small phone, the keyboard leaves the buttons in view
- Undo after completing recurring tasks from the toolbar leaves no duplicate
- A data file that does not read is kept aside before it is saved over
- Notifications show in release builds, and a tap that starts the app opens its task
- Sign in again after a server sign-out, the sidebar's order on the phone, dimmed menus
- Every tapped control is a named button the keyboard reaches
- Nothing overflows in longer languages or at larger text sizes
- Pick dates and times in the app's time zone
- Never wipe or overwrite the account after a crash or a sign-out
- Refuse an account on the PBKDF2 password scheme
- Icon buttons are named buttons the keyboard reaches
- White text on a set compose chip
- Chips, tooltips, menus and snackbars in Inter
- Start even when IndexedDB does not answer
- Removing an account's data, failed saves and plain-http servers
- The sync badge's hover hugs the dot and the word evenly
- Hovers match what they light up
- Readable colours and clear selection everywhere
- Keep the Theme for the loading page from the app's start
- The loading page follows the app's Theme setting
- Drop a null check the analyzer flags
- The loading page takes the system theme's background
- Folders sync instead of vanishing after a round
- Month and weekday names keep their language's case
- Never push the defaults filled in for a partly received entity
- Read picked files in the page, so Import works under the CSP
- Add task in a project expands quick add in place on wide screens (QA-15)
- Web fallback fonts from the app's own server; no demo data in released apps
- Native Wayland on Flutter 3.50.2, title bar follows dark mode
- A desktop browser keeps the desktop layout down to 600 px
- Release lint skips the plugins
- Load under the server's Content-Security-Policy
- No Wayland freeze, and a tiled window stays a desktop window

### Changes
- Lists build only the rows in view, and a change costs what it changed

### Documentation
- Show the new trailer in the README
- Update the README pictures
- The Linux upgrade path with Nix, sync's spec status, what Stats' charts expose
- The admin panel's bug reports are 0.1's
- Sign-out, CI and lint details brought up to date; a roadmap
- Tick only what a test covers; mark 0.1 sources as history
- Where the focus chime comes from
- Describe the Flutter app, not 0.1's React Native and Electron apps
- Unique passkey ids and checklists that name real tests
- Screenshots of the Flutter app
- AGENTS.md gives direction; project details move to docs/development.md
- Flutter 3.50.2 from nixpkgs-flutter; self-hosted web fallback fonts

### Maintenance
- 10 dependency updates, 17 maintenance commits (CI, build, tests) ([full list](https://github.com/atlastodo/atlas-todo/compare/v0.1.22...v0.2.0))
