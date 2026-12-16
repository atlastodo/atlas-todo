# Undo and redo history

Not in the original, which offers Undo only on the toast after some actions (complete, delete,
reschedule…). Asked for in this port: every change can be taken back and redone, app-wide.

- **HI-1** Every change to the data (tasks, projects, sections, labels, filters, habits, check-ins) is
  a step of the history. Preferences (theme, swipe actions, …) are not: they are settings, not data.
- **HI-2** Changes less than 500 ms apart join one step, so one gesture that writes several times
  (a drop that re-ranks a list, a burst of keystrokes) undoes as one.
- **HI-3** Undo puts the data back as it was before the newest step; Redo re-applies the newest undone
  step. Making a new change after undoing drops the steps that could have been redone.
- **HI-4** The history keeps the last 100 steps, for this session only: it starts empty when the app
  starts. Importing data, clearing it and resetting the demo are steps like any other.
- **HI-5** Keys: Ctrl/Cmd+Z undoes; Ctrl/Cmd+Shift+Z and Ctrl+Y redo. While a text field has focus the
  keys belong to the field (its own text undo).
- **HI-6** Each undo or redo shows a short toast, "Undone" with a **Redo** action or "Redone" with an
  **Undo** action; with nothing to undo or redo it says "Nothing to undo" / "Nothing to redo".
- **HI-7** Undo and Redo are also buttons: in the sidebar header on wide screens (disabled when there
  is nothing to undo or redo) and at the top of the phone menu.
- **HI-8** The toasts' own Undo buttons keep working; using one is itself a new step. They work on
  the data as it is when pressed, also when a sync round came in between, and take back only what
  the action changed: another device's later edit to another field stays.

Checklist: ✅ HI-1…8 (`history_test`)
