# Projects

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/ProjectScreen.tsx`, `ProjectsScreen.tsx`, `BoardScreen.tsx`, `ArchiveScreen.tsx`, `ui/ProjectTaskList.tsx`,
`ui/BoardCard.tsx`, `ui/CreateProjectSheet.tsx`, `nav/projectMenus.ts`; core `sectionOps.ts`, `boardMove.ts`, `duplicateProject.ts`.

- **P-1** A project has a name, colour, favourite flag and a view: **List** or **Board** (toggle in the header).
- **P-2** List view: tasks without a section first, then each section with a collapsible header and its own
  "Add task". Sections can be renamed, moved, duplicated and deleted.
- **P-3** Hold and drag a task to reorder it, or drop it into another section (on a section header or its
  "Add task" row). Every row drags on its own, subtasks included (dragging a subtask never moves its parent).
  - **T-DD-1** Dropping on the top quarter of a row puts the task **before** it, on the bottom quarter
    **after** it, at that row's level (a subtask dropped beside a top-level task becomes top-level, and the
    other way round). A line shows where it will land.
  - **T-DD-2** Dropping on the middle half of a row **nests** the task as that row's last subtask (the
    original's "nest here" ring); its subtasks come along.
  - **T-DD-3** A drop that would put a task inside its own subtree is refused with a toast (`wouldCycle`).
- **P-4** Board view: one column per section (plus "No section" when used), cards draggable between and within
  columns (on phones via the two-stage hold of N-8c so holding still opens the card's menu while
  held and moving drags the card); "Add section" at the end; each column ends in an add field.
- **P-5** Header menu: Add section, Edit, Duplicate, Show completed, Archive, Delete.
- **P-6** Projects screen lists active projects, then Archived (restore/delete) and Labels.
- **P-7** Favourite projects show in the sidebar. A favourite is the user's own, not the
  project's: it lives in the synced preference map `favorites` (`project:<id>` → on), as in the
  original app, so starring a shared project never stars it for the other members. An older
  project's `is_favorite` flag counts as a favourite until the map says otherwise; the app no
  longer writes that flag. Test `favorites_test`.

- **P-H-1** Below 640 px the project header keeps only the List/Board switch (icons ☰/▥ below
  400 px); favourite, Select and Group & sort move to the top of the ⋯ menu. On phones the project
  ⋯, section ⋯ and folder ⋯ menus open as grouped bottom action sheets (N-8b).

- **IC-1** Projects, filters, habits and routines can wear an icon from one set of 18 (todo-core's
  `PROJECT_ICON_NAMES`: hash, folder, briefcase, home, heart, star, book, code, music, cart, plane,
  dumbbell, school, palette, rocket, coffee, leaf, filter), picked in their editors (a routine from
  its page). The name syncs as `icon`; unset or unknown names show the default (`#` for projects and
  habits, a folder for routines, the filter funnel for filters). Tests: `icons_test`.
- **P-8** A project with no open tasks and no sections says "No tasks here — enjoy the calm." above
  its Add task (the list view). Test: `projects_test`.

Checklist: ✅ P-8 (`projects_test`) · ✅ IC-1 · ✅ P-H-1 (`projects_test`) · ✅ P-1…3, P-5, P-7, T-DD-1…3 · ✅ P-4 (`board_extras_test`), P-6 (`projects_test`) (drag and drop: `drag_test`; core: `duplicate.dart`, tests `duplicate_test` ported from duplicateProject.test.ts,
duplicateSection.test.ts and sectionOps.test.ts; UI: `projects_test`). In list view, sections move up/down from their menu
rather than by drag; on the board, section columns drag to reorder (B-5).

## Board extras

- **B-4** On the board, Show completed adds a Done column at the end (completed top-level tasks,
  newest first; no drops, no add); section columns show open tasks only. The choice is remembered
  per project (`project_show_done`, synced) and applies to the list view too.
- **B-5** A section column's title drags; dropping it on another section column moves the section
  to that place (sections renumbered).
- **B-6** Select works on the board: in select mode a tap on a card selects it (accent border), and
  a right-click opens the bulk menu (L-S-5); the toolbar acts as in lists.
- **B-7** The card menu (and phone action sheet) of an open top-level task on a board has "Move to
  column…": a list of the project's columns (the current one ticked); the move has Undo.
  Tests `board_extras_test`.
- **B-8** On phones a board column ends with room for the + button (as a list does), so it never
  covers the last card or "Add task" (`phone_polish_test`).

## Folders

- **PF-1** A folder (a project with kind `folder`, synced like one) holds projects and other folders,
  never tasks; it is not a destination and does not appear in project pickers. Projects → New
  folder creates one; New/Edit project and folder have a Folder choice (folders only, never itself
  or what is inside it). A project or folder whose parent is missing (or forms a cycle after
  concurrent offline edits) shows at the top level instead of vanishing.
- **PF-2** The sidebar (when it lists all projects), the phone menu and Projects show folders and
  projects as an indented tree, siblings by order then name. Tapping a folder collapses or expands
  it; that is remembered (`folder_collapsed`).
- **PF-3** Move to folder… (the project ⋯ menu, a project's or folder's long press on the phone, a
  folder's ⋯ in Projects) moves it last among its new siblings, with Undo; a folder cannot go
  inside itself. A folder's actions: New project here, New folder here, Edit, Move, Archive (hides
  everything inside until unarchived, tasks included) and Delete (to the trash with everything
  inside, L-6, after a confirmation that says how much). Tests `project_tree_test` (partly ported from
  `projectTree.test.ts`).
