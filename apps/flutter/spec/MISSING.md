# Missing: the road to a full port

The working list of what the original does that this port does not yet. Items move to their area
spec (with numbered rules and tests) as they are built, and are ticked here. Order is the build
order: local features first, then the account and sync stack they will ride on, then sharing.

Legend: ⬜ to do · 🟡 in progress / partial · ✅ done · ➖ decided against (with the reason)

## 1. Local (no server)

- ✅ **Undo / redo history** (not in the original, which has per-action Undo toasts only): every
  change is undoable with Ctrl/Cmd+Z and redoable with Ctrl/Cmd+Shift+Z or Ctrl+Y, plus Undo/Redo
  in the menu. Spec: [history.md](history.md).
- ✅ Routine (habit group) detail page (`HabitGroupDetailScreen`) (H-14).
- ✅ Time-zone preference and the "your time zone changed" prompt (`TimezoneChangePrompt`) (TZ-1, TZ-2).
- ✅ (RM-1…4, HR-1) Task reminders (`ReminderSection`, `reminderSchedule.ts`) and habit reminders,
  with local notifications. The original's Notifications screen lists only shared-project
  invites, so it is tracked with sharing (section 3).
- ✅ Focus timer / pomodoro (`FocusScreen`, `FocusBar`, `pomodoro.ts`), focused time in Stats (FO-1…3).
- ✅ Countdowns (`CountdownScreen`, `countdown.ts`) (CD-1).
- ✅ Command palette (Ctrl/Cmd+K) and the shortcuts help sheet (`palette.dart`; were already ported).
- ✅ Task clipboard: copy and cut (N-5). The original has no task paste: its clipboard block is
  for other apps.
- ✅ "This occurrence or all" when editing a recurring task (`RecurringEditModal`) (RE-1).
- ✅ (AC-2) Comments on tasks (`CommentSection`), local first, shared once sync lands.
- ✅ (AC-1, AC-3) Activity feed per task and project (`activity.ts`, `activityFeed.ts`).
- ✅ (AT-1…4) Attachments: files and images on tasks (`AttachmentsSection`), local first, then encrypted
  blobs on the server.
- ✅ (PF-1…3, IC-1) Nested projects / folders (`projectTree.ts`, `FolderPicker`) and project icons (`StyleEditor`).
- ✅ (IM-1…3) Import from Todoist and TickTick (`importTodoist.ts`, `importTicktick.ts`).
- ✅ (L10N-1) UI translations (`todo-core/src/locales/*.json`), with the original catalogs plus this port’s own strings in `assets/locales/extra`.
- ✅ (OB-1…3) Onboarding tour (the setup wizard, `OnboardingModal`).

## 1b. Parity gaps found by review ([INBOX.md](INBOX.md))

Smaller differences in features that are already ported. Built alongside section 1.

Tasks and quick add
- ✅ (QA-9) Compose bar under quick add: chips to pick/clear due, priority, project/section, labels and repeat
  (creating projects/labels inline), plus a notes field (`TaskComposeBar`, `composeBar/*`).
- ✅ (QA-8) `#project` / `@label` autocomplete popover in quick add, with "Create …" and keyboard navigation.
- ✅ (QA-10, dates as in the original) Backspace right after a recognised phrase (or ✕ on its chip) unlinks it, keeping the words.
- ✅ (RP-1) Structured repeat editor: frequency, "every N" stepper, weekday toggles, "after completion".
- ✅ Inline rename of tasks and subtasks in lists (Enter saves and starts a new task, Esc cancels) (L-R-1).
- ✅ Start date with a time picker and Clear (T-D-5).
- ✅ Long-press a row on touch opens the task menu (hold and release without dragging; L-T-1).
- ✅ (L-S-5) Bulk right-click menu in select mode (count + Complete/Reopen, Priority, Schedule, Move, Labels,
  Copy, Duplicate, Delete).
- ✅ Subtasks of subtasks: in the detail and in lists (ST-3).

Lists, projects, views
- ✅ Archive screen; archiving tasks and sections (with Undo); restore from it (AR-1…4).
- ✅ Completed: search, project filter, This week / This month / Older buckets (lists.md L-5).
- ✅ Upcoming: group/sort options, remembered (L-3).
- ✅ Sort by Last modified (edits stamp `updated_at`).
- ✅ Selection toolbar: Copy and Duplicate (L-S-2; copy writes the original's clipboard block).
- ✅ Drag to reorder in smart lists (manual sort) (L-D-1).
- ✅ Filters: custom icons (IC-1); edit the query inline on the filter's page, auto-saving (F-7).
- ✅ (B-4…B-7) Board: multi-select and bulk actions; a Done column for "Show completed", remembered per project;
  drag columns to reorder; "Move to column" in the card menu.

Habits, calendar, stats
- ✅ `H` opens a quick Habits dialog over the current screen (H-12).
- ✅ Custom icons for habits and routines (IC-1; projects and filters too).
- ✅ Drag a habit into or out of a routine in "All" (H-15).
- ✅ Swipe to the previous/next month or week in the calendar (C-9).
- ✅ Dated subtasks on the calendar and in the agenda (C-8).
- ✅ (H-16) Routine subhabits styling (`habits.dart`): subhabits of a routine should not be cut off; instead, show a vertical colour bar matching the routine/group's colour.

Settings, data, navigation
- ✅ "Smart dates" means natural-language dates in quick add (SE-3).
- ✅ Date format (Auto/Short/Medium/Long with preview), Region, and Auto time format (SE-4).
- ✅ Haptics toggle (SE-H-1).
- ✅ (DT-1…3) Export to a .json file (password check when signed in); Import from a file merges by LWW
  instead of replacing.
- ✅ Reopen the last visited view on launch (N-6, Default home view → Last visited).
- ✅ Keys: Backspace deletes the cursor task; Ctrl/Cmd+C copies, Ctrl/Cmd+X cuts, Ctrl/Cmd+D
  duplicates (N-5).
- ✅ A/Q focuses the inline quick add on desktop (N-7).
- ✅ Command palette: fuzzy ranking with aliases (`fuzzy.ts`); habits and routines as targets (PA-2/3);
  folders, which open Projects with them expanded (PA-5).
- ✅ (FO-4) A chime when a focus phase runs out.
- ✅ (SE-2) Choose which projects and folders the sidebar shows.
- ✅ (P-7, F-5) Favourites are the user's own (the synced `favorites` preference), as in the original.
- ✅ (L-6) Everything deleted waits 30 days in Recently deleted, then is removed for good.
- ✅ (L10N-4, PA-4) Sorting and search in the app language's alphabet; search ranked.

Phone
- ✅ Menu opens an 85%-height bottom sheet (N-3; folders come with nested projects) with large rows grouped (Smart lists, Favorites, Views &
  Tools, Projects, Filters, History & Trash, Settings); long-press on projects/folders/filters
  opens their actions.
- ✅ Hold the `+` FAB to slide up a Habits button (release on it opens quick Habits); first-time tip (H-13).
- ✅ Quick add on phones (QA-7): keyboard-pinned sheet that closes after adding; "Discard task?" when tapping
  away from a draft.
- ✅ Task detail on phones as a pull-down-to-dismiss sheet; `⋯` actions in a bottom action sheet (T-D-1, T-M-4).
- ✅ Project header below 640 px (P-H-1): only List/Board stays, the rest folds into one overflow menu
  (icons only below 400 px).
- ✅ Settings on phones: a horizontal section pill bar switching sections in place (SE-P-1).
- ✅ Group/Sort options in a bottom sheet on phones (L-G-3).
- ✅ Haptics on tab switch, menu open, long-press menus, complete, habit check-in, drag lift/drop
  (SE-H-1); the FAB hold gets its own with the FAB shortcut below.
- ✅ (RM-5) Permissions sheet: notification permission and Android exact alarms, live status and
  one-tap fixes; shown once (after the first reminder), and from Settings → Notifications.
- ✅ (QA-16) Quick add modal on phones (`quick_add_field.dart`, `palette.dart`): match the RN phone quick-add
  sheet's look and feel (`QuickAdd.tsx` / `KeyboardPinnedTaskAdd.tsx` / `TaskComposeBar.tsx`).
- ✅ (QA-11) Quick add compose bar horizontal scroll (`quick_add_field.dart`): keep `_composeBar` on a single
  horizontally scrollable row (like RN `TaskComposeBar.tsx`'s horizontal `ScrollView`) instead of
  `Wrap`, and make sure the scrollable buttons visibly indicate scrollability (e.g. by cutting one
  off at the edge).
- ✅ (QA-17) Quick add modal prefilled buttons (`quick_add_field.dart`, `shell.dart`): opening the quick-add
  modal should prefill its compose bar buttons from the current screen context — e.g. Due set to
  Today when opened in Today, tomorrow in Upcoming, and Project / Section / Label prefilled when
  opened inside a project, section, or label view.
- ✅ (QA-15) Quick add modal in projects on phones: tapping "+ Add task" inside a project or section
  (`InlineAddTask` in `project.dart` list & board views) expands an inline `dense: true` field
  instead of opening `showCompose(context, projectId: ..., sectionId: ...)` (like RN
  `ProjectTaskList.tsx` opening `KeyboardPinnedTaskAdd` with the project/section defaults).
- ✅ (L-S-6) Selection mode on phones: `shell.dart` checks `!_selection.active` on `floatingActionButton`
  outside any `ListenableBuilder`, so `_ShellState` never rebuilds when entering select mode and the
  `+` `HabitsFab` stays rendered on top of `SelectionToolbar` (RN hides `FloatingAddButton` while
  `selection.mode` is active).
- ✅ (L-S-4) Drag-to-select on phones: `TaskTile` (`task_row.dart`) attaches `onVerticalDrag*` only to the
  tiny 29×21 px `SelectMark` box, so touch drags easily miss or lose to `ListView` scrolling (RN
  `usePaintHandlers.ts` / `TaskRow.tsx` uses a ~60×60 px checkbox hit area with a 5 px pan
  threshold that wins over scroll and tracks `translationY` via `paintMove`).
- ✅ (QA-12) Quick add submit button (`quick_add_field.dart`): add a visible Send/Submit button (like RN
  `QuickAdd.tsx`'s accent `ArrowUp` button) so tasks can be submitted on phones without relying on
  the keyboard's Enter key (e.g. after tapping a compose chip dismisses the keyboard).
- ✅ (QA-14) Compose bar pickers on phones (`quick_add_field.dart`, `pickers.dart`, `task_row.dart`):
  Priority and Repeat use desktop `showMenu` popups (and Repeat only offers 6 presets instead of the
  structured recurrence editor), and Due/Project/Labels use `Dialog`/`AlertDialog`s instead of
  bottom sheets with inline project/label creation (like RN `TaskComposeBar.tsx`'s `ComposeSheet`).
- ✅ (QA-4) FAB `_compose` screen defaults (`shell.dart`): tapping `+` on Upcoming (and Label screens)
  misses the screen's default due date (tomorrow, as in RN `UpcomingScreen.tsx` and desktop
  `lists.dart`) / label, so new tasks land in Inbox undated.
- ✅ (QA-13) Quick add empty-focus hint on phones (`quick_add_field.dart`): hide or trim the extra
  `"Try “Pay rent every month on 1st p1”..."` helper line inside the phone quick-add sheet so it
  does not eat vertical space.
- ✅ (L-S-7) Selection toolbar pickers & touch bulk actions (`selection_toolbar.dart`): Priority uses a
  desktop `PopupMenuButton` and Move/Labels use `AlertDialog`s instead of bottom sheets on phones;
  `showBulkMenu` is right-click `showMenu` only.
- ✅ (B-8) Board view bottom padding for FAB (`project.dart`): board column `ListView`s only have
  `bottom: 24` padding (vs `ListPage`'s `96`), so the `+` FAB covers the bottom card / "Add task"
  button on phones.
- ✅ (L-R-1) Inline rename keyboard bar on phones (`task_row.dart`): add a `KeyboardPinnedRenameBar` above
  the keyboard during inline rename (like RN `ProjectTaskList.tsx`) with quick actions to open
  description / due date.
- ✅ (P-H-1) Project overflow menu on phones (`project.dart`): on compact screens (`< 640px`), open the
  project `⋯` actions in a bottom action sheet (`showSheet`) instead of a desktop `PopupMenuButton`.
- ✅ (QA-15) Subtask quick add on phones (`task_detail.dart`): review/align "Add subtask" (`InlineAddTask`)
  in Task Detail on phones so it matches the quick-add sheet experience where appropriate.
- ✅ (T-R-7) Task row flex layout squeezing title & labels (`task_row.dart`): the row uses
  `Expanded(flex: 3)` + `Flexible(flex: 2)`, which in Flutter's `RenderFlex` always caps the left
  column (title, notes, project, label `Wrap`) at 60% of the row width even when the right-hand
  meta is empty or small (~186 px on a 390 px phone), forcing titles to wrap and labels to stack
  vertically. Match RN `TaskRow.tsx`, where the title/labels use all available width and meta wraps
  below only when needed.
- ✅ (N-9) Search on phones (`menu_sheet.dart`, `more.dart`, `palette.dart`): tapping Search in the phone
  menu navigates to `SearchScreen` with a desktop `(Ctrl+K)` hint (`more.dart:44`); instead, open a
  search popup/sheet on phones that automatically focuses the input and opens the keyboard, without
  desktop keybinding hints.
- ✅ (N-10) Hide desktop keyboard shortcut hints on phones:
  - `more.dart:44`: `(Ctrl+K)` in search hint;
  - `settings.dart:602`: `Keyboard shortcuts` row in Settings → About;
  - `quick_add_field.dart:345` and `selection_toolbar.dart:71`: `Cancel (Esc)` tooltips;
  - `palette.dart:281,286`: `Q` / `?` shortcut hints and the `Keyboard shortcuts` command when
    shown on phones.

## 2. Account and sync (server: [atlastodo/atlas](https://github.com/atlastodo/atlas), `~/atlas`)

The client engine is a Dart port of `@atlastodo/client-core` (TypeScript), held to the core repo's
`test-vectors/*.json` like the todo rules were held to the todo vectors. Spec: [sync.md](sync.md).

- ✅ Dev server: Postgres + `atlas-server` v0.1.22 as devenv processes (`devenv up`).
- ✅ Crypto primitives and envelopes (field envelope v3, tags, key wraps, identity, root key,
  password KDF, BIP-39 recovery phrase) against the core vectors.
- ✅ HLC and per-field LWW against `conflict_vectors`; field policy, wire kinds, scope rules.
- ✅ Auth: sign up, sign in, token refresh, sign out, recovery phrase shown at sign-up, recovering
  with the phrase, change password; KDF upgrade and root-key migration at sign-in (SY-A-9),
  devices and sessions (SY-A-10), a new recovery phrase (SY-A-11), delete account (SY-A-12).
- ✅ Sync client: push / pull / snapshot / realtime socket, outbox, offline, status in Settings and
  the sidebar, cursor expiry and session revocation; clock-skew repair (SY-S-11); a compact
  sync-state store in its own file (SY-S-12).
- ✅ Mapping the app's model to atlas-todo's entities; local data becomes a new account's at
  sign-up; at sign-in local data merges or is discarded, asked (SY-S-9); preferences sync as the
  `preference` entity (SY-M-6).
- ✅ Reading protocol 6 (legacy) rows and the legacy migration (SY-L-1, SY-L-2).
- ✅ (SY-A-8) Fast Argon2id on the web: hash-wasm's WASM build, as atlas-todo uses (under a second
  in Chrome; the pure-Dart one stays the fallback and the native path).
- ✅ Passkeys: add, sign in, rename, remove (SY-PK-1…3); passkey-only accounts, removing the
  password, confirming with a passkey (SY-PK-4, SY-PK-5); on the web and Android.
- ✅ Server URL (typed at sign-in; debug builds suggest the local server).
- ✅ (SY-T-1) API tokens: create and revoke end-to-end encrypted tokens for the CLI and automations.
- ✅ (SY-A-1b) Sign up with an invite code, typed or from an invite link.
- ✅ (AC-4) Delete my activity after a chosen time, capped by the server's limit.
- ✅ (AD-1…4) The admin panel: error reports, users, instance settings, invites and the audit log.
- ✅ (SY-S-13…15, SY-U-3…7) A change the server refuses for good is undone and listed instead of
  blocking sync; changes to projects left are dropped; projects without a key can be left;
  Resync; the clock-is-fast notice; Offline, Unreachable and Slow told apart (SY-U-1).
- ✅ (SY-U-8) A server that needs a newer app says so in a banner (Reload on the web) and sync
  pauses until Try again.
- ✅ (SY-A-4) Signing out warns about changes the server does not have yet.
- ✅ (SY-A-12b) Signing in to an account scheduled for deletion offers to restore it.
- ✅ (SY-A-14) The server is checked before signing in (too old, no Atlas Todo); passkey buttons
  only where it offers passkeys.
- ✅ (SY-A-15) Copied secrets are marked sensitive on Android and cleared after a minute.
- ✅ (DT-5) On the web, the browser is asked to keep the data, explained once; Settings → Data says
  where that stands.

## 3. Sharing (needs 2)

- ✅ Post-quantum keys ([sync.md SY-Q](sync.md#post-quantum-sy-q)): X-Wing and ML-DSA-65 in pure
  Dart against the core's vectors; published at sign-up and sign-in, version 3 recovery. Hybrid
  delivery sealing and signatures are ready for sharing.

- ✅ Project keys, invites, members and roles (`ShareDialog`, `projectKeys.ts`):
  [sync.md SH-1…5, SH-7](sync.md#sharing-sh). Trusted key hydration, locked values reopened,
  rescoping on first share and scope moves, rotation on removal, safety numbers.
- ✅ Notifications screen for invites; "Assigned to me" and the assignee picker (SH-6, SH-8;
  commenters read only).
- ✅ Shared comments and activity (SH-9: under the project key, names from the members).
- ✅ (SH-10) Become owner of a project whose owners' accounts are all scheduled for deletion.

## 4. Housekeeping

- ✅ (test runs print only results) Quiet test runs. `flutter test` should print only results. What it prints today:
  - the "N packages have newer versions incompatible with dependency constraints" notice from
    `pub get` before every run;
  - a hit-test warning in `smoke_test` ("every screen renders (desktop)": tapping "Completed" in
    the Sidebar misses; fix the tap, or pass `warnIfMissed: false` where a miss is expected);
  - `sync failed: Null check operator used on a null value` from `sharing_test` ("SH-1: a key
    delivered for an invite not accepted is not used"), a background round after sign-out.
  - `google_fonts was unable to load font Inter-Regular` from widget tests that pump the app
    without the font in the test assets.

  Fix the causes where they are real; otherwise silence them in the tests.
- ✅ (material_ui, no deprecated API; cupertino_icons dropped) Update the Flutter dependencies: `flutter pub upgrade` for the locked ones (code_assets,
  hooks, meta, objective_c, record_use, shared_preferences_foundation, vector_math and others),
  `cupertino_icons` 1.x → 2.x, then the full suite and both builds.
- ✅ (SE-8) Remove the outdated `Not in this port: Shared projects.` row in Settings → About
  (`settings.dart:614`), since shared projects are now implemented.
- ✅ (site/: Dart, `dart bin/build.dart`; flake `packages.site`) Rebuild the landing site (`site/`) in Dart.

## Decided against (for now)

- ➖ Crash reporting, desktop tray and auto-update: Electron features, not part of the todo
  experience.
- ➖ The Journal and Vault apps of the Atlas suite (`journal.sealed`, `vault.sealed`): other apps.
