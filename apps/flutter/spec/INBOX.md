# Inbox: gaps found in the Flutter port

Write here: things atlas-todo (`~/atlas-todo`) does that this Flutter port (`~/atlas-flutter`) does
not, or does differently. Append only; do not edit other files. The builder triages each item into
[MISSING.md](MISSING.md) (the build list) and the area specs, then marks it here as `→ triaged`.

One item per entry, in this shape:

```
- **<short name>**: what the original does, in a sentence or two, from the user's point of view.
  Where: <original file(s), e.g. apps/mobile/src/ui/ReminderSection.tsx, or a screenshot>.
  Flutter: <what the port does instead: missing / partial (how) / different (how)>.
```

Group entries under the area headings below; add a heading if none fits.

Entries marked ✓ are triaged into [MISSING.md](MISSING.md); leave new entries unmarked.

## Tasks

- ✓ **Quick-add interactive compose bar and notes**: Quick add includes an interactive chip bar underneath to pick/clear Due date, Priority, Project/Section, Labels, and Recurrence (including creating new projects/labels inline), plus a notes/description input.
  Where: `apps/mobile/src/ui/QuickAdd.tsx`, `apps/mobile/src/ui/TaskComposeBar.tsx`, `apps/mobile/src/ui/composeBar/*.tsx`.
  Flutter: missing (`QuickAddField` only shows read-only parsed chips and has no notes input).

- ✓ **Quick-add `#project` and `@label` autocomplete**: Typing `#` or `@` in quick add opens a suggestion popover listing matching projects/labels plus a "Create …" option, navigable with arrow keys and Enter (or tap on mobile).
  Where: `apps/mobile/src/ui/QuickAdd.tsx`.
  Flutter: missing.

- ✓ **Unlinking recognised quick-add phrases**: Pressing Backspace right after a highlighted date/project/label phrase (or tapping X on the due chip) unlinks it so literal words can stay in the task title.
  Where: `apps/mobile/src/ui/QuickAdd.tsx`.
  Flutter: missing.

- ✓ **Structured recurrence editor**: Editing repeat rules provides frequency choices, an "Every N" interval stepper, Mon–Sun weekday toggles for weekly rules, and an "After completion" toggle.
  Where: `apps/mobile/src/ui/RecurrenceEditor.tsx`.
  Flutter: partial (offers fixed 1x presets; any custom interval or weekday combination prompts the user to type a raw RRULE string).

- ✓ **Inline task and subtask rename**: Tasks in lists and subtasks in task detail can be renamed inline in place; pressing Enter saves and creates a new task below, Escape cancels.
  Where: `apps/mobile/src/ui/TaskRow.tsx`, `apps/mobile/src/ui/KeyboardPinnedRenameBar.tsx`, `apps/mobile/src/screens/TaskDetailScreen.tsx`.
  Flutter: missing (must open task detail to rename).

- ✓ **Start date time-of-day and clear**: Start date supports both a date picker and a time picker, plus a quick Clear action.
  Where: `apps/mobile/src/screens/TaskDetailScreen.tsx`.
  Flutter: partial (Start date only sets start-of-day with no time picker and no Clear chip).

- ✓ **Long-press context menu on touch**: On mobile, long-pressing a task row opens the task action menu (in reorderable lists, holding and releasing without dragging opens it).
  Where: `apps/mobile/src/ui/TaskRow.tsx`.
  Flutter: missing (`showTaskMenu` is only triggered by right-click or the desktop hover `⋯` button).

- ✓ **Bulk right-click context menu**: Right-clicking a task while in multi-select mode opens a bulk context menu showing the selection count and applying Complete/Reopen, Priority, Schedule, Move, Labels, Copy, Duplicate, and Delete to the whole selection.
  Where: `apps/mobile/src/ui/TaskContextMenu.tsx`.
  Flutter: missing (right-click is disabled while in selection mode).

- ✓ **Nested subtasks beyond depth 1**: Any subtask can itself have subtasks in its detail screen and in task lists.
  Where: `apps/mobile/src/screens/TaskDetailScreen.tsx`, `packages/todo-core/src/taskTree.ts`.
  Flutter: partial (`TaskDetail` hides the Subtasks card when `parentId != null` and row hover hides "Add subtask" when `depth > 0`).

## Lists and views

- ✓ **Archive screen and archiving tasks, sections, and habits**: A dedicated Archive screen lists archived projects/folders, tasks, routines, and habits with one-tap Restore; tasks and sections can be archived individually (with Undo).
  Where: `apps/mobile/src/screens/ArchiveScreen.tsx`, `apps/mobile/src/screens/TaskDetailScreen.tsx`, `apps/mobile/src/screens/BoardScreen.tsx`.
  Flutter: partial (only projects and habits can be archived, shown inside Projects / Habits; tasks and sections cannot be archived and there is no Archive screen).

- ✓ **Completed screen search, project filter, and time buckets**: The Completed screen has a header bar to search completed tasks by title and filter by project, and groups into This week / This month / Older (with This month and Older collapsed by default).
  Where: `apps/mobile/src/screens/CompletedScreen.tsx`.
  Flutter: partial (no search bar or project filter; groups by individual completion day).

- ✓ **Upcoming screen group and sort options**: Upcoming includes the list group/sort options menu (defaulting to Group by date, Sort manual) and remembers the user's choice.
  Where: `apps/mobile/src/screens/UpcomingScreen.tsx`, `apps/mobile/src/ui/ListPrefMenu.tsx`.
  Flutter: missing (Upcoming hardcodes day/month grouping with no `ViewOptionsButton`).

- ✓ **Sort by "Last modified"**: List sort options include Last modified (`modified`).
  Where: `apps/mobile/src/ui/ListPrefMenu.tsx`, `packages/todo-core/src/grouping.ts`.
  Flutter: missing (`SortBy` only has Manual, Due date, Priority, Name, Date added).

- ✓ **Selection toolbar Copy and Duplicate**: The multi-select toolbar includes Copy and Duplicate buttons alongside Complete, Schedule, Move, Labels, Priority, and Delete.
  Where: `apps/mobile/src/ui/SelectionToolbar.tsx`.
  Flutter: partial (Copy and Duplicate are missing from `SelectionToolbar`).

- ✓ **Drag-to-reorder in smart lists**: Tasks can be dragged to reorder in smart lists (Inbox, Today, All tasks, etc.) when sorted manually.
  Where: `apps/mobile/src/ui/GroupedTaskList.tsx`, `apps/mobile/src/screens/InboxScreen.tsx`.
  Flutter: partial (`TaskDragScope` is only mounted in `ProjectScreen`, not in Inbox or other smart lists).

- ✓ **Filter custom icons and inline query editing**: Saved filters support custom icons in addition to colour, and opening a filter lets you edit its query inline with live results and auto-save on blur.
  Where: `apps/mobile/src/screens/FilterScreen.tsx`, `apps/mobile/src/ui/StyleEditor.tsx`.
  Flutter: partial (filters use a fixed icon, and editing opens a separate dialog/page).

## Projects

- ✓ **Board multi-select and bulk actions**: Board cards support multi-select, the selection toolbar, and bulk actions.
  Where: `apps/mobile/src/screens/BoardScreen.tsx`.
  Flutter: missing (the Select button is hidden in Board view and board cards cannot be selected).

- ✓ **Board "Done" column and persisted "Show completed"**: Enabling "Show completed" on a board displays completed tasks in a dedicated Done column, and the toggle is remembered per project.
  Where: `apps/mobile/src/screens/BoardScreen.tsx`, `apps/mobile/src/hooks/usePreferences.ts`.
  Flutter: different (completed tasks are mixed into each section column, and `_showCompleted` is ephemeral widget state).

- ✓ **Board drag-to-reorder columns and tap-to-move card**: Board columns can be dragged to reorder, and card menus include "Move to column" for touch devices.
  Where: `apps/mobile/src/screens/BoardScreen.tsx`, `apps/mobile/src/hooks/useColumnDnd.ts`.
  Flutter: partial (columns only reorder via Move up/down in the section menu; cards have no tap-to-move-column action).

## Habits

- ✓ **Quick Habits dialog on `H` shortcut**: Pressing `H` on desktop opens a quick Habits modal over the current screen so you can check in without leaving your task list.
  Where: `apps/mobile/src/ui/HabitsDialog.tsx`, `apps/mobile/src/data/HabitsDialogContext.tsx`.
  Flutter: different (`H` navigates away to the Habits screen).

- ✓ **Custom icons for habits and routines**: Both habits and routines let you pick a custom icon in addition to colour.
  Where: `apps/mobile/src/screens/HabitsScreen.tsx`, `apps/mobile/src/ui/AddHabitSheet.tsx`, `apps/mobile/src/ui/projectIcons.ts`.
  Flutter: missing (habits use a fixed `#` icon and routines use a fixed folder icon).

- ✓ **Drag habits into or out of routines**: In "All" view, dragging a habit across a routine boundary moves it into or out of that routine.
  Where: `apps/mobile/src/screens/HabitsScreen.tsx`, `apps/mobile/src/lib/habitReorder.ts`.
  Flutter: partial (drag only reorders among siblings and ignores drops across routine edges).

## Calendar and stats

- ✓ **Swipe to change month or week in Calendar**: On mobile, swiping horizontally animates to the previous or next month/week.
  Where: `apps/mobile/src/screens/CalendarScreen.tsx`.
  Flutter: missing (only `<` / `>` header buttons navigate).

- ✓ **Subtasks on Calendar**: Open subtasks with due dates appear on the calendar grid and in the agenda.
  Where: `apps/mobile/src/screens/CalendarScreen.tsx`.
  Flutter: different (`calendar.dart` filters `t.parentId == null`, hiding dated subtasks).

## Settings and data

- ✓ **Smart dates setting meaning**: The "Smart dates" toggle in Settings → Tasks & gestures turns natural-language date parsing in Quick Add on or off.
  Where: `apps/mobile/src/screens/settings/TasksSection.tsx`, `apps/mobile/src/ui/QuickAdd.tsx`.
  Flutter: different (`smartDates` controls whether due dates display as "Today"/"Tomorrow" instead of absolute dates, while Quick Add always parses dates).

- ✓ **Date format, Region, and Auto time format settings**: Calendar & time settings include Date format (Auto / Short / Medium / Long with live preview), Region locale, and an Auto option for Time format.
  Where: `apps/mobile/src/screens/settings/CalendarSection.tsx`.
  Flutter: missing (only Week start, Show week numbers, and 12h/24h Time format).

- ✓ **Haptics toggle**: Mobile settings include a toggle to enable or disable haptic feedback.
  Where: `apps/mobile/src/screens/settings/TasksSection.tsx`.
  Flutter: missing.

- ✓ **File-based Export and non-destructive Merge Import**: Export downloads/saves a `.json` bundle file (requiring password confirmation when signed in), and Import picks a file and merges it via LWW without wiping existing data.
  Where: `apps/mobile/src/screens/settings/DataSection.tsx`, `apps/mobile/src/lib/dataTransfer.ts`.
  Flutter: different (Export shows a copy-to-clipboard dialog; Import pastes JSON into a text field and replaces everything).

## Account, sync and sharing

- ✓ **API tokens**: Settings includes an API tokens section to create and revoke end-to-end-encrypted tokens for CLI and automation integrations (e.g. n8n, `atlas` CLI).
  Where: `apps/mobile/src/screens/settings/ApiTokensSection.tsx`.
  Flutter: missing (and not yet listed in `spec/MISSING.md`).

- ✓ **Custom server URL setting**: Settings includes a Server section to point the app at a self-hosted Atlas server.
  Where: `apps/mobile/src/screens/settings/ServerSection.tsx`.
  Flutter: missing (and not yet listed in `spec/MISSING.md`).

## Other

- ✓ **Remember last visited view**: The app remembers and reopens the last visited view across launches (alongside the default home view setting).
  Where: `apps/mobile/src/nav/navModel.ts`, `spec/navigation.md` (N-6).
  Flutter: missing (always lands on the configured default view).

- ✓ **Missing keyboard shortcuts (`Backspace`, `Ctrl/Cmd+C`, `Ctrl/Cmd+D`, inline `A`/`Q`)**: `Backspace` deletes the cursor task (alongside `#` and `Delete`), `Ctrl/Cmd+C` copies and `Ctrl/Cmd+D` duplicates selected/cursor tasks, and `A`/`Q` focuses the inline Quick Add field on desktop.
  Where: `packages/todo-core/src/hotkeys.ts`, `apps/mobile/src/ui/QuickAdd.tsx`.
  Flutter: partial (`Backspace`, `Ctrl/Cmd+C`, and `Ctrl/Cmd+D` are unbound; `A`/`Q` always opens the modal compose dialog).

- ✓ **Command palette fuzzy matching and habit/routine targets**: The command palette ranks results with fuzzy matching and keyword aliases, and lists individual habits and routines as jump targets.
  Where: `apps/mobile/src/ui/CommandPalette.tsx`, `apps/mobile/src/hooks/useCommands.ts`, `packages/todo-core/src/fuzzy.ts`.
  Flutter: partial (uses plain substring `contains` matching and omits individual habits and routines).

## Phone and mobile

- ✓ **Phone Menu bottom sheet instead of left drawer**: Tapping Menu in the bottom tab bar opens an 85%-height swipe-to-dismiss bottom sheet with large touch-friendly card rows grouped under section headings (Smart lists, Favorites, Views & Tools, Projects, Filters, History & Trash, Settings) and long-press action sheets on projects, folders, and filters.
  Where: `apps/mobile/src/ui/MobileMenuModal.tsx`, `apps/mobile/src/ui/useSheetDismiss.ts`.
  Flutter: different (Menu opens a narrow left-edge `Drawer` reusing the compact desktop sidebar, with no long-press actions on nav items).

- ✓ **Press-and-hold FAB radial shortcut for Habits**: When Habits is enabled, pressing and holding the `+` FAB slides a circular Habits (flame) button up above it — slide up and release to open the quick Habits dialog immediately, or release elsewhere to leave it popped out for a tap; includes a first-time callout tip.
  Where: `apps/mobile/src/ui/FloatingAddButton.tsx`, `apps/mobile/src/ui/HabitsShortcutTip.tsx`.
  Flutter: missing (the FAB is tap-only for adding a task).

- ✓ **Keyboard-pinned quick-add with discard confirmation**: On phones, tapping `+` opens a keyboard-pinned quick-add sheet that dismisses after adding a task, and prompts "Discard task?" if you tap the backdrop while a draft title, notes, or chips are entered.
  Where: `apps/mobile/src/ui/KeyboardPinnedTaskAdd.tsx`.
  Flutter: different (`showCompose` stays open after adding and silently discards any typed draft when tapping outside).

- ✓ **Pull-down-to-dismiss Task Detail sheet on phones**: On phones, opening a task presents it as a pull-down-to-dismiss bottom sheet (coordinated with scrolling) with a bottom action sheet for `⋯` actions.
  Where: `apps/mobile/src/screens/TaskDetailWebFrame.tsx`, `apps/mobile/src/ui/useSheetDismiss.ts`.
  Flutter: different (pushes a full-screen `MaterialPageRoute` with a back button and a popup menu).

- ✓ **Phone project header overflow collapsing**: Below 640 px, the project header keeps only the List/Board toggle and folds Favorite, Edit, Select, and Group/Sort into a single overflow menu (and below 400 px shrinks List/Board to icons) so the project title isn't squeezed.
  Where: `apps/mobile/src/ui/ProjectHeaderActions.tsx`.
  Flutter: partial (keeps Select, Favorite, View options, `⋯`, and the Board icon all inline in the header row on narrow screens).

- ✓ **Phone Settings horizontal section pill bar**: On phones, Settings shows a horizontal scrollable pill bar at the top to switch sections in place.
  Where: `apps/mobile/src/screens/SettingsScreen.tsx`.
  Flutter: different (shows a vertical list of sections and pushes a separate page per section).

- ✓ **Touch-friendly bottom sheets for list options**: Group/Sort options open in a swipe-to-dismiss bottom sheet on phones.
  Where: `apps/mobile/src/ui/ListPrefMenu.tsx`, `apps/mobile/src/ui/BottomSheet.tsx`.
  Flutter: different (`ViewOptionsButton` opens a desktop-style `PopupMenuButton` dropdown).

- ✓ **Haptic feedback across phone interactions**: Tactile haptics fire on bottom tab switches, opening the Menu sheet, long-press menus, completing tasks, checking in habits, drag-and-drop lift/drop, and holding the FAB (controlled by the Haptics setting).
  Where: `apps/mobile/src/lib/haptics.ts`, `apps/mobile/src/ui/MobileBottomNav.tsx`, `apps/mobile/src/ui/MobileMenuModal.tsx`, `apps/mobile/src/ui/TaskRow.tsx`, `apps/mobile/src/screens/HabitsScreen.tsx`, `apps/mobile/src/ui/FloatingAddButton.tsx`.
  Flutter: partial (`HapticFeedback` is only wired in `SwipeableRow`).

- ✓ **Mobile permissions sheet and Android exact alarms**: A root-level permissions bottom sheet (auto-shown once after onboarding and reachable from Settings → Notifications) displays live status and one-tap fixes for Notification permission and Android Exact Alarms (`SCHEDULE_EXACT_ALARM`).
  Where: `apps/mobile/src/ui/PermissionsSheet.tsx`, `apps/mobile/src/ui/PermissionExplainerHost.tsx`, `apps/mobile/modules/atlas-exact-alarm/index.ts`.
  Flutter: missing.
