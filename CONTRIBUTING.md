# Contributing to Atlas Todo

Thanks for your interest. This repository is the Atlas Todo app: one Flutter app for Android, the
web and the Linux desktop (`apps/flutter`), todo's app definition (`app-definition.json`) and the
`atlas-todo` CLI (`crates/`). The sync server, the client core and their docs are in the core
repository, [atlastodo/atlas](https://github.com/atlastodo/atlas), which has its own contributing
guide. For a map of how the pieces fit, start with its
[architecture notes](https://github.com/atlastodo/atlas/blob/main/docs/architecture.md).

**Open pull requests against the `dev` branch**, not `main` (GitHub's default): `main` only
receives releases. See [Branches and releases](#branches-and-releases).

For anything larger than a small fix, open an issue first so we can agree on the approach before
you write code; a draft pull request early on is welcome too. A feature PR without an agreed
issue may be closed with a pointer here. Questions and ideas that are not bugs go to
[Discussions](https://github.com/atlastodo/atlas-todo/discussions). Everyone taking part follows
the [Code of Conduct](./CODE_OF_CONDUCT.md).

The project has one maintainer, who decides what is merged. Issues and pull requests are triaged
about once a week; if your pull request has had no response after 7 days, comment on it to ping.
[.github/SUPPORT.md](./.github/SUPPORT.md) has the rest of what to expect.

## Scope

The [roadmap](./ROADMAP.md) says where the project is
going. Some things are out of scope for good, so please don't start on them without asking:

- Anything that needs the server to read task content (server-side search, a server CalDAV
  endpoint): see the core repository's
  [decisions 0002 and 0003](https://github.com/atlastodo/atlas/tree/main/docs/decisions).
- A separate native UI for one platform: one Flutter app serves every platform.
- Telemetry or analytics of any kind.

Core is a generic sync backend, so most of what makes this a to-do app lives here: a new kind of
entity, which fields stay plaintext, what a commenter may add are entries in `app-definition.json`,
not core changes. A change that needs the client core, the protocol or the server to change too
starts in the core repository; the app picks it up with the next core release (see
[Core pin](#core-pin)).

## Specs first

The app is spec-driven. [`apps/flutter/spec/`](./apps/flutter/spec/README.md) has one file per area
(tasks, sync, navigation, …) with numbered requirements (`N-8`, `SH-8b`) and a checklist of what
tests cover. A change starts there: write or update the requirement, then the code and a test
that cites its id. When the code and a spec disagree, the spec wins; if the spec looks wrong, say
so in the issue or pull request.

## Good first contributions

- Issues labelled [`good first issue`](https://github.com/atlastodo/atlas-todo/labels/good%20first%20issue)
  are small and self-contained; [`help wanted`](https://github.com/atlastodo/atlas-todo/labels/help%20wanted)
  ones are bigger.
- Translations: the catalogs are `apps/flutter/assets/locales/`; see
  [Adding or changing UI text](#adding-or-changing-ui-text).
- Not code: testing a pre-release (the Android closed test, an `-rc` APK or Linux tarball),
  reproducing someone else's bug report, or answering a question in Discussions all help.
- Accessibility: [ACCESSIBILITY.md](./ACCESSIBILITY.md) lists the known gaps.

## Development environment

The environment is defined with [devenv](https://devenv.sh) (Nix). It pins Flutter, Rust and Node
(for the release scripts), and the Android SDK when you turn it on.

```sh
git clone https://github.com/<you>/atlas-todo.git
cd atlas-todo
git remote add upstream https://github.com/atlastodo/atlas-todo.git
git fetch upstream
git switch -c my-change upstream/dev   # branch from dev: PRs target it
devenv shell           # enter the environment
flutter:web            # the web app on :8082
```

The app works without an account. To try sync it needs an Atlas server: `flutter:web`,
`flutter:linux` and `flutter:android` suggest `ATLAS_SERVER` at sign-in, `http://localhost:8080`
by default. Run a server from the core repository there (its `devenv up`, then `dev`, or its
Docker image), or export `ATLAS_SERVER` with another server. The sign-in screen also has a
_Server_ field. `flutter:android` suggests `http://10.0.2.2:8080`, this machine as the emulator
reaches it.

The first build fetches the client core's binaries for the pinned core release
(`flutter:core`); with a core checkout next to this one, `flutter:core --from-source` builds them
from it instead.

### Without Nix

devenv is the supported setup, but nothing requires it. You need the Flutter and Rust versions
`devenv.nix` names (Flutter's is also in `.github/workflows/ci.yml`), plus clang, cmake, ninja,
GTK 3 and libsecret for the Linux desktop build.

```sh
cd apps/flutter
bash tool/build_core.sh linux     # or web, android: the client core for that platform
flutter run -d chrome --dart-define=ATLAS_SERVER=http://localhost:8080
```

The devenv scripts are short shell in `devenv.nix`. Without devenv, `test:all` and `lint` are:

```sh
# test:all
cargo nextest run --workspace
(cd apps/flutter && flutter test)

# lint
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --no-deps -- -D warnings
(cd apps/flutter && dart format --output=none --set-exit-if-changed lib test tool)
(cd apps/flutter && flutter analyze --fatal-infos)
(cd site && dart format --output=none --set-exit-if-changed lib bin test && dart analyze --fatal-infos && dart run test/site_test.dart)
node scripts/third-party-licenses.mjs --check
node scripts/check-devenv-lock.mjs
```

If you change Dart dependencies without Nix, `nix/pubspec.lock.json` can't be regenerated
(`scripts/nix-locks.sh`). Say so in the pull request and the maintainer will regenerate it.

### Android SDK (optional)

The Android SDK is several GB, so it is off by default. To turn it on for your machine, create a
`devenv.local.nix` in the repository root (it is gitignored):

```nix
{ android.enable = true; }
```

Then leave and re-enter `devenv shell`. The scripts that need the SDK tell you this when it is
off.

## Scripts

All of these run inside `devenv shell` (without it, see [Without Nix](#without-nix)).

| Script                              | What it does                                                         |
| ----------------------------------- | -------------------------------------------------------------------- |
| `flutter:web`                       | the web app on :8082 against `ATLAS_SERVER`                          |
| `flutter:linux`                     | the desktop app                                                      |
| `flutter:android`                   | the app on a device or emulator (needs the SDK)                      |
| `emulator:create`, `emulator:start` | an Android emulator (needs the SDK)                                  |
| `flutter:core`                      | the client core's binaries, from the pinned release or a checkout    |
| `flutter:test`                      | the Flutter app's tests                                              |
| `test:all`                          | every test suite (see below)                                         |
| `lint`                              | rustfmt, clippy, the app's and site's format and analysis, licences  |
| `fmt`                               | rustfmt and dart format                                              |
| `release <android\|linux\|web>`     | build a release asset into `dist/`, as the release workflow does     |
| `docker:build`                      | the server image (`atlas-todo:local`) with this checkout's web build |
| `deps:update`                       | refresh what Dependabot can't (locks, the core pin, Nix hashes)      |
| `version:bump`                      | release helper, maintainers only                                     |

The full-suite script is `test:all`, not `test`: a script named `test` collides with the shell
builtin.

## Tests

`test:all` runs, stopping at the first failure:

1. `cargo nextest run --workspace`: the CLI and its rules
2. `flutter test` in `apps/flutter`

To run one test: `cd apps/flutter && flutter test test/foo_test.dart`, or
`cargo nextest run -p atlas-todo-rules`.

The Flutter tests live in `apps/flutter/test/` and cite the spec requirement they cover. A rule the
CLI and the app share (quick add, recurrence, filters) is tested through a fixture in
`test-vectors/` that both read. The tests that talk to a real server (`sync_server_test`,
`sharing_test`, …) are skipped unless a server answers at `ATLAS_TEST_SERVER` (default
`http://127.0.0.1:8787`), such as a core checkout's `dev` server.

A test guards intended behaviour: assert what a person sees or what lands in the store, not a
widget's internals. [AGENTS.md](./AGENTS.md) has the full list of what makes a test worth keeping.

## Core pin

The app depends on one core release: the `atlas_client` Dart package by git tag in
`apps/flutter/pubspec.yaml`, the client core's binaries from that release, `atlas-client` and
`atlas-core` by the same tag in `Cargo.toml`, and the server image the Docker build starts from.
`deps:update` (run weekly by `deps-refresh.yml`) moves them together to the newest core release,
and CI tests the result on the pull request. [docs/development.md](./docs/development.md) has the
details, including working against a local core checkout.

## Adding or changing UI text

The app shows text through `tr('English text')` (`apps/flutter/lib/core/strings.dart`): English is
the key and the fallback. The translations are in `apps/flutter/assets/locales/`: `<lang>.json`
holds the catalogs carried over from 0.1, and `extra/<lang>.json` the app's own strings, keyed by
their English text. The languages are Danish, German, Spanish, French, Italian, Dutch, Polish and
Brazilian Portuguese (`pt`).

1. Write the string in English with `tr(...)`, with `{{name}}` for a placeholder.
2. Add its translation to every `extra/<lang>.json`. If you can't write a language, add the
   English text there and say so in the PR.
3. Run `cd apps/flutter && flutter test test/i18n_test.dart`: every string the app shows needs a
   translation in every language, with the same placeholders.

A new language also needs an entry in `strings.dart` and a quick-add vocabulary in
`apps/flutter/assets/quick_add_lexicons.json`, which the CLI reads too (its copy is
`crates/atlas-todo-rules/src/rules/quick_add_lexicons.json`: keep the two identical), with cases
in `test-vectors/quick_add_vectors.json`.

## Commits and pull requests

- Commit messages and PR titles follow [Conventional Commits](https://www.conventionalcommits.org):
  `feat:`, `fix(sync):`, `refactor(ui):`, `docs:`, … Release notes are generated from the
  commit log, so write the subject for users. The notes of each release also thank its
  contributors by name.
- Keep a PR to one change. Explain what and why, and how you tested it (platforms, screenshots
  for UI changes). The PR template has a short checklist.
- Run `lint` and `test:all` before you open the PR. CI runs the same checks.
- Add the requirement to the spec and a test that cites it for new behaviour.
- Don't edit a version number. Versions move in lockstep across all manifests and only change
  in release commits.
- Don't commit secrets, keystores, `.env` files, build output (`dist/`, `apps/flutter/build/`)
  or a `pubspec.lock` resolved through a local `pubspec_overrides.yaml`.
- Security problems go through [SECURITY.md](./SECURITY.md), not a public issue or PR.

### Branches and releases

Work lands on the long-lived `dev` branch; open pull requests against `dev`. `main` holds stable
releases only. As a contributor that is all you need: target `dev` and follow Conventional
Commits; the rest of this section is what the maintainer does. The maintainer tags pre-releases
(`v0.2.1-rc.1`) on `dev`, and when one is good, merges `dev` into `main` through a pull request
(`main` takes no direct pushes) and tags the stable `v0.2.1`. Pre-releases go to GitHub as
prereleases and to the Play internal track. Details in [docs/releasing.md](./docs/releasing.md).

### What CI runs

GitHub Actions (`.github/workflows/ci.yml`) runs on every pull request and on pushes to `dev` and
`main`, for the jobs whose files changed; a tag runs the full suite. Pull requests from forks need
no secrets, so they get the same checks:

| Check           | What it runs                                                                    |
| --------------- | ------------------------------------------------------------------------------- |
| Lint            | devenv.lock's nixpkgs matches the flake's                                       |
| Test (Flutter)  | dart format, flutter analyze, the licence check and `flutter test`              |
| Lint (Rust)     | rustfmt and clippy                                                              |
| Test (Rust)     | `cargo nextest run --workspace`                                                 |
| Docker image    | builds the server image and checks it serves the web build and the API          |
| Nix build       | the flake's web, desktop and site packages; `nix/` locks match `pubspec.lock`   |
| Audit (Rust)    | `cargo deny check` over `deny.toml` (allowed to fail)                           |

The audit is informational, so a red audit check on a pull request does not block it.

## Bug reports from the app

The app's _Report a problem_ screen sends a report to the server it is connected to. It shows up
in that server's admin panel, not in this repository. To report a bug in Atlas Todo itself, open
a GitHub issue.

## License

By contributing you agree that your contributions are licensed under the repository's
[AGPL-3.0-only](./LICENSE) license.
