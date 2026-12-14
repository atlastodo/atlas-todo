# Atlas Todo

[![CI](https://github.com/atlastodo/atlas-todo/actions/workflows/ci.yml/badge.svg)](https://github.com/atlastodo/atlas-todo/actions/workflows/ci.yml)
[![License: AGPL-3.0-only](https://img.shields.io/badge/license-AGPL--3.0--only-blue.svg)](./LICENSE)
[![Latest release](https://img.shields.io/github/v/release/atlastodo/atlas-todo)](https://github.com/atlastodo/atlas-todo/releases/latest)
![Status: pre-1.0](https://img.shields.io/badge/status-pre--1.0-orange.svg)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/atlastodo/atlas-todo/badge)](https://scorecard.dev/viewer/?uri=github.com/atlastodo/atlas-todo)

Atlas Todo is a self-hostable, end-to-end-encrypted to-do app. Your tasks, notes and attachments
are encrypted on your device, and the server you run stores and relays them without being able
to read them. The same app runs in the browser, on Android and on the Linux desktop, works fully
offline, merges edits per field when it reconnects, and lets you share encrypted projects with
other people on your server.

This repository is **the app**: one Flutter app for Android, the web and the Linux desktop
(`apps/flutter`), and the `atlas-todo` command line (`crates/`). The sync server, its Docker image
and NixOS module and the client core the app builds on are in the core repository,
[atlastodo/atlas](https://github.com/atlastodo/atlas).

> **Status: pre-1.0.** Only the latest release gets fixes, and the sync protocol still changes:
> keep clients and server on recent versions. The encryption has not been independently audited;
> [SECURITY.md](./SECURITY.md) says what it protects against and what it does not. Keep a JSON
> export of anything you cannot afford to lose.

Try it at [app.atlastodo.dev](https://app.atlastodo.dev) (a test server that may be reset), or
[self-host it](#self-hosting) with Docker. Website: [atlastodo.dev](https://atlastodo.dev). Questions
and ideas go to [Discussions](https://github.com/atlastodo/atlas-todo/discussions); see
[Getting help](#getting-help).

https://github.com/user-attachments/assets/64eb8e44-dfdd-4231-9dc5-579d463a158e

<p>
  <img src="docs/screenshots/task-detail.png" alt="The task detail: notes, subtasks, attachments and comments next to a properties panel with due date, priority, labels, repeat and reminders">
</p>

<p>
  <img src="docs/screenshots/board.png" alt="A project board with sections as columns and subtasks nested in a card" width="49%">
  <img src="docs/screenshots/list.png" alt="The same project as a list grouped by section" width="49%">
  <img src="docs/screenshots/upcoming.png" alt="Upcoming tasks grouped by day, with notes, labels and subtasks" width="49%">
  <img src="docs/screenshots/calendar.png" alt="The month calendar with tasks on their due dates and an agenda below" width="49%">
  <img src="docs/screenshots/habits.png" alt="Habits with streaks and a week of check-ins" width="49%">
  <img src="docs/screenshots/stats.png" alt="Stats: completed tasks per day, streak, focus time and habit check-ins" width="49%">
  <img src="docs/screenshots/dark-board.png" alt="The project board in dark mode" width="49%">
  <img src="docs/screenshots/dark-task-detail.png" alt="The task detail in dark mode" width="49%">
</p>

<p>
  <img src="docs/screenshots/phone-today.png" alt="The Today view on a phone" width="32%">
  <img src="docs/screenshots/phone-task-detail.png" alt="The task detail on a phone" width="32%">
  <img src="docs/screenshots/phone-habits-dark.png" alt="Habits on a phone in dark mode" width="32%">
</p>

## Why Atlas Todo

Hosted to-do apps can read your tasks, and self-hosted ones usually can too: the server is where
the data is decrypted, if it is encrypted at all. Atlas Todo puts the keys on your devices
instead, and still gives you sharing, offline use and live sync across them.

|                                      | Atlas Todo | Todoist, TickTick | Vikunja |
| ------------------------------------ | :--------: | :---------------: | :-----: |
| Run it on your own server            |    yes     |        no         |   yes   |
| Server cannot read your tasks (E2EE) |    yes     |        no         |   no    |
| Shared projects                      |    yes     |        yes        |   yes   |
| Open source                          | yes (AGPL) |        no         |   yes   |

Not there yet:

- No iOS, macOS or Windows build: the app runs on Android, in the browser and on Linux.
- No CalDAV: the server cannot read tasks, so it cannot serve them to calendar apps.
- Two devices editing the same note offline keep the later edit whole, not a merge of both.

## Features

- End-to-end encryption: Task titles, notes, project names, labels, comments, habits and
  attachments are encrypted on your device. See [SECURITY.md](./SECURITY.md).
- Offline-first sync: Every change is saved locally first and synced as a log of
  field-level edits. Concurrent edits merge per field. Other devices update live over a
  WebSocket.
- Sharing: Invite people on the same server to a project as editors or commenters. Owners
  can promote members. Assign tasks, comment and see an activity feed.
- Tasks: Projects, sections, labels, subtasks, priorities, start and due dates, a trash and
  an archive.
- Recurrence: Repeat rules that step by calendar day in your time zone.
- Reminders: Local notifications booked with the OS on Android (so they arrive with the app
  closed); on the Linux desktop and in a browser they fire while the app or tab is running.
- Views: Inbox, Today, Upcoming, list, board (kanban), calendar, saved filters and
  countdowns.
- Quick add: Type "tomorrow 5pm" or "friday" and the date is set for you. Keyboard
  shortcuts and a command palette on web and desktop.
- Habits: Scheduled habits with check-ins and streaks.
- Focus: A pomodoro timer that logs focus time against tasks, plus productivity stats.
- Attachments: Files and images on tasks, encrypted before upload.
- Import and export: Import a TickTick CSV export, or a Todoist project CSV or full backup zip.
  Back up and restore your data as JSON.
- Passkeys: Sign in and unlock with a passkey on the web and Android, with or without a
  password, when the server enables them.
- Admin panel: Manage accounts, close signups, create signup invites and review the audit log.
  The apps send no bug reports from 0.2 on; reports that 0.1 apps sent can still be read there.
- Languages: English, Danish, German, Spanish, French, Italian, Dutch, Polish and Brazilian
  Portuguese. Quick add understands dates, times and repeats typed in each of them.
- Platforms: Web (served by your server), Android, and a Linux desktop app.

## How it fits together

```mermaid
flowchart TB
  subgraph app["this repository"]
    flutter["apps/flutter<br/>the app: Android, web, Linux desktop"]
    def["app-definition.json<br/>todo's kinds, scopes and access"]
    cli["crates/atlas-todo-cli<br/>the atlas-todo CLI"]
  end
  subgraph core["atlastodo/atlas (core)"]
    clientcore["client core (Rust, and the atlas_client Dart package)<br/>local store, sync, E2EE"]
    server["atlas-server (Rust, Axum) + PostgreSQL"]
  end

  flutter --> clientcore
  cli --> clientcore
  def -.->|registered by| flutter
  def -.->|embedded in| cli
  clientcore <-->|"HTTPS + WebSocket<br/>(ciphertext ops)"| server
```

The app takes the core from a core release (pinned in `apps/flutter/pubspec.yaml` and
`Cargo.toml`). Core is a generic, app-agnostic sync backend: it stores and relays encrypted
entities and enforces what an app's definition declares. Todo's kinds, which of them scope to a
shared project, which fields stay plaintext and what a commenter may add are this repository's
[`app-definition.json`](./app-definition.json); its rules, models and screens are `apps/flutter`.
The core repository's
[architecture notes](https://github.com/atlastodo/atlas/blob/main/docs/architecture.md) cover
sync, the clock and the key hierarchy, and its
[sync protocol](https://github.com/atlastodo/atlas/blob/main/docs/sync-protocol.md) the wire format.

## Self-hosting

Each release publishes `ghcr.io/atlastodo/atlas-todo`, the sync server with this app's web build:

```sh
cp .env.example .env    # set POSTGRES_PASSWORD and JWT_SECRET
docker compose up -d
```

[docs/self-hosting.md](./docs/self-hosting.md) covers the image and NixOS; the server itself
(settings, reverse proxy, backups, upgrades) is in the core repository's
[self-hosting guide](https://github.com/atlastodo/atlas/blob/main/docs/self-hosting.md).

## Help test it on Android

Google Play only opens the app to the public after a closed test, so testers are welcome:

1. Join the [atlas-todo-testers](https://groups.google.com/g/atlas-todo-testers) Google Group with
   the Google account you use on your phone.
2. Opt in at [play.google.com/apps/testing/dev.sejder.atlastodo](https://play.google.com/apps/testing/dev.sejder.atlastodo)
   and install Atlas Todo from Google Play.
3. Report bugs in [Issues](https://github.com/atlastodo/atlas-todo/issues).

The test builds sign in to the test server at [app.atlastodo.dev](https://app.atlastodo.dev),
which may be reset; see the [privacy notice](https://atlastodo.dev/privacy.html).

## Getting the app

The web app signs in to the server that serves it. The Android and desktop apps ask for the
server's address on the sign-in screen: your own instance, or `https://app.atlastodo.dev` to try
the test server.

- Web: your server serves the web app at its root URL. There is nothing to configure. Each
  release here also carries it as `atlas-todo-web-X.Y.Z.tar.gz`, the static files the server
  image serves.
- Android: join the closed test on Google Play ([above](#help-test-it-on-android)), or download
  `atlas-todo-X.Y.Z.apk` from [GitHub Releases](https://github.com/atlastodo/atlas-todo/releases)
  and install it. [docs/android-permissions.md](./docs/android-permissions.md) lists the
  permissions it asks for, and why.
- Desktop (Linux): each release has `atlas-todo-X.Y.Z-linux-x86_64.tar.gz`; unpack it and run
  `atlas_todo`, or `./install-desktop-entry.sh` in it to add Atlas Todo to your launcher. It needs GTK 3 and, to keep the sign-in in the desktop keyring, a Secret Service
  (GNOME Keyring or KWallet). On NixOS, this repository's flake builds it from source
  (`packages.x86_64-linux.atlas-desktop`) and has the `programs.atlas-desktop` NixOS and Home
  Manager modules.
- Command line: each release has the `atlas-todo` CLI for Linux, macOS and Windows
  (`atlas-todo --help`). For scripts and other integrations, see the core repository's
  [integrations guide](https://github.com/atlastodo/atlas/blob/main/docs/integrations.md).

Upgrading from 0.1? See [docs/upgrading.md](./docs/upgrading.md).

## Getting help

- Questions and ideas: [Discussions](https://github.com/atlastodo/atlas-todo/discussions).
  Self-hosting help: the [core repository's Discussions](https://github.com/atlastodo/atlas/discussions).
- Bugs and concrete feature requests in the app: [Issues](https://github.com/atlastodo/atlas-todo/issues/new/choose);
  in the server: [core Issues](https://github.com/atlastodo/atlas/issues/new/choose).
- Vulnerabilities: privately, as [SECURITY.md](./SECURITY.md) describes, never in a public issue.
- Accessibility problems: [ACCESSIBILITY.md](./ACCESSIBILITY.md) has what is known and how to report.

Atlas Todo is a spare-time project with one maintainer. [SUPPORT.md](./.github/SUPPORT.md) says
what to expect, and the [roadmap](./ROADMAP.md) where
the project is heading.

## Development

The dev environment is [devenv](https://devenv.sh) (Nix). It provides Flutter, Rust and Node
(for the release scripts), and the Android SDK on request. The app talks to a server from the core
repository (run one there, or point the sign-in screen at any Atlas server).

```sh
devenv shell           # enter the environment
flutter:web            # the web app on :8082, against ATLAS_SERVER (default http://localhost:8080)
flutter:linux          # the desktop app
test:all               # the CLI (cargo nextest) and the Flutter app's tests
lint                   # rustfmt, clippy, the app's and site's format and analysis, licences
```

[CONTRIBUTING.md](./CONTRIBUTING.md) covers the setup (including one without Nix), the test
runners, commit style and what CI checks.

## Privacy

There is no telemetry, analytics or crash reporting SDK, and the apps check for no updates: they
talk to your server and nothing else. Fonts and sounds ship inside the app.

## Repository layout

```
apps/flutter          the app (Flutter): Android, web, Linux desktop; its specs in spec/
crates/               the atlas-todo CLI and the task rules it shares with the app
app-definition.json   todo's kinds, scopes and access, as core reads them
test-vectors/         cases the CLI and the app both check (quick add, recurrence, filters)
docker/               the server image: core's server with this app's web build
docs/                 development, releasing, self-hosting, upgrading, Android permissions, screenshots
nix/                  Nix packages (web-dist, atlas-desktop), the desktop modules
scripts/              release, packaging and licence tooling
site/                 The atlastodo.dev landing page, privacy notice and account deletion page (Dart)
```

## License

Copyright (C) 2026 The Atlas Todo contributors.

Atlas Todo is licensed under the [GNU Affero General Public License v3.0 only](./LICENSE).
If you run a modified version as a network service, the AGPL requires you to offer its source
to your users.

Contributions are welcome; see [CONTRIBUTING.md](./CONTRIBUTING.md) and the
[Code of Conduct](./CODE_OF_CONDUCT.md).
