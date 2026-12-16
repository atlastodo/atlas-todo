# Releasing Atlas Todo

A release is a `v*` tag; `.github/workflows/release.yml` builds and publishes everything from it.
Since 0.2 the app is the Flutter app in `apps/flutter`, for Android, the web and the Linux
desktop. Up to 0.1.x it was the React Native app and the Electron shell; their release guide is
in this repository's history (`apps/mobile/RELEASE.md`).

## What a release carries

| File                                    | Built by                                   | What it is                                                               |
| --------------------------------------- | ------------------------------------------ | ------------------------------------------------------------------------ |
| `atlas-todo-X.Y.Z.apk`, `.aab`          | `apps/flutter/tool/release.sh android`     | the Android app, signed with the upload key; the AAB also goes to Play   |
| `atlas-todo-X.Y.Z-linux-x86_64.tar.gz`  | `apps/flutter/tool/release.sh linux`       | the Linux desktop app: run `atlas-todo-X.Y.Z/atlas_todo`                 |
| `atlas-todo-web-X.Y.Z.tar.gz` (+ `.sha256`) | `apps/flutter/tool/release.sh web`     | the web app, a server's static dir (`STATIC_DIR`)                        |
| `atlas-todo-X.Y.Z-<target>`             | the `cli` job                              | the `atlas-todo` CLI, one static binary per platform                     |
| `THIRD_PARTY_NOTICES.txt`               | `scripts/third-party-licenses.mjs --rust`  | the licences of the Dart packages and the CLI's crates                   |
| `ghcr.io/atlastodo/atlas-todo:X.Y.Z`    | `docker/Dockerfile`                        | the pinned core server image plus the web app                            |

Every file comes with a build provenance attestation (`gh attestation verify <file> --repo
atlastodo/atlas-todo`) and a line in `SHA256SUMS.txt`.

Each build takes the client core from the core release the app pins (`ref:` of `atlas_client` in
`apps/flutter/pubspec.yaml`): `tool/build_core.sh` downloads that release's
`atlas-core-X.Y.Z-<target>.tar.gz` and checks it against its `SHA256SUMS.txt`. Locally,
`release <android|linux|web> [OUT_DIR]` in `devenv shell` builds the same files into `dist/`.

## Versioning

`version:bump <x.y.z|x.y.z-rc.N|patch|minor|major>` sets the version everywhere at once: the CLI's
`Cargo.toml` and its crates in `Cargo.lock`, and `apps/flutter/pubspec.yaml` as
`version: X.Y.Z+CODE`, the Android versionName and versionCode. The code is derived from the
version (`scripts/version-code.mjs`: `major*1000000 + minor*10000 + patch*100 + slot`, slot `N` for
`-rc.N` and 99 for stable), so it always rises; the Prepare job re-derives it and fails on a
mismatch. It also regenerates `RELEASE_NOTES.md`, which becomes the release's notes.

## Cutting a release

- A pre-release, on `dev`: `version:bump X.Y.Z-rc.N`, commit `chore(release): vX.Y.Z-rc.N`, tag
  `vX.Y.Z-rc.N`, push `dev` and the tag. It is a GitHub prerelease (never "latest"), the Docker tag
  `X.Y.Z-rc.N` only, and its AAB goes to the Play **internal** track.
- A stable release:
  1. Pin a stable core release (`deps:update`). The Prepare job refuses a stable tag whose core
     pins (`Cargo.toml`, `pubspec.yaml`, the Dockerfile, `nix/core.json`) name a prerelease.
  2. On `dev`, `version:bump X.Y.Z`. For a new minor version (X.Y.0), start the generated section
     of `RELEASE_NOTES.md` with an `### Upgrading from X.(Y-1)` part copied from
     [upgrading.md](./upgrading.md); it also opens Play's "What's new".
  3. Commit `chore(release): vX.Y.Z`, open a PR `dev` → `main` and merge it; tag the merge commit
     `vX.Y.Z` and push the tag; fast-forward `dev` to `main`.

  Its AAB goes to `PLAY_STORE_TRACK` and to internal; the image also gets `X.Y` and `latest`.

## Secrets and variables

Under Settings → Secrets and variables → Actions (the secrets may live in the `release`
environment, which only `v*` tags may use). The Prepare job fails before anything is published
unless all four keystore secrets are set: a release is never debug-signed.

| Secret                             | Required | What it is                                                              |
| ---------------------------------- | -------- | ----------------------------------------------------------------------- |
| `ANDROID_KEYSTORE_BASE64`          | yes      | the upload keystore (JKS or PKCS12), base64: `base64 -w0 upload.jks`    |
| `ANDROID_KEYSTORE_PASSWORD`        | yes      | the keystore password                                                   |
| `ANDROID_KEY_ALIAS`                | yes      | the key alias                                                           |
| `ANDROID_KEY_PASSWORD`             | yes      | the key password                                                        |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` | no       | a Play service-account JSON key; when unset, the Play upload is skipped |

| Variable                      | Default                | What it does                                                         |
| ----------------------------- | ---------------------- | -------------------------------------------------------------------- |
| `ATLAS_APP_ID`                | `dev.sejder.atlastodo` | the Android application id (`android/app/build.gradle.kts`)          |
| `PLAY_STORE_TRACK`            | `internal`             | the Play track a stable release's AAB goes to, besides internal      |
| `PLAY_STORE_PRERELEASE_TRACK` | `internal`             | the Play track a pre-release's AAB goes to                           |

Only the release signed with the upload key (`ANDROID_KEYSTORE` set, as in `release.yml`) carries
the official id. Every other Android build (`flutter run`, `release android` without the keystore)
is **Atlas Todo Dev**, id `<app id>.dev` (`dev.sejder.atlastodo.dev`), so it installs beside the
official app. Passkeys need the server's `assetlinks.json` to name that package and the debug
key's fingerprint, so on the official server the dev app signs in with a password.

`scripts/upload-play-store.mjs` does the Play upload (plain Node, the Play Developer API with the
service account): one upload per versionCode, put on each track in one edit.

## Releasing from a fork

Set `ATLAS_APP_ID` to your own application id and your own keystore secrets; leave
`GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` unset unless you publish to Play under that id. The image goes
to `ghcr.io/<your account>/<repo>` without any setting.
