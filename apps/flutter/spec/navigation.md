# Navigation

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `app/(drawer)/_layout.tsx`, `ui/AppDrawerContent.tsx`, `ui/MobileBottomNav.tsx`, `ui/FloatingAddButton.tsx`,
`ui/CommandPalette.tsx`, `ui/ShortcutsHelp.tsx`, `nav/navModel.ts`; core `hotkeys.ts`.
Flutter: `lib/ui/shell.dart`, `lib/ui/nav.dart`.

- **N-1** Wide (non-phone, ≥ 600 px on web/desktop or ≥ 900 px on native tablets): a sidebar with the app title, sidebar toggle; Today, Upcoming, Inbox, All tasks
  (Assigned to me, Notifications when they apply); then My projects (PF-2) and the saved filters shown
  in the sidebar; then Projects, Calendar, Filters, Habits, Stats, Focus, Activity; then
  Completed, Archive, Recently deleted. Counts on the right for Today (overdue in red) and Inbox. Test: `sidebar_polish_test`.
- **N-1b** The app's icon and name at the top of the sidebar are one button: it goes to the start
  view (SE "Open on"; Today when that is "Last visited"). With a mouse it shows the sidebar items'
  hover highlight and a pointer cursor. It lines up with the items below it: the globe sits in
  the items' icon column (same left edge and width) and the name starts where their labels start,
  and its hover highlight has the items' inset and shape. Test: `sidebar_polish_test`.
- **N-2** The sidebar has two states — **open** (full 280 px panel) or **closed** (hidden, giving
  the content full width) — toggled by the same panel-left icon (in the sidebar header when open,
  and overlaid borderless at the top-left corner of the page when closed). There is no icon-only
  rail state.
- **N-2d** Outside the phone layout every page's title sits at the same height, whatever buttons or
  subtitle its header has, with its icon, its buttons and the closed sidebar's toggle centred on
  it. Test: `layout_width_test`.
- **N-2b** In a narrower window (600–1199 logical px, as when tiled or half-screen) the sidebar
  starts closed, to give the list room. Its top-left toggle opens it inline for this session,
  without changing the saved choice that wide windows (≥ 1200 px) use. Test: `layout_width_test`.
- **N-2c** On web and desktop below 600 logical px (including phones using the web app), the sidebar
  starts closed and its top-left toggle opens the full sidebar as a slide-over drawer over a dimmed
  backdrop; picking a view, tapping its header toggle, tapping outside or pressing Esc closes it.
  Test: `layout_width_test`, `escape_test`.
- **N-3a** "Phone" below means the native phone layout: **only** native Android and iOS apps under
  900 logical px of width (native tablets ≥ 900 px keep the sidebar). Desktop apps and the web
  (including mobile browsers and installed PWAs) **never** use the phone layout; below 600 px they
  use N-2c instead. Every phone-layout decision goes through `isPhone` (`lib/ui/widgets/sheet.dart`).
  Test: `layout_width_test`.
- **N-3** Phones: a bottom tab bar **Inbox · Today · Upcoming · Menu**. Menu opens an 85%-height
  bottom sheet (N-3b) with Undo/Redo, the sync status and large rows in the sidebar's order (N-1):
  Search, Today, Upcoming, Inbox, All tasks, Assigned to me, Notifications; My projects (as the
  sidebar shows them, PF-2) and the saved filters shown in the sidebar; Projects, Calendar,
  Filters, Habits, Stats, Focus, Activity; Completed, Archive, Recently deleted; then
  Settings. The groups are split by lines, with My projects the only heading. A row goes there and
  closes the sheet. A long
  press on a project or filter opens its actions (edit, favourite, archive, delete) in a second
  sheet. Test: `menu_sheet_test`.
  Each page has a large title and a search icon. A floating **+** adds a task (see QA-6).
- **N-4** Ctrl/Cmd+K opens the **command palette**: search tasks, jump to views and projects, run commands.
  - **PA-2** Ranking is fuzzy (core `fuzzy.dart`, ported from `fuzzy.ts` with its tests): the query's
    letters in order, contiguous and early runs first. Each command also answers to keywords
    ("go to view", "preferences" for Settings, a filter's query); a keyword-only match ranks a little
    lower.
  - **PA-4** Task search (the Search view and sheet, and the palette's tasks) matches the words
    anywhere in a task's title or notes, in the app language's alphabet (L10N-4), open and
    completed. Open tasks come first, then completed ones; within each, title matches before
    notes-only ones, then by match quality, as todo-core's `searchTasks`: a match at the start of
    the text or of a word, and a whole word, rank higher, then earlier ones. Equal matches keep the
    list's order. Test `search_test`.
  - **PA-3** Habits and routines are targets (while habits are on) and open their page; a habit's hint
    names its routine. Tests: `fuzzy_test`, `palette_test`.
  - **PA-5** Folders are targets too (hint "Folder"; keywords "folder projects"). A folder is not a
    page (PF-1), so choosing one opens Projects with it and the folders above it expanded. Test:
    `palette_test`.
- **N-5** Shortcuts (not while typing): `/` search, `?` shortcuts help, `h` habits (a dialog, H-12), `q`/`a` quick add,
  `j`/`k` move the cursor, `o`/Enter open, `c`/`x` complete, `t` reschedule, F2 rename (L-R-1), `#`/Delete/Backspace
  delete. Esc clears selection. Ctrl/Cmd+C copies, Ctrl/Cmd+X cuts (copies, then deletes with Undo),
  Ctrl/Cmd+D duplicates: the selected tasks, else the cursor row. Copying writes the original's
  readable block (`- title (due …, p2, @label, #Project/Section)`, notes indented).
- **N-5b** The shortcuts help (`?`, the palette's "Keyboard shortcuts", Settings → About) is a
  dialog sized like the command palette, never taller than the window: its header (the title, at
  the size of the palette's text, and an × that closes it) and its Close button stay put while the
  groups between them scroll. When the dialog is at least 560 px wide, the groups go in two
  columns, balanced by row count and in their listed order, so on a desktop window every group
  shows without scrolling. Esc closes it. Test: `shortcuts_test`.
- **N-6** The app opens on the default view (setting: Today, Upcoming, Inbox, All tasks, or Last
  visited). With Last visited it reopens the view open when the app was left, if that view still
  exists (a project not archived, the habits screen not turned off), else Today. Remembering a view
  is saved but is not an undoable change.

- **N-7** On desktop and web (`!isPhone`) `q`/`a` focus the screen's inline quick add when it has one;
  otherwise, and on native phones, they open the compose dialog.

- **N-8** Bottom sheets (drawers: the Menu, task detail, plan my day, habits, sort/view options,
  reminders, task actions, reschedule) close with a pull down from anywhere on them, as atlas-todo's
  (`ui/useSheetDismiss.ts`, `ui/SheetScroll.tsx`):
  - The handle and the sheet's still parts drag it. Every pull moves the sheet one to one with
    the finger and closes it by the same rule, wherever it started.
  - A pull on scrolling content scrolls it while it can; once the content is at its top, the same
    pull drags the sheet down. Content scrolled down is scrolled back first: the sheet only follows
    from the top.
  - From the moment the sheet moves until the finger lifts, the finger drives the sheet both ways
    (pulling back up raises it) and the content does not scroll.
  - On release the sheet closes when pulled more than 80 px or flicked faster than 400 px/s,
    otherwise it springs back. A sheet that guards unsaved input asks first, and stays open if
    kept.
  - Not the compose sheet (QA-6), which only closes from its controls, so a draft is never lost to
    a stray pull.
  Flutter: `lib/ui/widgets/sheet.dart` (`showSheet`). Test: `sheet_pull_test`.

- **N-8b** Phone action sheets (general rule): on phones (`isPhone`), every action menu (a task's
  menu, the select-mode bulk menu, a project's, folder's, section's, filter's, habit's or
  routine's actions, the priority picker) opens as a grouped bottom action sheet with a consistent
  structure:
  - Header with the item's title and an optional context subtitle (e.g. project/section and due date,
    or selection count).
  - Optional labeled quick-control sections above the rows (never bare unlabeled icons — every quick
    action shows a readable text label, and each quick-control section has a clear heading).
  - Actions organized into rounded surface groups with inset dividers between rows, optional
    uppercase group headings, and destructive / put-away actions (`Archive`, `Delete`) separated in
    their own bottom group.
  Flutter: `showActionSheet` / `SheetActionGroup` in `lib/ui/widgets/sheet.dart`.

- **N-8c** Phone long-press & drag disambiguation (general rule): on touch, a long press opens the
  item's action menu **as soon as the hold threshold is reached while the finger is still down**,
  with haptic feedback — never waiting for the finger to lift. Where items can also be dragged to
  reorder or move (project lists, manual-sorted smart lists, board cards, habits in All), holding
  uses a two-stage gesture:
  - Moving before the arm delay (~220 ms) scrolls or swipes normally.
  - At the arm delay (~220 ms) without moving, the row gives subtle in-place press feedback and a
    light haptic **without** entering the drag/move animation.
  - Once armed, moving the finger (> 10 px) immediately enters the drag/move animation; holding
    still until the menu threshold (~460 ms) opens the action sheet immediately while still holding.
  - On non-draggable rows (or in select mode), holding still opens the action sheet directly while
    held.
  Flutter: `TwoStageDraggable` / `TwoStageHoldDragRecognizer` in `lib/ui/widgets/hold_drag.dart`.

- **N-9** On phones Search (the menu's row, the palette's command) opens a search sheet with the
  field focused and the keyboard up; results open the task. Wide screens keep the Search view.
- **N-10** Phones show no keyboard hints: no "(Ctrl+K)" in search, no "(Esc)" in tooltips, no
  shortcut column or "Keyboard shortcuts" command in the palette, no Keyboard shortcuts row in
  Settings → About.

- **N-11** A sheet, dialog or view opens at most once at a time. Asking for one that is already
  open, or still opening or closing (a second tap, a double tap, a shortcut pressed again), does
  nothing, so it never has to be closed twice. Different ones still stack (a picker over the
  compose sheet, a subtask's detail over its parent's). Flutter: every `show…`/`pick…` entry point
  goes through `openOnce` (`lib/ui/widgets/sheet.dart`).

- **N-12** The app wears the Atlas Todo globe everywhere it has an icon, never a framework's
  default: the browser tab (`favicon.svg`, with a PNG fallback), the installed web app (192 and 512
  px, plus maskable versions), Android's launcher (an adaptive icon: the white globe on indigo
  `#4F46E5`, with a monochrome layer for themed icons, and plain PNGs for older launchers), the
  white globe as Android's notification icon tinted `#6366F1`, the Linux desktop entry, and the
  app's own name in the sidebar header and the phone's menu sheet (the indigo globe, drawn from
  `favicon.svg`'s shapes, not a Material glyph). The sources are the old app's (`apps/flutter/assets/brand/`, from `apps/mobile/assets`).

- **N-12b** The Linux tarball carries the desktop entry and the globe icons too:
  `install-desktop-entry.sh` in it adds them for the current user (under `~/.local/share`),
  pointing at where the tarball was unpacked, so the launcher and the window show Atlas Todo with
  its icon; `--remove` takes them away again.

- **N-13** The Linux app works under any compositor: tiled or floating, at fractional scales,
  resizable and responsive from its first frame, natively on Wayland (sharp at fractional scales)
  or on X11. Its title bar follows the desktop's dark or light preference (the XDG portal's
  `org.freedesktop.appearance` `color-scheme`, read in `linux/runner/my_application.cc` and
  followed as it changes), since GTK 3 draws it under Wayland and doesn't read that preference
  itself.

- **N-14** The web app loads everything from its own origin and runs under the server's
  Content-Security-Policy (`script-src 'self' 'wasm-unsafe-eval'`, set by atlas-server): no inline
  scripts in `web/index.html`, and no CDN: CanvasKit is served with the app (`canvasKitBaseUrl` in
  `web/flutter_bootstrap.js`, and builds use `--no-web-resources-cdn`) rather than fetched from
  Google. A page that breaks either shows nothing. Nor do fonts come from Google: the fallback
  fonts the engine loads for text Inter lacks (emoji, symbols, Chinese, Japanese, Korean and other
  scripts) are served with the app under `fonts/fallback/` (`fontFallbackBaseUrl`), fetched at
  build time by `tool/fallback_fonts.sh` from the list in the Flutter SDK, so a user's text never
  reaches a third party.
- **HV-1** A hover (or press) highlight has the shape and place of what it lights up, never a
  box of its own beside it. Icon buttons, and every icon that opens a menu, light a rounded
  square their own size (`IconBtn`, `MenuBtn`, Material's icon buttons through the theme); a chip
  or pill that opens a menu (Plan day's Postpone) opens it itself, with no extra tooltip repeating
  its label; round things (a label's colour dot, the ✕ on a date chip) light a circle; rows
  inside a rounded card keep to its corners. A disabled button lights nothing and does nothing.
  Test `hover_test`.
- **HV-2** A hover fades straight in its own colour (grey for icon buttons): an animated highlight
  starts from a clear copy of the colour it ends on, never from transparent black, so nothing
  flashes dark on the way. Checked by hand on the desktop (a hover's colours are not a test's).
- **HV-3** Everything clickable shows it on hover, like the sidebar's rows: the sync status in
  the sidebar lights up and shows a pointer. Checked by hand on the desktop.
- **N-23** A menu that opens over the page (a ⋯ menu, a list's or project's view options, a task's
  context menu, the quick-add pickers) dims the page behind it, as a dialog does, so it is plain
  that it sits over the tasks and that a tap outside closes it. Test: `hover_test`.
- **N-21** All of the app's text is set in Inter (bundled, N-14) at the theme's sizes, also the
  text of Material's own controls (chips, buttons, fields, menus, tooltips): none falls back to
  the browser's default font, which on the web draws glyph by glyph, faint and clipped.
- **N-22** Every icon-only button has a name: its tooltip, which a screen reader reads with it as a
  button (dimmed when it does nothing). Tab reaches it, Enter or Space presses it, and while it
  has the keyboard focus it shows its hover highlight (HV-1). So does every other control that is
  tapped rather than typed in: the sidebar items (named with their count, and saying which view is
  shown), the app's home button, the task detail's property boxes, the date dialog's and Move to's
  rows, calendar days, the dashed Add buttons, each colour of a colour choice (named by its
  colour, saying which is chosen), and a label's ✕ ("Remove label X"). A task's checkbox and a
  habit's check say whether it is done. A control is one stop for a screen reader, named by its
  text or label, and a choice between views (List / Board, Month / Week) names each option in words,
  also where it shows a symbol, and says which is chosen. Test: `hover_test`.
- **N-14b** While the web app loads, the page has the background of the app's Theme setting
  (white, or the dark theme's `#0a0a0a`), not a white flash. System, and a first visit, follow the
  device. The app keeps its Theme choice in its own small key (`atlas.loadTheme`, beside the data;
  written each time the app starts and whenever it saves, so a choice made before this key existed
  counts from the next start)
  so `web/load_theme.js` can read it before the app starts (the CSP allows scripts from the
  site, not inline ones); a `color-scheme` meta and an inline style in `web/index.html` give the
  colours. Test `web_csp_test`.

- **N-14c** A web build carries a brotli (`.br`) and a gzip (`.gz`) copy of each file that
  compresses (`tool/precompress.mjs`, in the release tarball and the flake's `web-dist`), which
  core's server sends to browsers that take them, so a first visit downloads about a quarter of
  the bytes. Checked by the release build; the serving is core's (its `docs/self-hosting.md`).
- **N-14d** The flake's web build gets N-14's fallback fonts from a lock with one hash per font
  (`nix/fallback-fonts.json`, path → sha256, written by `scripts/nix-locks.sh`), not tied to a
  Flutter version: a Flutter update that keeps the engine's font list builds unchanged, also with
  the flake's `nixpkgs` following another one. When the Flutter that builds it asks for a font the
  lock lacks, the build fails naming the missing fonts and `scripts/nix-locks.sh`, which adds them
  (reusing the hashes it has: a font's path names its version, so its bytes never change) and drops
  the ones no longer asked for. Checked by the flake's `web-dist` build and `nix-locks.sh --check`.
- **N-15** Orientation: a phone (shortest side under 600 logical px) stays in portrait; a tablet
  rotates freely, and so does the web app, installed or not (its manifest names no orientation).
  Every screen fits a tablet in either orientation (800×1280, 1280×800, 768×1024, 1024×768) with
  nothing overflowing. On a phone down to 320 points wide, with text up to twice its size and in any
  language, the task detail, the lists, the board, Trash and Habits fit too: long names are cut
  short or wrap. Tests: `layout_width_test` (the lock), `brand_test` (the manifest),
  `smoke_test` (every screen at those sizes).
- **N-16** Esc closes one layer at a time, the topmost first: an open menu or picker, then a dialog
  or sheet, then a text field being edited in the task detail (T-D-2b), then the task detail, then an open inline quick add, then search, then select mode
  (L-S-3), then the sidebar opened over a narrow window. Test: `escape_test`.
- **N-19** On the web a right-click opens only Atlas's own menu (a task's actions, the bulk menu,
  …), never the browser's as well. Inside a text field that has focus the browser's menu stays, for
  paste and spellcheck. Test: `browser_menu_test`.
- **N-17** Tab moves through a page's own controls first and the page's menu after (Settings: the
  section's rows, then the section list), never alternating between them. Test: `settings_screen_test`.
- **N-18** Keyboard shortcuts (N-5, L-S-3) work on every list screen, projects and their sections
  and board included, whatever was focused last, as long as no text field has focus.
  Test: `shortcuts_test`.
- **N-20** On the web the address keeps where you are, so a reload comes back to it: the view, by id
  (`#/today`, `#/project/<id>`, `#/label/<id>`, `#/filter/<id>`, `#/settings/appearance` with the
  Settings section), and the task open in the detail (`?task=<id>`). Ids, never names, so renames
  keep links working and no project or task name lands in the browser's history.
  - Each new view is a step in the browser's history: Back and Forward move between the views
    visited. Opening or closing a task, or another Settings section, replaces the step instead.
  - The address can be typed or edited while the app runs; the view and the open task follow it
    (a task open that the address no longer names closes).
  - The older links still open: `#today`, `#habits`, … (a view's name) and `#project=<name>` (case
    ignored).
  - An address that names nothing, a view that is off or a project, label, filter or task that does
    not exist leaves the screen as it is and puts the address back on it; it never breaks the app.
  - Search text, scroll position and open dialogs are not kept. Android and the desktop open the
    start view (N-6) as before; only the web keeps this.
  Test: `deep_link_test`.
- **N-24** An error the app did not expect is logged and never shown raw: a part of a screen that
  fails to draw shows an icon and "Something went wrong" in its place (a debug build adds the
  error) instead of a red or grey box; an error nothing caught is logged and the app carries on;
  a start that fails shows "Something went wrong" with the error to copy, instead of a blank
  window. An account error the app has no words for (a server's code, an exception) says
  "Something went wrong. Please try again." and is logged. Tests: `errors_test`,
  `account_ui_test`.
- **N-25** One copy of the app runs at a time, so two never save over each other's data. On the
  web, a tab opened while another runs it shows "Atlas Todo is open in another tab" with **Use
  here**: that asks the running tab to save everything (the data and, signed in, the unsent
  changes) and step aside (it reloads into the same waiting screen), then this tab starts. A
  browser without Web Locks runs every tab, as before. On the Linux desktop, starting the app
  again brings the running window to the front. Tests: `tabs_test` (the screen, the save); the
  lock and the hand-over checked in a browser (manual), the Linux launch on the desktop (manual).
- **N-26** With the system's reduce-motion setting on (Android's "Remove animations", the
  desktop's animations switch), animations are cut short (Flutter plays them at a twentieth of
  their length), while what only looks like an animation but keeps time does not: a toast stays
  its full time (TO-1). On the web Flutter does not read the browser's `prefers-reduced-motion`,
  so animations play (a known gap, in ACCESSIBILITY.md). Test: `toast_test`.
- **N-27** What changes without the user's hand on it is spoken by a screen reader (politely,
  after what it is reading): each toast's message (TO-1); the sync state when it runs into
  trouble (Offline, Unreachable, Slow, Update needed, Sync error) and, once, "Synced" when it is
  back (not the routine Syncing… and Synced of every round, SY-U-1); and a focus phase running
  out: "Time for a break" or "Time to focus" (FO-4, whether or not the chime plays). Tests:
  `toast_test`, `sync_details_test` (SY-U-1), `focus_test` (FO-4).

## Toasts

After atlas-todo's `ToastProvider.tsx` and todo-core `toast.ts`.

- **TO-1** A toast is a card at the bottom centre: on phones the full width (inside a 16 px margin)
  just above the bottom bar, pushing the + button (with its hold-for-habits tip or button, H-13,
  and the running focus bar, FO-2) up above it so + stays usable while a toast is shown, rising
  from the bottom; on wide screens up to 384 px
  wide. It wraps its message to three lines rather than cutting it off, has ✕ to close, and a thin
  bar that drains over its time (SE-3's toast duration). Its text is Inter, as everywhere in the
  app (the theme's font, so no text falls back to another font). A new toast replaces the shown one.
- **TO-2** A toast carries up to two actions, the second shown first (Open before Undo); using one
  runs it and closes the toast.
- **TO-3** Adding a task through quick add says where it went: "Added to Project · Tomorrow" (Inbox
  when it has no project, the date only when it has one, a section as "Project / Section"), with
  Open (its task detail) and Undo (removes it).
- **TO-4** Completing, deleting, archiving or moving tasks says so with Undo (T-R-4, AR-1, L-S-2).

Checklist: ✅ TO-1…4 (`toast_test`)

Checklist: ✅ N-2b, N-2c, N-2d, N-3a, N-15 (`layout_width_test`), ✅ N-16 (`escape_test`), ✅ N-17 (`settings_screen_test`), ✅ N-18 (`shortcuts_test`), ✅ N-20 (`deep_link_test`), ✅ N-24 (`errors_test`), ✅ N-25 (`tabs_test`; manual: two tabs, a second launch), ✅ N-26 (`toast_test`), ✅ N-27 (`toast_test`, `sync_details_test`, `focus_test`), ✅ N-21 (`theme_test`), ✅ N-22, N-23 (`hover_test`), ✅ N-19 (`browser_menu_test`), ✅ N-9…11 (`phone_polish_test`), ✅ N-12, N-12b (`brand_test`), 🟡 N-13 (manual: COSMIC, tiled and floating), ✅ N-14, N-14b (`web_csp_test`), ✅ N-14c (release build), ✅ N-14d (`web-dist` build, `nix-locks.sh --check`), ✅ HV-1 (`hover_test`), 🟡 HV-2, HV-3 (manual: desktop) · ✅ N-1…N-8, N-5b (tests: `shortcuts_test`, `smoke_test` phone navigation). N-6: test/batch1_lists_test.dart. N-7: shortcuts_test. N-8: sheet_pull_test. ✅ N-8b, N-8c (`phone_hold_menu_test`).
