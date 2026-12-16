# AGENTS.md

How to work in this repository. What it holds and how its builds, CI and releases run is in
`docs/development.md`: read it before touching pins, the flake, CI or a release.

## Working with the user (standing instruction)

- Before planning work on a bug, ask questions until the bug is properly understood (symptoms, reproduction, expected vs actual).
- Also ask questions about the proposed solution before implementing — don't assume intent.
- Never mention Claude, Claude Code or any other AI in commits, pull requests, tags or release notes: no `Co-Authored-By` trailers, session links or "Generated with" footers.

## Spec-driven development (standing instruction)

- This project is **spec-driven**: the specs in `apps/flutter/spec/` (one file per area: `tasks.md`, `sync.md`, `navigation.md`, …; `README.md` is the index, `MISSING.md` what is not built yet) are the source of truth for what the app does. Focus on writing the specs, and always adapt the code to them.
- Every change starts in the spec: write or update the requirement (with its id, e.g. `N-8`) first, then change the code and its tests to match. A behaviour that is not in a spec is not done until it is.
- When code and spec disagree, the spec wins: fix the code. If the spec itself looks wrong, raise it with the user and change the spec first, never the code alone.
- Tests trace to the spec: a requirement's tests name or cite its id, and a spec's checklist only ticks what a test covers.

## Working rules

- The app is `apps/flutter` (Android, web, Linux desktop); the `atlas-todo` CLI is `crates/`. Server,
  protocol and crypto changes start in the core repository, `atlastodo/atlas`; todo's own kinds,
  rules and strings live here, never in core.
- Run everything through the devenv scripts in `devenv.nix` (`devenv shell -- <script>`):
  `flutter:test`, `test:all`, `lint`, `fmt`, `release <android|linux|web>`, `version:bump`,
  `deps:update`.
- No deprecated Flutter API: use the replacement (`package:material_ui/material_ui.dart`, not
  `package:flutter/material.dart`). `flutter analyze --fatal-infos` must stay clean, with no ignores.
- Never commit a `pubspec.lock` resolved through a local `pubspec_overrides.yaml`.
- Never hand-edit a version: `version:bump` sets them all.
- Commits follow Conventional Commits; a fix for an issue carries `Fixes #N` in the commit body.
  Work lands on `dev` (PRs target `dev`); `main` is stable-only, reached by a PR from `dev`.
  Merge and release only when asked.

## Verification

- Before calling a change done: `lint` and `test:all` (or the runner for the part you touched:
  `cd apps/flutter && flutter test test/foo_test.dart`, `cargo nextest run -p atlas-todo-rules`).
- A change to something a platform build compiles is worth that build (`release web|linux|android`).
- Check UI changes in the running app, not only in tests; on the Linux desktop the user confirms
  before a fix is pushed.

## Writing tests

A test guards intended behavior: it changes only when that behavior changes and fails only when it regresses. Don't add a test that depends on:

- **The past:** asserting that removed code, routes, fields or files stay gone. Bringing them back would be a decision, not a regression. The exception is a removal whose return would open an auth, data-exposure or E2EE hole (an unauthenticated or plaintext route, a token reaching an account-critical route, a field leaving unencrypted): keep those as security guards.
- **Nothing:** something no change to the code can break: that the framework renders or fires events, that a mock returns what it was told to (above all a mock of the unit under test), or what the type system already guarantees.
- **The implementation:** an expected value computed with the code's own logic (write the literal instead), private state, internal call order, or which helper ran.
- **UI internals** (`apps/flutter`): a widget's constructor arguments, its `State`, or a golden of the tree. Assert what the user sees (text, enabled/disabled, what's on screen after an action) or what gets written to the store.

Before adding a test, check that no existing test already guards the same behavior on the same path; extend that one instead. Don't add production code that exists only for a test (test-only exports, `_forTests` hooks, reset functions); test through the public API. A rule shared by `atlas-todo-rules` and the Flutter app is tested through a `test-vectors/` fixture both sides read, not with parallel hand-written cases.
