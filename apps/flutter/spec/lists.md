# Lists

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/TodayScreen.tsx`, `UpcomingScreen.tsx`, `InboxScreen.tsx`, `AllTasksScreen.tsx`,
`CompletedScreen.tsx`, `TrashScreen.tsx`, `ui/GroupedTaskList.tsx`, `ui/ListPrefMenu.tsx`, `ui/PlanDaySheet.tsx`,
`ui/SelectionToolbar.tsx`; core `smartLists.ts`, `planDay.ts`, `grouping.ts`, `trash.ts`.

## Smart lists

- **L-1** Inbox: open, top-level tasks without a project (`inboxTasks`).
- **L-2** Today: open tasks due today or earlier (`todayTasks`), shown in groups **Overdue** (red) then **Today**.
- **L-3** Upcoming: open tasks due from tomorrow (`upcomingTasks`), grouped per day for the next week
  ("Tomorrow", "Fri 10 Oct"), then per month: a month whose first days fall in that week, so are
  listed above on their own, reads "Rest of December", a whole one "January" (`format_test`). Its group and sort options (default: by date, manual)
  can be changed and are remembered; the other groupings are those of the other lists.
- **L-4** All tasks: every open task, grouped by project.
- **L-5** Completed: completed tasks newest first (`completedHistory`), in Today / This week / This
  month / Older, the last two collapsed at first. Once there is any history, a search field (title)
  and a project filter narrow the list.
- **L-6** Recently deleted (trash), as todo-core's `trash.ts`: deleting a task, project, folder,
  section, saved filter, label or habit (a routine too) moves it to the trash (a synced
  `deleted_at`) instead of removing it. What it holds goes with it at read time and comes back with
  it: the tasks of a project, folder or section, the projects in a folder, the members of a
  routine, a habit's check-ins. Recently deleted lists the top of each deletion, newest first, each
  with its kind, "Deleted <when>" and "N days left"; each has Restore and Delete forever, and Empty
  trash removes all (after a confirm). An item 30 days in the trash is removed for good when the
  app opens and every 6 hours while it runs, on whichever device gets there first (the removals
  sync). Signed in, that waits for a sync round that went through, so what another device restored
  meanwhile is not removed; a device the server signed out (SY-A-4b) removes nothing until it is
  signed in again. What sits in a shared project this account may not edit (SH-8) is listed without
  Restore and Delete forever, and neither Empty trash nor the 30 days remove it here. Removing a project or folder for good takes its sections, tasks, nested projects and
  their activity along; a section its tasks; a routine its members and check-ins; a task its
  reminders, comments, attachments and activity; a label leaves the tasks that wore it. Deleting
  records `project_deleted` / `section_deleted` (and `*_restored` on restore); removing for good
  records nothing. Tests `trash_test`.
- **L-7** Each list header shows a toolbar: list-specific action (Plan day on Today), **Select**, and a view menu
  (group by, sort by, show completed). The choice is remembered per list.

## Plan day (Today)

Core `planDay.ts` → `lib/core/plan_day.dart` (tests `test/plan_day_test.dart`).

- **L-PD-1** "Plan day" opens a sheet listing overdue tasks then today's (`planDayItems`).
- **L-PD-2** For each: **Keep** (stays today; for an overdue task the date is unchanged), **Postpone** to one of the
  next 7 days (`planDayPostponeOptions`), or **Later** (decide another time; no change).
- **L-PD-2b** A decided change shows under the task in the accent text colour ("Moves to Saturday",
  "Added from upcoming"), so what Apply will do stands out; an undecided overdue date stays red.
- **L-PD-3** A section "Pull in from upcoming" offers the next 7 days' tasks (`planDayUpcoming`); keeping one
  moves it to today.
- **L-PD-4** Done writes only the changed dates (`planDayWrites`) as one undoable step.

## Selection

- **L-S-1** Select mode turns checkboxes into selection marks; tapping a row toggles it.
- **L-S-2** A toolbar shows Cancel, the count and All on the left, and on the right: Complete,
  Schedule, Move to…, Labels…, Priority, Copy, Duplicate (with Undo), Delete. Undo after Complete
  also removes the next occurrence each recurring task made, as a single task's Undo does. Where they don't fit
  (phones) the actions scroll sideways.
- **L-S-3** Esc clears the selection; Ctrl/Cmd+A selects all in the list.
- **L-S-4** Paint selection: in select mode, press a row and drag across others to select the run from it to
  the row under the pointer (or deselect it, when the first row was already selected). Dragging back shrinks
  the run and restores rows. With a mouse the whole row starts it; on touch, drag along the selection marks
  (the rest of the row still scrolls). On touch the mark's target is the row's whole left gutter,
  about 60 × 60 px, and a vertical move of 5 px there starts painting before the list can scroll.
  After `usePaintHandlers` / `SelectionProvider.paint*`.

## Touch

- **L-T-1** On touch, holding a row opens the task menu while the finger is still down (N-8c).
  Where rows can be dragged, a short hold (~220 ms) arms the row softly in place without entering
  the drag animation: moving (> 10 px) enters drag-to-reorder/nest, while holding still (~460 ms)
  opens the task menu immediately while held (`batch1_lists_test`).

## Grouping and sorting

- **L-G-1** Group by: none, date, priority, project, label. Sort by: manual, date, priority, name, last
  modified (newest edit first; every edit stamps `updated_at`).
- **L-G-2** "Show completed" (in the view menu; a switch in the phone's sheet) appends a Completed group,
  newest first, of the list's completed tasks: on Today those completed today, on Upcoming those due after
  today, on Inbox those without a project, on a label's list those with the label, on All tasks all of
  them. A project has its own Show completed in its ⋯ menu (P-*), and a filter says it in its query, so
  neither offers this one.
- **L-G-3** On phones the options open in a bottom sheet with large rows; picking one applies it and
  closes the sheet.

## Checklist

- ✅ L-1…3, L-5, L-6, L-G-3 (L-G-3: `batch1_lists_test`; L-2: `smart_lists_test`) · ✅ L-4, L-7, L-G-1, L-G-2 (`batch1_lists_test`) (Recently deleted is L-6, `trash_test`)
- ✅ L-PD-1…4 (core: `plan_day_test`; UI: `smoke_test` "plan day")
- ✅ L-S-1…4 (UI: `smoke_test` "select mode"; Ctrl+A selects all, Esc clears; paint: `drag_test`)
- ✅ L-T-1 (`batch1_lists_test`)

## Drag in smart lists

- **L-D-1** In Today, Upcoming, Inbox, All tasks, a filter or a label sorted **Manual**, rows drag
  (long press) like a project's: a drop before or after a row only reorders (the task keeps its
  project and section; its rank lands between the target and the target's neighbour; where those two
  have the same rank, the tasks tied with them are renumbered to make room), and a drop
  onto a row nests it (T-DD-3). Other sorts don't drag (`smart_reorder_test`).

## Rename in place

- **L-R-1** "Rename" in a task's menu, or F2 on the cursor row, turns the row's title into a field
  (text selected). Enter saves and opens a "New task" field right under it: Enter there adds a task
  with the same project, section, parent and due date just below, and moves on under the new one.
  Esc cancels a rename or closes the field without adding; leaving the field saves what was typed.
  Works for subtasks too (`inline_rename_test`). On phones a bar rides on the keyboard while
  renaming: Date (the due picker for the task) and Notes (opens the task's detail), as atlas-todo's
  `KeyboardPinnedRenameBar` (`phone_polish_test`).

## Archive

- **AR-1** "Archive" in a task's menu tucks it away (toast with Undo): it leaves every list but is not
  deleted. The task's `archived_at` syncs as atlas-todo's does.
- **AR-2** "Archive section" in a section's menu hides the section and its tasks (toast with Undo);
  they come back together.
- **AR-3** The Archive screen (sidebar, phone menu, palette) lists archived projects, sections, tasks,
  routines and habits (a habit names its routine), each with Restore; empty, it says "Nothing
  archived". Tasks hidden only by an archived project or section come back with it and are not listed.
- **AR-4** The sidebar's Settings row and sync line stay pinned under the scrolling list.

Checklist: ✅ AR-1…4 (`archive_test`, ported from ArchiveScreen.test.tsx's restore case).

- **L-S-5** In select mode a right-click on a row opens the bulk menu at the pointer, headed by the
  count ("2 selected"): Complete/Reopen, Priority 1–4 / No priority, Schedule…, Move to…, Labels…,
  Copy, Duplicate, Delete, each acting on the whole selection with an Undo toast as in the toolbar.
  A right-clicked row that was not selected joins the selection first. Test in `batch1_lists_test`.

- **L-S-8** In select mode each section header, and each board column header, has a selection mark.
  Marking it selects the section and all its tasks; clearing it, or clearing one of its tasks,
  takes the section out of the selection (its other tasks stay selected). While a section is
  selected the toolbar offers only what applies to sections and tasks alike: Move to… (another
  project, the section with its tasks), Archive and Delete (the section with its tasks, and the
  other selected tasks), each one undo step with an Undo toast. A section's ⋯ menu (list and board)
  has **Select**, which starts select mode with that section and its open tasks marked. Test:
  `section_select_test`.

Phones (`isPhone`, native phone apps < 900 px, N-3a):

- **L-S-6** The + button hides while selecting; the selection toolbar has the bottom to itself.
- **L-S-7** The toolbar's Priority, Move to… and Labels… open bottom sheets, and in select mode a
  long press on a row opens the bulk actions of L-S-5 as a grouped bottom action sheet (N-8b) while
  the finger is still down (N-8c; the held row joins the selection first). The toolbar's Cancel has
  no "(Esc)".
- **L-S-9** Paint selection on phones (L-S-4) starts only on a row's selection mark; dragging
  elsewhere still reorders. To show it, the marks are larger in select mode, and the first time
  select mode opens a hint under the toolbar says "Drag along the circles to select more" until
  closed or used (then never again).

Checklist: ✅ L-S-6…7, L-S-9, L-S-4 on touch (`phone_polish_test`), ✅ L-S-8 (`section_select_test`)
