# Atlas Todo for Flutter

A local-first Flutter port of [Atlas Todo](../atlas-todo), the React Native / Expo app. It keeps the
original's look and behaviour (smart lists, quick add in nine languages, projects with list and board
views, swipe actions, plan day, a calendar, habits with streaks, stats and filters). It works on the
device alone, or signed in to an [Atlas server](https://github.com/atlastodo/atlas) with end-to-end
encrypted sync, sharing one account with the original apps.

Licensed AGPL-3.0-only, like the original.

## Running

Tools come from [devenv](https://devenv.sh) (Flutter, Chromium, inotify-tools, an Android SDK and emulator):

    devenv shell -- run              # the app in Chromium; saving a .dart file hot-reloads
    devenv shell -- phone            # the app on an Android emulator (Pixel 6), same hot reload
    devenv shell -- serve            # a web server on :8080, for any browser
    devenv shell -- flutter test     # every test
    devenv shell -- flutter analyze
    devenv up                        # a local Atlas server (Postgres + atlas-server) on :8787

To try sync, run `devenv up`, then Settings → Account & sync → Create an account with server
`http://localhost:8787` (`http://10.0.2.2:8787` from the Android emulator).

## How it is built

The port is spec-driven. Each area has a spec in [`spec/`](spec/README.md) with numbered rules
derived from the original's code and screenshots, and a checklist of what is done. Each rule is
implemented in this order:

1. **Core.** The original's pure TypeScript modules (`packages/todo-core`) are ported to `lib/core`.
2. **Ported tests.** Their `*.test.ts` files become `test/*_test.dart`, and `test/vectors` holds
   golden cases generated from the original for time zones, recurrence, quick add and filters.
3. **UI.** The screens follow the spec in idiomatic Flutter, with widget tests ported from the
   original's `*.test.tsx` where it has them.

```
lib/
  core/      pure logic: dates and zones, recurrence, quick add, filters, habits, ranks, swipe, stats…
  data/      models, the ChangeNotifier store (JSON in shared_preferences) and the demo seed
  sync/      the Atlas client: crypto (held to the core test vectors), wire format, API, sync engine
  ui/        shell and navigation, task rows and detail, screens, sheets and widgets
spec/        the specs and their checklists
test/        ported core tests, vectors, and widget tests per screen
```

## Differences from the original

- Sync covers your own data; shared projects, passkeys, attachments and notifications are not
  there yet ([`spec/MISSING.md`](spec/MISSING.md)).
- Days are the device's. The original lets you set a time-zone preference.
- A routine (habit group) has no detail page of its own yet.
- The third stat card shows the best habit streak, since the focus timer is out of scope.

See [`spec/README.md`](spec/README.md) for the full status.
