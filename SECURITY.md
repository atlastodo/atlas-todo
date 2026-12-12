# Security policy

## Reporting a vulnerability

Please report vulnerabilities privately, not in a public issue or pull request.

- In the app (Android, web, Linux desktop, the local store, the key storage on a device):
  [open a private advisory here](https://github.com/atlastodo/atlas-todo/security/advisories/new).
- In the server, the container image or the core client packages (the encryption, the sync
  client):
  [open a private advisory in the core repository](https://github.com/atlastodo/atlas/security/advisories/new).

Not sure which? Use either: the same maintainer reads both and moves the report where it belongs.

Include a description, the affected version or commit, and steps or a proof of concept. Once a fix
is released, you are credited in the release notes and the advisory if you want to be.

### What happens next

Atlas Todo has one maintainer, who reads every report.

- **Within 7 days:** an acknowledgement in the advisory.
- **Within 14 days:** an assessment: whether it is a vulnerability, how severe (CVSS), and a plan.
- **The fix** ships in a patch release (a new APK, desktop tarball and web build here, or a new
  server image in the core repository). The advisory is then published on GitHub, with a CVE
  requested through GitHub when it applies, and linked from the release notes.
- **Disclosure:** please keep the details private until the fix is released, or for 90 days from
  your report, whichever comes first. If a fix needs longer, we agree on a date in the advisory.

## Supported versions

Atlas Todo is pre-1.0. Only the latest release gets security fixes. Please check that the
problem exists in the latest release (or on `main`) before you report it.

The design and the code have not had an independent security audit.

## Verifying a release

Release files (APK, AAB, Linux tarball, web app tarball, CLI archives) carry GitHub build provenance
attestations, which show they were built by this repository's release workflow from the tagged
commit:

```sh
gh attestation verify atlas-todo-X.Y.Z.apk --repo atlastodo/atlas-todo
```

Each release also lists `SHA256SUMS.txt`. Releases up to 0.1.11-rc.5 were made in the core repository (then named
`atlastodo/atlas-todo`, now `atlastodo/atlas`); verify those with `--repo atlastodo/atlas`.
Releases before 0.1.10 have no attestations. The combined Docker image (`ghcr.io/atlastodo/atlas-todo`)
is verified against this repository (`atlastodo/atlas-todo`), while the core server image
(`ghcr.io/atlastodo/atlas`) is verified against the core repository, as its SECURITY.md shows.

## Scope

- The app: `apps/flutter` (Android, the web app and the Linux desktop app), its local store, its
  key storage and how it uses the core (its Dart packages and the Rust client core it loads).
- The release artifacts built here.

The threat model (what the server can and cannot see, the plaintext fields, the recovery phrase,
key distribution, API tokens, the account root key and passkeys) is shared by every Atlas client
and lives in the core repository's
[SECURITY.md](https://github.com/atlastodo/atlas/blob/main/SECURITY.md), with how the cryptography
works in its [architecture notes](https://github.com/atlastodo/atlas/blob/main/docs/architecture.md#end-to-end-encryption).

## Known limitations of the apps

- The web app is served by the server. Whoever controls the server controls the code the browser
  runs and could steal keys from web users. The Android and desktop apps bundle their own code.
- The app does not encrypt data on your devices. It keeps synced data unencrypted in its local
  storage and relies on the app sandbox and device encryption. Signing out forgets the session
  and the keys, and by default clears the account's data from the device; unticking "Remove this
  account's data from this device" keeps it, with its sync state, no longer syncing (the app's
  spec, SY-A-4, SY-A-4b). Deleting the account deletes it too. (0.1 deleted the local database on sign-out.) The Android app opts out
  of Android backup, so nothing it stores is copied to a cloud or adb backup.
- The signed-in session, the opened account keys included, is kept in the Android Keystore, the
  Linux desktop's keyring (Secret Service), or in the browser sealed under a WebCrypto key the
  page cannot export (the app's spec, SY-A-17). On a Linux desktop without a keyring it falls back
  to a file only your user can read, and in a browser without IndexedDB or WebCrypto (some private
  windows) it is held only while the page is open. In the browser, code running in the page (an
  XSS bug, or a hostile server, above) can still use the keys while it is open.
- A copied recovery phrase or API token is marked sensitive on Android, so the system's preview
  and keyboards that honour the flag keep it out of view and history, and the app clears it from
  the clipboard after a minute unless something else was copied since. A clipboard manager may
  still keep a copy. Writing the phrase down is safer.
- A member's role in a shared project is enforced by the server, not only by the app: a commenter
  can add comments and nothing else, and the server refuses any other change from them (SH-8b).
  The server cannot read what a comment says, only that it is one.
- The app never checks for updates itself: the Play Store, your package manager or a new release
  download updates it.

Up to 0.1.x the apps were React Native (Android, iOS, web) and Electron (desktop); their
limitations are in this file's history.
