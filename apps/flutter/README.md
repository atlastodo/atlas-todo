# Atlas Todo (Flutter app)

The Atlas Todo app for Android, the web and the Linux desktop: smart lists, quick add in nine
languages, projects with list and board views, swipe actions, plan my day, a calendar, habits with
streaks, a focus timer, stats and filters. It works on the device alone, or signed in to an
[Atlas server](https://github.com/atlastodo/atlas) with end-to-end encrypted sync and shared
projects.

Licensed AGPL-3.0-only.

## Running

Tools come from [devenv](https://devenv.sh) at the repository root (Flutter, Rust, and an Android
SDK and emulator on request); see [CONTRIBUTING.md](../../CONTRIBUTING.md#development-environment).

    devenv shell -- flutter:web       # the app on :8082 for any browser
    devenv shell -- flutter:linux     # the desktop app
    devenv shell -- flutter:android   # on a device or emulator (needs the Android SDK)
    devenv shell -- flutter:test      # every test
    devenv shell -- lint              # format and analysis (and the CLI's)

To try sync, run a server from a core checkout (its `devenv up`, then `dev`, on :8080), then
Settings → Account & sync → Create an account with server `http://localhost:8080`
(`http://10.0.2.2:8080` from the Android emulator).

## How it is built

The app is spec-driven. Each area has a spec in [`spec/`](spec/README.md) with numbered
requirements and a checklist of what tests cover; a change starts in the spec, and its tests cite
the requirement's id.

Sync, encryption and the wire format come from Atlas core's Dart client (`atlas_client`, pinned to
a core release in `pubspec.yaml`) and its Rust client core (`libatlas_bridge`, fetched by
`tool/build_core.sh`). What makes it a to-do app is the app definition the app registers with it,
[`app-definition.json`](../../app-definition.json), and everything in `lib/`.

```
lib/
  core/      pure logic: dates and zones, recurrence, quick add, filters, habits, ranks, swipe, stats…
  data/      models, the store and its persistence, reminders, the demo seed
  sync/      todo on top of atlas_client: the app definition, mapping, account and session
  ui/        shell and navigation, task rows and detail, screens, sheets and widgets
spec/        the specs and their checklists
test/        unit and widget tests per spec, and live-server tests (skipped without a server)
tool/        build_core.sh (the client core's binaries) and release.sh (release assets)
```

See [`spec/README.md`](spec/README.md) for the full status and [`spec/MISSING.md`](spec/MISSING.md)
for what is not built yet.
