# Atlas Todo for Flutter: specs

This port follows [Atlas Todo](https://github.com/atlastodo/atlas-todo) (`~/atlas-todo`, React Native + Expo,
AGPL-3.0-only). It is built spec-first:

1. **Spec.** Each area has a file here that says what the original does, written from its code
   (`packages/todo-core`, `apps/mobile/src`) and its screenshots (`docs/screenshots`). Rules are numbered
   (e.g. `T-SW-3`) so code and tests can point at them.
2. **Core + ported tests.** The pure rules are ported from `packages/todo-core/src/*.ts` into `lib/core/`,
   and that module's `*.test.ts` into `test/*_test.dart`, so both apps are held to the same cases. The
   golden vectors shared with the original's Rust crate run in `test/vectors_test.dart`.
3. **UI.** The Flutter screens follow the spec, in Flutter's own idiom: widgets, `ChangeNotifier`
   state, Material where it fits. The aim is a very similar app, not a pixel copy.

The port started **local-first** (one device, data in `shared_preferences`) and is being extended
to the full app; see [What is left](#what-is-left).

## Status

| Area | Spec | Core (lib/core) | Ported tests | UI |
|---|---|---|---|---|
| Time zones, day boundaries | [time.md](time.md) | ✅ `zoned_time.dart` | ✅ vectors | n/a |
| Recurrence | [tasks.md](tasks.md#recurrence) | ✅ `recurrence.dart` | ✅ vectors | ✅ |
| Quick add | [quick-add.md](quick-add.md) | ✅ `quick_add.dart` | ✅ vectors | ✅ |
| Task rows, swipe, menu, detail | [tasks.md](tasks.md) | ✅ `swipe.dart`, `quick_schedule.dart` | ✅ `swipe_test`, `quick_schedule_test` | ✅ `smoke_test`, `shortcuts_test` |
| Subtasks, indent, ranks | [tasks.md](tasks.md#subtasks) | ✅ `task_tree.dart`, `rank.dart` | ✅ `task_tree_test` | ✅ |
| Smart lists, plan day, select | [lists.md](lists.md) | ✅ `smart_lists.dart`, `plan_day.dart`, `grouping.dart` | ✅ `smart_lists_test`, `plan_day_test` | ✅ `smoke_test` |
| Projects, sections, board | [projects.md](projects.md) | ✅ `duplicate.dart` | ✅ `duplicate_test` | ✅ `projects_test` |
| Filters | [filters.md](filters.md) | ✅ `filter_query.dart` | ✅ vectors | ✅ `filters_screen_test` |
| Calendar | [calendar.md](calendar.md) | ✅ `calendar.dart` | ✅ `calendar_test` | ✅ `calendar_screen_test` |
| Habits | [habits.md](habits.md) | ✅ `habits.dart`, `habit_groups.dart` | ✅ `habits_test`, `habit_groups_test` | ✅ `habits_screen_test` |
| Stats | [stats.md](stats.md) | ✅ `stats.dart` | ✅ `stats_test` | ✅ `stats_screen_test` |
| Navigation, shell, shortcuts | [navigation.md](navigation.md) | n/a | n/a | ✅ `shortcuts_test`, `smoke_test` |
| Settings | [settings.md](settings.md) | n/a | n/a | ✅ `settings_screen_test` |
| Undo / redo history | [history.md](history.md) | ✅ `store.dart` | n/a | ✅ `history_test` |
| Performance with a lot of data | [performance.md](performance.md) | ✅ `store.dart` | n/a | ✅ `performance_test` |
| Account and sync | [sync.md](sync.md) | ✅ `lib/sync/` | ✅ `app_definition_test`, `sync_engine_test`, `sync_server_test`, `sharing_test` (a live server; crypto and wire are core's own tests) | ✅ `account_ui_test` |

Each spec ends with its own checklist (✅ done · 🟡 partial · ⬜ to do · ➖ out of scope).

## What is left

The port is growing from local-first into the full app: accounts, end-to-end encrypted sync and
sharing, plus the local features it skipped. [MISSING.md](MISSING.md) is the working list, in build
order; items move into the area specs as they land.

## Running

    devenv shell -- flutter:web      # the app on :8082 against ATLAS_SERVER (default :8080)
    devenv shell -- flutter:test     # ported tests + vectors + the screen smoke test
    # A local sync server is core's (`devenv up` + `dev` there, :8080). The tests that sync
    # against one use ATLAS_TEST_SERVER (default http://127.0.0.1:8787) and skip when none answers.
