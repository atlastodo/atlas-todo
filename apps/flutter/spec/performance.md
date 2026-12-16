# Performance

How the app stays quick with a lot of data. The yardstick is 5,000 tasks across 50 projects, with
labels, subtasks and recurring tasks.

- **PERF-1** A task list builds only the rows in view (and a little around them), however long it
  is: the smart lists, Completed and the other lists on a `ListPage`, a project's list, and Search's
  results. A screen opens, and a row ticks, in the time a screenful takes, not the whole list. (A
  task's own subtasks are built with it.) Test: `performance_test`.
- **PERF-2** A change costs what it changed: one pass over the tasks tells which changed (for the
  activity, AC-*, the Last modified stamp and the history), and the history (HI-1…4) keeps each
  record encoded on its own, a record a step left alone shared with the step before, so its 100
  steps hold the changes, not 100 copies of the data. Behaviour: `history_test`, `activity_test`.
- **PERF-3** Looking up a task, project, section or label by id, the live tasks and a task's
  subtasks are indexed once per change, not searched per row. Behaviour: the whole suite.

Measured with 5,000 tasks (debug test build, first frame; before → after):

| | Before | After |
|---|---|---|
| First frame | 9.2 s | 0.3 s |
| Today | 5.7 s | 0.1–0.3 s |
| Upcoming | 14–16 s | 0.2–0.4 s |
| A 600-task project | 11.7 s | 0.3 s |
| Search, 5,000 matches | 44 s | 0.25 s |
| Ticking a task on Today | 5.5–6.2 s | 0.25–0.5 s |

Checklist: ✅ PERF-1 (`performance_test`) · ✅ PERF-2, PERF-3 (behaviour; the speed by the table
above, measured by hand)
