# Tasks

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `apps/mobile/src/ui/TaskRow.tsx`, `SwipeableRow.tsx`, `TaskContextMenu.tsx`, `QuickRescheduleSheet.tsx`,
`screens/TaskDetailScreen.tsx`; core `swipe.ts`, `quickSchedule.ts`, `taskTree.ts`, `rank.ts`, `reorder.ts`, `recurrence.ts`.

## Row

- **T-R-1** A row shows: a round checkbox tinted by priority (red P1, orange P2, blue P3, grey none), the title,
  then a second line with the project › section breadcrumb (in lists spanning projects), labels as pills.
- **T-R-2** Right-aligned: subtask count `done/total`, a repeat icon for recurring tasks, a flag in the priority
  colour (P1–P3), the due date (`Today`, `Tomorrow`, a weekday within the week, else
  `8 Oct, 20:00`). Overdue dates are red; dates due today are green.
- **T-R-3** Tapping the row opens the task; tapping the checkbox completes it. The checkbox circle
  is 22 px; on phones it sits inside a generous tap target (at least 46×46 px; expanded on board
  cards and detail subtasks too) so taps near the circle complete the task instead of opening its
  details (`task_row_test`).
- **T-R-4** Completing shows a toast with **Undo**. A recurring task completes this occurrence and spawns the next;
  the toast says when the next one is due. The next occurrence takes the task's fields, its start
  moved by the same days at the same time of day, and its reminders moved along (a fixed time by
  the same days, an offset as it is). Its id and its reminders' ids are derived from the completed
  task's (`test-vectors/next_occurrence_vectors.json`, shared with the CLI), so two devices that
  complete the same task offline make one next occurrence, not two. Completing a task again whose
  next occurrence is still there makes no other; one that was deleted is made anew. Undo reopens
  the task and takes the next occurrence back. Tests `next_occurrence_test`, `task_rules_vectors`.
- **T-R-5** Subtasks render indented under their parent with a guide line; a caret collapses them.
- **T-R-7** The title, notes, project and labels take the row's whole width less what the meta
  (T-R-2) and the room for the hover buttons (T-R-6) need. Only when the meta leaves the title less than half the row does it move under the
  title, right-aligned, as atlas-todo's wrapping row (`phone_polish_test`).
- **T-R-6** With a pointer, hovering reveals quick actions (add subtask, menu); right-click opens the context menu.
  Revealing them never changes the row's height, covers any of its text or moves it: outside the phone
  layout (N-3a) every row keeps the buttons' room free, left of the meta, so the title stops before
  it (`projects_test`).

## Swipe

Core rules `swipe.ts` → `lib/core/swipe.dart` (tests `test/swipe_test.dart`).

- **T-SW-1** A horizontal drag on a row slides it, revealing the action's icon on the uncovered side; the icon
  fades in as the drag approaches the threshold. The slide is capped at 96 px.
- **T-SW-2** A drag commits only if it travels ≥ 64 px **and** |dx| ≥ 1.5·|dy| (`classifySwipe`), so vertical
  scrolling never triggers it. Releasing springs the row back.
- **T-SW-3** Each direction has a configurable action: complete, schedule, indent, delete or none.
  Defaults: **right = indent**, **left = schedule**.
- **T-SW-4** `resolveTaskSwipe`: indent on a subtask means *outdent*; indent with nothing to nest under does
  nothing (never falls back to another action); a direction resolving to nothing does not move.
- **T-SW-5** Icons and colours: complete = check, emerald; schedule = calendar-clock, amber; indent = corner-down-right,
  blue; outdent = corner-up-left, indigo; delete = trash, red.
- **T-SW-6** Crossing the threshold gives a haptic tick (mobile); a swipe never also counts as a tap.
- **T-SW-7** Schedule opens the **quick reschedule sheet**: Today, Tomorrow, This weekend, Next week, then
  "No date" (`quickScheduleOptions`, all at 23:59; "this weekend" is today on Sat/Sun).
- **T-SW-8** Delete removes the task (with subtasks) and offers Undo.
- **T-SW-9** Swipe is off in selection mode.

## Context menu

- **T-M-1** Entries, in order: Select · Complete/Reopen · Skip occurrence (recurring only) · Indent · Outdent ·
  Move to… · Move to column… (on a board) · Labels… · Start focus (with the focus timer on) · Priority
  P1–P4 · Schedule: Today / Tomorrow / This weekend / Next week / Pick a date… / No date · Open ·
  Rename · Copy · Duplicate · Archive · Delete.
- **T-M-2** Indent/Outdent appear only when possible (`indentTarget`/`outdentTarget`).
- **T-M-4** On phones the menu (from a long press or the detail's ⋯) is a grouped bottom action
  sheet (N-8b): the title (with a context subtitle for project/section and due date), a labeled
  **Schedule** grid (Today, Tomorrow, This weekend, Next week — each with its icon, label and short
  weekday — plus Pick a date… and No date), a labeled **Priority** 4-button row (`P1`, `P2`, `P3`,
  `None`, the active one highlighted), and actions grouped into rounded cards (*Task*, *Organize*,
  *Edit*, and a separate bottom group for *Archive* and *Delete*) (`phone_detail_test`).
- **T-M-3** Skip occurrence advances a recurring task to its next occurrence without completing it.
  Its start and a fixed-time reminder move by the same days at the same time of day, also across a
  clock change, as in T-R-4; Undo puts the due date, start and reminder back. Tests `task_row_test`,
  `next_occurrence_test`.

## Subtasks

Core `taskTree.ts` → `lib/core/task_tree.dart`, `rank.ts`/`reorder.ts` → `lib/core/rank.dart` (tests `test/task_tree_test.dart`).

- **T-ST-1** Indent nests a task under the sibling above it (same project, section and parent) as its last child.
- **T-ST-2** Outdent moves a subtask to its grandparent (or top level), right after its former parent.
- **T-ST-3** Ordering uses fractional `sort_order`; a move writes one midpoint rank, renumbering only when ranks tie.
- **T-ST-4** A parent whose parent is missing from the current list (or whose ancestor chain forms
  a cycle after concurrent offline edits) renders at top level (orphan/cycle rule) instead of
  vanishing.
- **T-ST-5** Completing a parent leaves its subtasks as they are; deleting a parent deletes its subtree.

## Detail

- **T-D-1** Wide screens open the task as a dialog over the list; phones as a tall bottom sheet that a
  pull down its handle closes (`phone_detail_test`).
- **T-D-1b** The dialog has two columns, title and notes beside the properties, only when it is at
  least 800 logical px wide. Narrower (a split-screen window), it is one scrolling column with the
  title and notes at full width and the properties last, as on phones, and in a window under 700 px
  its margins shrink to 16 px. Resizing across that width keeps what is being typed
  (`task_detail_test`).
- **T-D-2** Title and notes edit in place; only fields modified locally are saved on blur or close,
  and remote updates while untouched are reflected rather than overwritten. A Subtasks card with a
  progress bar and an add field.
- **T-D-2b** Esc in a text field of the detail leaves the field and keeps what was typed (the title
  and notes are saved, as on any blur); the detail stays open, and the next Esc closes it (N-16).
  An open "Add a subtask" field closes instead (QA-19). Test: `escape_test`.
- **T-D-3** Properties: Project (and section), Due date + time, Start date, Priority, Labels, Repeat
  (presets + custom RRULE, "after completion" switch, next occurrence shown), Estimate. The date
  dialog's quick rows are T-SW-7's days (keeping a time already chosen), above a calendar, Add
  time, Clear and Set (`timezone_test`).
- **T-D-4** A header menu (⋯): the task's own menu (T-M-1), so complete, duplicate, copy, delete and the rest.
- **T-D-5** Start date: a date, then a time button ("All day" until one is picked; 23:59 is all day, as
  for due dates), an "All day" chip to drop the time, and "Clear start" (`phone_detail_test`).

## Recurrence

- **T-RC-1** RRULE subset (DAILY/WEEKLY/MONTHLY/YEARLY, INTERVAL, BYDAY, BYMONTHDAY, MODE=COMPLETION).
- **T-RC-2** On schedule, the next date follows the rule from the due date; after completion, from the completion.
- **T-RC-3** A monthly rule pins its day; the 31st clamps to the month's last day and returns afterwards.

## Checklist

- ✅ T-R-6, T-R-7, T-RC-*, T-ST-1…4 (`task_tree_test`, `smoke_test`) · ✅ T-R-1…5, T-ST-5 (`task_row_test`)
- ✅ T-D-1, T-D-5 (`phone_detail_test`), T-D-3 (`smoke_test`, `timezone_test`) · ✅ T-D-1b, T-D-2, T-D-4 (`task_detail_test`), T-D-2b (`escape_test`)
- ✅ T-SW-1…4, T-SW-7 (core: `swipe_test`, `quick_schedule_test`; UI: `smoke_test` swipe cases) · ✅ T-SW-5, T-SW-6, T-SW-8, T-SW-9 (`smoke_test`)
- ✅ T-M-2, T-M-4 (`phone_detail_test`) · ✅ T-M-1, T-M-3 (`task_row_test`)
- ✅ RE-1 (`recurring_edit_test`) · ✅ ST-3 (`nested_subtasks_test`) · ✅ RP-1 (`repeat_editor_test`) · ✅ AC-1…4 (`activity_test`) · ✅ RM-1…5 (`reminders_test`) · ✅ AT-1…4 (`attachments_test`)

## Editing a recurring task

- **RE-1** In the task detail, changing the due date or time, start, priority or estimate of an open
  recurring task with a due date first asks "Edit recurring task": **Just this task** detaches this
  one as a one-off (its rule cleared) and creates the series again from its next occurrence with the
  old fields and reminders (T-R-4; its id is derived too, so the same edit on two devices makes one); **This and future tasks** edits in place (a moved due date re-anchors a monthly rule's
  day); **Cancel** changes nothing. A change to the rule itself is always a series edit and never
  forks. Title and notes, edited as you type, apply to the series. Tests `recurring_edit_test`.

- **ST-3** Subtasks nest to any depth. In lists each level is indented under its parent with a
  guide line and its own expand toggle, and every row's hover offers Add subtask. In the detail,
  every task (a subtask too) has a Subtasks card; a row whose task has subtasks of its own shows
  their done/total count. Tests `nested_subtasks_test`.

- **RP-1** Under the repeat presets, a repeating task shows a structured editor: "Every [–] N [+]
  days/weeks/months/years" (1–99), and for weekly rules Mon…Sun toggles (BYDAY), above the rule's
  summary and the "After completion" switch. Each change rewrites the rule. Test `repeat_editor_test`.

## Comments and activity

- **AC-1** Every in-app change records synced `activity` entries (todo-core `activity.ts`): a task's
  creation, deletion/restore, completion, due/start date, priority, labels, title, description (its
  fingerprint) and moves; project and section renames, archiving and deletion. The actor is the
  signed-in user (else `local`). A title or description edit is recorded once, when it is finished
  (Enter, leaving the field, closing the detail), as one entry and one undo step: nothing appears in
  Activity while typing. Editing it again within 5 minutes extends that entry; putting your own
  latest change back within a minute removes its entry. Sync,
  imports and undo/redo record nothing new (undo restores the entries with the data).
- **AC-2** The task detail shows its comments and activity, oldest first, with "Write a comment…"
  (Enter or Post). Your own comments can be deleted, with Undo. Comments sync as `comment`
  entities and travel in exports.
- **AC-3** Activity (sidebar, phone menu, palette) lists everything newest first in pages of 50, with
  kind filters (Completions, Dates, Edits, Moves, Created & deleted, Projects & sections, Comments);
  a row opens its task. A project's ⋯ → Activity shows the same, scoped to that project.
  Tests `activity_test`.
- **AC-4** Settings → Tasks → **Delete my activity after**: Never, 30, 90 or 365 days (synced
  `activity_retention_days`; default Never). A server limit (`GET /instance/policy`,
  `activity_retention_days`) caps it: only stricter choices are offered, the server's own among
  them, and the description adds "This server deletes activity after N days." Signed in, the app
  deletes the user's own activity entries older than the stricter of the two, on every device (the
  deletes sync): after the session's first sync, when the setting changes, and every 6 hours while
  it runs. Other members' entries are theirs to prune. Tests `activity_test`.

## Reminders

- **RM-1** A task has at most one reminder (task detail → Reminder): Add reminder picks a day and
  time; with a due date, chips set it 1 week, 1 day or 10 min before (a day-based one on an
  all-day task fires at 09:00 that many days before the due day, in the app's time zone). The ✕
  removes it, with Undo. Reminders sync as `reminder` entities and travel in exports.
- **RM-2** Quick add gives a task that comes out all-day a reminder at 09:00 on its due day,
  unless that morning has passed or reminders are off.
- **RM-3** On Android, iOS and macOS reminders are booked with the OS, so they arrive with the app
  closed; bookings follow every change (moved, completed, deleted, switched off) and an earlier
  launch's leftovers are cancelled. A booking shows the task's title and first note line as they are
  now: changing them books it again. A notification the OS delivered stays in the shade until it is
  tapped or dismissed, or its task is completed, deleted or given another time, and the app does not
  announce it a second time, also when it was delivered while the app was closed. Elsewhere, and for whatever the OS did not deliver, the app
  announces a due reminder while it runs (a notification where possible, and a banner with Open).
  Over 15 minutes late it is only marked fired. A task notification has Complete and Snooze 1
  hour; tapping it opens the task. A tap, Complete or Snooze on a notification that starts the
  app (it was closed) does the same once the app is up. The Android release build keeps the
  notification icon (`res/raw/keep.xml`): without it no notification would show.
- **RM-4** Settings → Notifications → Reminders switches all notifying off and on (the reminders
  stay).
- **RM-5** The permissions sheet lists what this device must allow (notifications; on Android 12+
  exact alarms) with live status and an Allow button each. It opens by itself once per device,
  after the first reminder is added, if something is missing, and from Settings → Notifications →
  Permissions. Tests `reminders_test` (partly ported from `reminders.test.ts`,
  `reminderSchedule.test.ts`).

## Attachments

- **AT-1** The task detail's Attachments section adds any file (up to the server's blob cap, 25 MB
  by default: "Too large to attach. The limit is …"). The file is sealed at once under its own key
  in the chunked blob format (`ATLSBLOB` v2, 64 KiB AES-GCM chunks) and kept on this device;
  its name, type and plaintext hash go in `meta`, encrypted under the same key. Works signed out.
- **AT-2** Signed in, each sync round first uploads the blobs not out yet (`PUT
  /attachments/blobs/<sha>`), then wraps each file key under its task's scope key, bound to the
  attachment, and only then does the `attachment` entity sync. Until then it exists only here
  ("Pending…"); a blob the server refuses stays here ("Failed"). The file key never leaves the
  device except wrapped. Other devices show the name once a held key opens it, else "Attachment".
- **AT-3** Delete (×) soft-deletes with Undo; it syncs. A trashed task hides its attachments.
  Deleting for good (one item, or Empty trash) keeps the file on this device as long as Undo or Redo
  can bring the attachment back, so it comes back with its file; after that the file goes too (at
  the next start at the latest).
- **AT-4** Tapping one opens it: an image in a viewer (with Save), any other file saved where the
  person picks (desktop save dialog, Android's SAF save picker, or a download on the web).
  Cancelling the save picker saves nothing and shows no error. Bytes come from this device, else
  the server, and are checked against the blob's address and the plaintext hash before use. Tests
  `attachments_test`.
  Note: no thumbnails are generated, and there is no separate upload queue screen (retries ride the
  sync rounds). On the web, attachment blobs are cached in IndexedDB (DT-6); when IndexedDB is
  unavailable (some private windows, SY-A-17), files are fetched again when opened.
