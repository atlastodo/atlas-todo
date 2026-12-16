# Quick add

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `packages/todo-core/src/quickAddParse.ts`, `quickAddLexicons*.ts`, `apps/mobile/src/ui/QuickAdd.tsx`,
`ui/TaskComposeBar.tsx`, `ui/FloatingAddButton.tsx`. Flutter: `lib/core/quick_add.dart`, `lib/ui/widgets/quick_add_field.dart`.

- **QA-1** Natural-language parsing of dates and times, `every …` recurrence, `p1`–`p4`, `@label` and `#project`,
  in English plus the chosen language (9 lexicons).
- **QA-2** Everything recognised (the date, the repeat, `#project`, `@labels`, the priority) is highlighted in
  the field as you type, with chips underneath. The highlight lies behind the cursor and the
  selection, so both stay plain to see in a recognised phrase, and it stays while a phone's keyboard
  is still composing a word. The chips always match the text: "2 dec" edited to "27 dec" reads 27 Dec.
  A time written apart from its date ("tomorrow call mum 5pm") is highlighted too.
- **QA-3** Enter adds and keeps the field open for the next task; Esc closes it (QA-19).
- **QA-4** Adding in a list uses that list's defaults (project/section; Today → due today; Upcoming →
  due tomorrow; a label's list → that label), the + button's compose sheet included.
- **QA-5** An unknown `@label` is created; an unknown `#project` stays in the title.
- **QA-6** On phones a floating **+** button opens a compose sheet at the bottom (QuickAdd with chips for
  date, priority, project, labels).
- **QA-7** The phone sheet rides on the keyboard and closes once a task is added. Tapping the
  backdrop, pulling the handle down or Esc with a draft asks "Discard task?" (Cancel keeps it); an
  empty sheet just closes (`phone_compose_test`).

Checklist: ✅ QA-1 (`vectors_test`), QA-7 · ✅ QA-2, QA-4…6 (`quick_add_ui_test`), QA-3 (`quick_add_escape_test`)

- **QA-8** Typing `#` or `@` and letters opens a suggestion list under the field: matching projects
  (or labels), then "Create project/label “…”" when none matches exactly. ↑/↓ move the highlight,
  Enter or Tab accepts, Esc closes the list; a tap picks. Accepting replaces the word with
  `#Name ` (creating the project or label first for Create), all of it when the cursor is inside it.
- **QA-9** While the field is focused (not the dense subtask/inline fields) a compose bar sits under
  it: Date, Priority, Project (not for subtasks), Labels, Repeat and Notes chips. A picked value shows
  on its chip with ✕ to clear, and overrides what the text says (a picked date also stops the text's
  date being read); the chip under the text for what it overrides goes. Labels are added to the
  text's. Adding resets the bar.
- **QA-10** The first Backspace with the caret right after a recognised phrase (a date, a repeat,
  `p1`, `#project`, `@label`) unlinks it instead of deleting a character: the words stay in the field
  and the title, and that date, repeat, priority, project or label is not set ("Buy tomorrow's
  bread"); the # / @ suggestions close, so Enter adds the task. A second Backspace deletes as usual. A phone's on-screen keyboard counts too (its Backspace arrives as an edit, which is undone).
  Only a plain Backspace does this: Delete, deleting a selection and Ctrl+Backspace delete as usual.
  ✕ on the date chip unlinks the date (and its time) as well; a date that only comes from a repeat
  has no ✕. The unlinked words are never read as something else ("every monday" does not become
  Monday), while another date, repeat, priority, project or label in the text still counts. An
  unlink is forgotten once its phrase leaves the text. Tests `quick_add_compose_test`.

Phones (`isPhone`, native phone apps < 900 px, N-3a):

- **QA-11** The compose bar is one row that scrolls sideways instead of wrapping onto more lines,
  so the keyboard-pinned sheet stays short. Its end fades out, so a chip cut off at the edge shows
  there is more to scroll to.
- **QA-12** The field ends in a send button (↑ on the accent colour), enabled once there is text; it
  adds like Enter, so a task can be added without the keyboard's Enter (after a chip closed the
  keyboard, say). Every field but the dense inline ones has it, wide screens included.
- **QA-13** The compose sheet shows no example line ("Try “Pay rent…”") under the empty field.
- **QA-14** The compose bar's pickers open as bottom sheets: Date (quick dates, the calendar, a
  time), Priority (P1–P4, No priority), Project (Inbox, projects and their sections, and a "New
  project" typed in place), Labels (tap to toggle, and a "New label" typed in place) and Repeat
  (the presets and the RP-1 editor: every N, weekdays, after completion). Wide screens keep their
  menus and dialogs.
- **QA-15** "+ Add task" in a project's list, a section or a board column opens quick add with that
  project and section preset: on phones the compose sheet; on wide screens (web and desktop) the
  full quick add field in place, expanding down from the row with its compose bar and send button,
  as the quick add at the top of Today does (Esc or ✕ closes it). "Add a subtask" in a task's
  detail opens the compose sheet on phones, with the parent preset; wide screens keep its compact
  inline field.

- **QA-16** The compose sheet looks like atlas-todo's (`KeyboardPinnedTaskAdd.tsx`, `QuickAdd.tsx`
  with `isModal`): a card with rounded top corners over a dimmed backdrop, a grab handle, the title
  field without a frame or + icon, a "Description…" field always under it (so no Notes chip), a
  divider, then one row: the compose chips and a large round send button (↑, accent; grey while
  there is nothing to add).
- **QA-17** The compose bar starts from where it was opened (QA-4): Date shows today in Today and
  tomorrow in Upcoming, Project shows the project (and section) it was opened in, Labels the label
  of a label's list. These are defaults, not picks: a date or `#project` typed in the text still
  wins, and ✕ on the chip drops the default (no date, Inbox, no label). What the chips show is what
  the task gets: a repeat picked in the bar keeps the list's date, a repeat typed in the text brings
  its own.

- **QA-18** Tapping or clicking quick add's Description field, or its Notes chip, moves the cursor
  there and keeps quick add open (sheet, dialog or field), on every platform.
- **QA-19** One Esc closes quick add wherever it is (the Today field, a list's "+ Add task", a
  subtask's field, the dialog). With nothing typed or picked it just closes; with a title, notes or
  a picked chip it first asks "Discard task?": Discard empties and closes it, Cancel keeps it as it
  was. The phone sheet does the same through QA-7.

Checklist: ✅ QA-11…17 (`phone_polish_test`), ✅ QA-18 (`quick_add_notes_test`), ✅ QA-19 (`quick_add_escape_test`)
