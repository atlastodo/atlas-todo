# Account and sync

Accounts and sync go through Atlas core's Dart client (`package:atlas_client`, pinned to a core tag
in `pubspec.yaml`) to an atlas-server (atlastodo/atlas, sync protocol 7). End-to-end encrypted: the
server stores sealed values it cannot read. A core checkout runs a local server (its `devenv up`,
then `dev`, on :8080; the emulator reaches it at http://10.0.2.2:8080).

Core is a generic sync backend: the crypto, wire format, conflict rule and policy engine in SY-E,
SY-C, SY-P and SY-Q are its, held by its client's tests against the core repo's test vectors
(`dart/atlas_client/test`), so bytes match the Rust client exactly. They are listed here because
the app relies on them. What the app itself owns is its app definition (`app-definition.json`:
kinds, scopes, which fields stay plaintext, access classes) and everything a person sees.

## Crypto (SY-E)

- **SY-E-1** JSON that is hashed or authenticated (field tags, associated data, sealed plaintexts) is
  written exactly as JavaScript's `JSON.stringify` writes it (core's `js_json.dart`).
- **SY-E-2** Field values are sealed in v3 envelopes: AES-256-GCM over `[kind, field, value]`, padded
  (ISO 7816-4, 64-byte minimum, powers of two to 1 KiB, then whole KiB), bound by associated data to
  envelope version, wire kind, entity id, wire field, key scope and key id. v2 and v1 envelopes open
  for reading.
- **SY-E-3** A sealed field travels under an opaque tag: the first 16 bytes of
  HMAC-SHA256(HKDF(key, "atlas-field-tag-v1"), `["atlas-field-tag",1,id,kind,field]`), as hex.
- **SY-E-4** Passwords: KDF v2 Argon2id (64 MiB, 3 passes, 1 lane, NFC-normalised password); HKDF
  splits the master key into the auth hash sent to the server and the MEK, which never leaves the
  device. Parameters a server names outside the known bounds are refused, and so is the old v1
  (PBKDF2-SHA256) or no KDF at all: a server naming one could otherwise get a hash far cheaper to
  brute-force. Signing in, checking or changing the password then fails with "This account uses
  an older password scheme. Sign in once with Atlas Todo 0.1 to update it, then try again."
- **SY-E-5** Recovery phrase: 24 BIP-39 words; PBKDF2-SHA512 seed, HKDF into the recovery wrapping
  key and an X25519 keypair.
- **SY-E-6** Root key: a random key wrapped per unlock slot (`password`, `recovery`,
  `passkey:<id>`), each wrap bound to the account id and slot; the todo app key (the DEK) and the
  X25519 identity under it.
- **SY-E-7** Project keys (wrapped under the DEK, bound to the project), sealed boxes (X25519 +
  HKDF "atlas-seal-v1"), Ed25519 delivery signatures and safety numbers, as the vectors say.

Checklist: ✅ SY-E-1…7 (core: `atlas_client`'s `crypto_test`, every envelope, identity, KDF, recovery and root key vector)

## Clock and merge (SY-C)

- **SY-C-1** Every op carries a hybrid logical clock stamp, ordered by (wall ms, counter, device id).
  The clock never goes backwards, moves past every remote stamp it sees, and carries a counter past
  65535 into the next millisecond.
- **SY-C-2** Merge is per field, last writer wins: each field keeps the value with the greatest
  stamp. A delete hides the fields written before it; a field written after it brings the entity
  back. Applying the same ops in any order, any number of times, gives the same state.

Checklist: ✅ SY-C-1…2 (core: `atlas_client`'s `hlc_test`, the conflict vectors)

## Policy (SY-P)

- **SY-P-1** What travels how comes from Atlas Todo's app definition (`app-definition.json`), which
  the server and core's policy engine share: the wire kind of each kind (`todo.project` for
  projects, `todo.sealed` for the rest), which fields keep their names, which stay plaintext.
- **SY-P-2** The scope of an entity (which key encrypts it) follows Atlas Todo's app definition: a
  project is its own scope; a task or section is its project's; a comment, attachment or activity
  entry is its task's; everything else is personal. A link to something not seen yet makes the
  scope unknown.
- **SY-P-3** API token policies are the strictest of the apps they name.

Checklist: ✅ SY-P-1…3 (core: `atlas_client`'s `policy_test`, the field policy and scope rule vectors; here `app_definition_test`: the definition the app registers is `app-definition.json`)

## Wire (SY-W)

- **SY-W-1** An op goes out as `{id, entity: <wire kind>, entity_id, scope, ts, op, field, value}`:
  the field its tag (or name when public), the value sealed (unless plaintext), `scope` the project
  whose key sealed it or null for the account's own key.
- **SY-W-2** An incoming value opens only with a held key of the scope it claims, at the place it
  claims, naming a kind of its wire kind, under the tag of the field it names. Anything else is
  dropped; a value no held key opens is kept aside (a shared project's key may come later).
- **SY-W-3** An entry naming a writer (`actor_field`) must name the account that pushed it.
- **SY-W-4** A delete names no real kind: it takes the kind of the entity this device or the same
  page knows by its id.

Checklist: ✅ SY-W-1…4 (`sync_server_test`, `sync_engine_test`)

## Account (SY-A)

- **SY-A-1** Sign up: email, password, optional name. The device makes the salt, the keys, the
  recovery phrase and the root key, and sends only the auth hash and wrapped keys. The recovery
  phrase is shown once, to write down.
- **SY-A-1b** Sign-up also has an optional **Invite code** ("Only needed when signup is closed"),
  sent with a password or a passkey sign-up: a server with sign-up closed admits one account per
  code. On the web an admin's invite link (`/signup?invite=<code>`) opens Settings → Account in
  sign-up with the code filled in. The server's refusals read in words: "This server does not
  allow new sign-ups.", "That invite is no longer valid.", "This account has been disabled.",
  "This account has been deleted."
- **SY-A-2** Sign in: the server's salt and KDF derive the auth hash and MEK; the keys open through the
  root key's password slot, else the legacy MEK wraps. A wrong password fails without a hint.
- **SY-A-3** Requests carry `x-atlas-sync-protocol: 7`; a 426 means the app is too old. An expired
  access token is rotated once with the refresh token; a refused refresh ends the session.
- **SY-A-4** The session (tokens and opened keys) persists on the device, so the app opens unlocked.
  Signing out ends it on the server and forgets the keys. The sign-out dialog
  has "Remove this account's data from this device", on by default: then the tasks, projects,
  habits and the rest are cleared from this device once syncing has stopped, so nothing is deleted
  on the server or on other devices. Everything of the account goes: tasks, projects, sections,
  labels, filters, habits and check-ins, focus sessions, comments, activity, reminders, attachments
  and their cached files, the member list, favourites and the trash. Settings stay. Undo cannot
  bring any of it back (the history is emptied). Off, the data stays on the device and stops
  syncing. Delete account (SY-A-12) removes the same. A sync round still under way when a session
  ends, however it ends, stops there: it neither reads this device's data any more (a cleared store
  would look like everything deleted) nor writes the data or the sync state, which may be another
  session's by then. Tests: `account_ui_test`, `account_security_test`.
  - Changes not yet on the server (the queue, and edits since the last round) change what it says:
    "n changes on this device have not reached the server yet." With removal on, they are lost:
    the dialog says so, no longer says the tasks stay in the account, and the button reads **Sign
    out anyway**. With removal off, they stay on this device only, and it says that. Test:
    `account_ui_test`.
  - **SY-A-4b** Off, the sync state (the queue and what was last synced) is kept with the data, so
    signing back in to the same account goes on from it: no "Bring your local data?" (SY-S-9), the
    changes made meanwhile go up as they were made, and nothing newer from other devices is
    overwritten or anything deleted there brought back. Another account's sign-in starts afresh
    (SY-S-9 asks). With removal on, the sync state goes with the data. A session the server ends
    (its refresh refused: signed out from another device, or expired) is a sign-out with removal
    off, and the app says so until the next sign-in: "You were signed out" with "Sign in again to
    keep syncing. Your changes on this device are kept." and a **Sign in** button. When it happens
    while the app is open, it also opens **Sign in again** at once: a bottom sheet on phones and a
    dialog on wider screens, showing the sign-in form embedded directly (no nested card border or
    duplicate "Sign in" heading/subtitle) with the account's email and server filled in (the email
    is remembered with the kept state). Signing in there goes on from the kept state (no merge
    question) and closes it, and only it: the view under it stays; closing it leaves the banner. Test: `account_security_test`,
    `account_ui_test`.
- **SY-A-5** The server is configurable (Settings → Account): a self-hosted server's URL.
- **SY-A-6** Forgot password: the recovery phrase opens the account's recovery-wrapped keys, answers
  the server's challenge, and re-wraps the keys under a new password; the root key comes back from
  the recovery slot only if it opens to the very DEK the phrase recovered. A phrase that opens
  nothing is refused before anything is sent.
- **SY-A-7** Change password (signed in): the current password proves itself, the keys and the root
  key's password slot are re-wrapped under the new one with the current KDF. The keys never change,
  so other devices keep syncing once they sign in again.
- **SY-A-8** On the web, Argon2id runs in the Rust client core WASM (`web/core_loader.js`, loaded
  by `index.html`): under a second instead of ~30 s. Checked in a browser with a
  `--dart-define=ATLAS_SELFTEST=argon2` build against the core's 64 MiB vector.

- **SY-A-9** Sign-in brings an older account up to date, best effort (it works as it is meanwhile;
  the next sign-in retries): one from before root keys gets a root under the password with
  the DEK as the todo app key, sealed to the recovery X-Wing key too where the server takes the seal
  (atlas-server 0.1.22 caps wraps at 1 KiB and refuses it; the recovery slot then waits for the
  phrase). Another device migrating first wins.
- **SY-A-10** Settings → Account → Devices & sessions lists every signed-in device (this one
  marked, first), with Rename, Sign out for each other device, and a Sign out other devices row
  whose button reads **Sign out others** (distinct from **Sign out**, and confirmed). It loads as
  soon as an account signs in while on Settings → Account and clears on sign-out. Test:
  `account_ui_test`, `account_security_test`.
- **SY-A-10b** Each install is one device. A sign-in (password, passkey, sign-up, recovery) sends a
  name for the device and the install's key: a random value made once and kept across sign-outs
  (on the web, per site). Signing in again from the same install replaces its earlier session
  (core's install key), so signing out and in never adds a device. The name is what the device
  calls itself: the phone's model ("Pixel 11 Pro"), the computer's host name ("ideapad"), or the
  browser and system ("Firefox on Linux"). Test: `account_ui_test`.
- **SY-A-11** Recovery phrase → Create new recovery phrase (the password proves it): a new phrase,
  shown once as at sign-up; the old one stops working.
- **SY-A-12** Delete account (the password confirms): the server schedules the account and its data
  for deletion (signing back in within 30 days cancels); this device signs out and clears its copy.
- **SY-A-12b** Signing in with the password to an account scheduled for deletion (the server's 403
  `account_scheduled_deletion` with `days_remaining`) does not fail with a bare error: the form says
  "This account is scheduled to be permanently deleted in n days." and offers **Cancel deletion and
  restore account**, which signs in through `POST /auth/account/cancel-deletion` with the same
  credentials and goes on as a sign-in (SY-S-9 included). Past the grace period it reads "This
  account has been deleted." A passkey sign-in to such an account shows the same notice; restoring
  takes the password (the server's cancel route checks it). Test:
  `account_ui_test`.
- **SY-A-14** Before signing in or up, the app asks the server what it is (`GET /discovery`): one
  that speaks an older sync protocol than this app's (7) is refused with "This server runs an older
  Atlas than this app needs. Ask its operator to update it.", one that does not offer the todo app
  with "This server does not offer Atlas Todo. Ask its operator to enable it." A server without
  the route (a 404 or a page that is not its JSON) cannot say what it speaks, so it is not refused
  here; the sign-in itself reports what goes wrong. The passkey buttons show only when the server lists
  the `passkeys` capability (while unknown, offline or still loading, they show). Test:
  `account_ui_test`.
- **SY-A-15** A copied secret (the recovery phrase, a new API token) is marked sensitive on Android
  (`ClipDescription.EXTRA_IS_SENSITIVE`), so the system's copy preview and keyboards that honour it
  keep it out of view and history; on Android and the desktop it is cleared after a minute unless
  something else was copied since (best effort: the app must be running). A browser cannot be asked
  what the clipboard holds without a permission prompt, so the web leaves it as it is. A new API
  token is shown as plain text, not selectable, so it reaches the clipboard only through Copy.
  Manual on Android.
- **SY-A-16** Signing in, signing up and recovering (password or passkey) need an `https://`
  server, except on this device or the emulator's host (`localhost`, `127.x`, `::1`, `10.0.2.2`).
  Over `http://` anywhere else the form says "This server address uses
  http://, so your sign-in and keys would cross the network unencrypted. Use its https:// address."
  and offers **Connect over http anyway**, which allows that one address on this device from then
  on and tries again. A session already signed in is not cut off. Test: `account_ui_test`.
- **SY-A-17** The session (tokens and opened keys) is never kept in plain storage:
  - Android: the Android Keystore (`flutter_secure_storage`);
  - Linux: the desktop's keyring (Secret Service, through libsecret), with values base64-encoded
    so nothing carrying quotes, backslashes or newlines reaches a plaintext keyring backend
    (unencoded values from earlier builds still read); where the desktop runs no keyring, or a
    write does not read back unchanged, a file in the app's folder that only this user can read;
  - web: sealed with AES-GCM under a WebCrypto key the page cannot export, kept in IndexedDB; the
    sealed session sits in localStorage. Without IndexedDB or WebCrypto (some private windows),
    or when IndexedDB does not answer within 3 seconds, the app still starts and the session
    lasts only while the page is open; a plain session from an earlier build then stays where it
    was. Attachment files are not cached in that case (DT-6).
  On Linux the app's data folder is readable only by this user. A session kept in plain storage
  by an earlier build is moved into the vault at launch and the plain copy deleted. Tests:
  `session_vault_test` (the move, the Linux encoding and legacy read, the fallback); the platform
  stores are checked on each platform (manual).

Checklist: ✅ SY-A-1…12, SY-A-1b, SY-A-4b, SY-A-10b, SY-A-12b, SY-A-14, SY-A-15 (`secret_clipboard_test`; Android flag manual), SY-A-16, SY-A-17 (`session_vault_test`; platform stores manual) (`sync_server_test`, `account_ui_test`, `account_security_test`), ✅ SY-A-13 (`sidebar_polish_test`)

- **SY-A-13** The sign-in and sign-up forms work with the browser's password manager (and Android's
  autofill): email and password form one autofill group (email as the username, the password as
  current or new), the server address stays outside it, and a successful sign-in or sign-up tells
  the platform to offer to save them. On the web, email and password are a real HTML form on the
  page from the start (two `<input>`s, `autocomplete` username and current or new password, in a
  `<form>` Enter submits): Flutter's own fields exist in the page only while focused, and then as
  zero-size inputs, which password managers skip. Test: `sidebar_polish_test`; the web form is
  checked in a browser (manual). (The Linux desktop app has no autofill: Flutter's GTK embedder
  doesn't support it.)

## Sync status (SY-U)

- **SY-U-1** The sidebar's footer shows the sync state as a coloured dot and one short word, never a
  sentence that has to be cut off: **Local** (grey, no account), **Synced** (green), **Syncing…**
  (a spinning icon), **Offline** (red: the device has no network), **Unreachable** (red: it has a
  network, the server does not answer), **Slow** (amber: the server asked to wait, 429 or 503),
  **Sync error** (amber); changes waiting to go out add a small count. Whether the device has a
  network: the browser's `navigator.onLine` on the web, any network interface up elsewhere. The dot sits in the menu's icon
  column, centred under the icons above it, and the word lines up with their labels. On phones the same badge heads the Menu sheet.
  Its hover (HV-3) is a rounded highlight hugging the dot and the word, with even space around
  them, not a box wider on one side.
- **SY-U-1b** **Syncing…** shows only while a round moves data or was asked for: while changes go
  out, while changes come in from the server that change what this device holds (ops it already
  has, such as its own coming back, don't count), and for the whole of a round asked for with
  **Sync now** (Sync details, Settings → Account) or **Try again** (SY-U-8). Rounds that only
  check (the minute timer, the realtime socket, returning to the foreground, reconnecting, the
  first round after launch) keep the word the badge had before them (at launch, Synced) until one ends: **Synced**
  stays Synced, and an error word (Offline, Unreachable, Slow, Sync error, Update needed) stays
  until a round succeeds. Once the spinner shows, it stays at least 0.6 s, so a short transfer
  doesn't flicker. Sync now is off only while the spinner shows.
- **SY-U-2** Tapping it opens **Sync details** (a dialog; a sheet on phones): the status, the account
  and server, when it last synced (or "Never"), how many changes are waiting, and the last error in
  plain words, with **Sync now**. Without an account it explains that the data stays on this device
  and offers **Sign in or create an account** (Settings → Account). Its buttons to Settings
  (**Account settings**, **Sign in or create an account**) close it and anything it was opened
  over (the phone's Menu), so Settings is what shows. Server unreachable reads "The
  app can't reach the server. Check your connection or the server address; it will keep retrying
  automatically." instead of the raw error.
- **SY-U-3** A clock measured a minute or more off (SY-S-11) shows "This device's clock is n min
  fast" (or "This device's clock is n min slow" when behind) with "Changes made here wait to sync
  until the real time catches up. Set the clock to update automatically to fix this."
- **SY-U-4** Rejected changes (SY-S-13) are listed under "n rejected changes", newest first, one
  per item and reason (an edit is several ops, refused alike): what
  it was (the item's kind and, when the item still exists, its title), why (the server's message;
  for a 413 "Too large to sync: the server accepts less in one request. The change was undone on
  this device."), and when. Each has a ✕ to remove it from the list, and **Clear all** removes
  them all. The list is kept across restarts, on this device only, per account, at most 50.
- **SY-U-5** **Projects without a key**: the shared projects this account is an active member (not
  owner) of whose key has not reached this device, by name, or "Project 1a2b3c4d…" when the name is
  sealed too, with "Their owner has not sent this device the project's key, so your changes to them
  are held back and their names can't be shown. Only the owner can send the key; leaving a project
  discards your held-back changes to it." Each has **Leave** (confirmed: "You will no longer be a
  member of …. Your changes to it that are waiting for its key are discarded. This can't be
  undone."), which leaves the project on the server and drops those changes.
- **SY-U-6** Changes dropped because their project was left (SY-S-14) show "n queued changes to
  projects you left were discarded" with "You're no longer a member of those projects, so the
  server can't take them." and a ✕ that clears the notice.
- **SY-U-7** **Resync** (confirmed: "This replaces this device's copy of your data with a fresh one
  from the server. Changes that have not synced yet are kept and sent first. Use it when this
  device shows something your other devices don't. With a lot of data it can take a while.")
  runs SY-S-15 and then says "Resync complete. This device now has a fresh copy from the server.",
  or why not: offline, unreachable, or "Resync failed: …". It is off while a resync runs.

- **SY-U-8** When the server refuses this app's sync protocol (HTTP 426), the badge reads **Update
  needed** (red) and sync stops trying on its own: no timed, per-edit or reconnect rounds until
  **Try again** (or Sync details' Sync now) or the next launch. Queued changes stay on the device.
  Until a round succeeds, a banner heads the content: "Atlas Todo needs an update to keep syncing",
  with "This server now needs a newer version of the app. Reload the page to get it." and **Reload**
  on the web, or "This server now needs a newer version of the app. Your changes stay on this device
  until you update." and **Try again** elsewhere. Sync details names the same error.

Checklist: ✅ SY-U-1…8, SY-U-1b (`sidebar_polish_test`, `sync_details_test`)

## Sync (SY-S)

- **SY-S-1** The account's entities are merged on the device (SY-C-2) and persisted with the pull
  cursor and the ops not yet pushed.
- **SY-S-2** Local changes are found by comparing the app's data with what it held at the last
  sync (its baseline): each changed field is one op, each entity gone one delete. Fields the port
  does not model stay as the other clients wrote them.
- **SY-S-3** Concurrent edits of different fields on different devices both survive.
- **SY-S-4** Offline, changes queue and go out with their original stamps when the server is back.
- **SY-S-5** When a pull changes what the app shows, the app's data is rebuilt from the merged state;
  the undo history restarts (undoing past another device's change would revert it there too).
- **SY-S-5b** An entity can arrive in part (an upload cut off between batches). The app fills the
  fields it has not received with defaults to show it, but never sends those defaults as its own
  edits: the baseline after a rebuild is what the app holds, so only real edits are pushed and the
  fields still on their way win when they arrive. Test: `sync_engine_test`.
- **SY-S-6** A sync runs shortly after each change, on start, every minute, and whenever the server
  says something changed (the realtime socket).
- **SY-S-7** The first sync of a device that signed in to an account with data takes the account's
  data; local data is kept only when the device signs up (it becomes the new account's) or merges
  (SY-S-9).
- **SY-S-8** When the server has purged ops past this device's cursor (HTTP 410, or the socket
  closing with 4410), the merged state is rebuilt from a snapshot with the unpushed ops on top, so
  a delete purged before this device saw it leaves nothing behind. A socket closed with 4403 (the
  session was revoked) does not reconnect.
- **SY-S-9** Signing in (or recovering) on a device that holds data asks first: "Bring your local
  data?" with the item count and the account, "Merge into my account" or "Discard local data"
  (confirmed, else back to the question). Merged items go up with the account's; the account keeps
  its own settings either way.
- **SY-S-10** Asking for a sync while one runs waits for a round that starts after it (what changed
  meanwhile is in it).
- **SY-S-11** A clock running fast: the server refuses ops stamped more than five minutes past its
  clock (`400 clock_skew` with `server_time`). The device then takes the server's clock (the offset
  is kept), gives the refused ops new stamps in their old order above every stamp it holds (so each
  still beats what it beat before, and later edits elsewhere beat it), and pushes again, once.
- **SY-S-12** The sync state is kept compactly: stamps as `[wall, counter, node#]` against one table
  of device nodes (the older form still reads), in its own file on phones and desktops (written
  whole, then swapped in; moved over from shared_preferences once), on the web in IndexedDB (which
  holds far more than localStorage's 5 MB a site; moved over from localStorage at the first write
  after reading it there, so nothing is lost; a browser without a working IndexedDB keeps
  localStorage). The app's data is kept the same way, in its own file or IndexedDB entry. It is saved before the sync state that
  matches it, and at once when the app goes to the background or closes, so a crash between the
  two never leaves a sync state ahead of the data (which would read the data's absence as local
  deletes). Test: `sync_details_test`; the web's IndexedDB and the move checked in a browser
  (manual).
- **SY-S-16** Data that is gone or unreadable while the sync state is not (a lost or damaged file)
  is never taken for deleting everything, neither at start nor when signing back in goes on from
  the kept state (SY-A-4b): the sync state's baseline is dropped and the next round
  rebuilds the data from a snapshot with the queue on top (as SY-S-15), so nothing is deleted on
  the server or on other devices. A file that is there but does not read is first kept beside it
  as `data.json.unreadable` (on the web, under its own key), so the next save does not overwrite
  the only copy. Tests: `sync_details_test`, `account_security_test`.

- **SY-S-13** A change the server refuses for good never blocks the ones behind it. A push refused
  with 413 (too large), 422, a 400 other than `clock_skew`, or a 403 that names no account-wide
  reason (no `code`, and not `account_scheduled_deletion` or `account_disabled`) is split in halves
  and each half pushed again, until the refused op stands alone. That op leaves the queue and is
  recorded as a rejected change (its op id, kind, entity, field, the HTTP status, the server's
  message and when), and it is undone on this device: the merged state is rebuilt from a snapshot
  with the rest of the queue on top (as SY-S-8), so the value the server holds shows again. Anything
  else (offline, 401, 429, 5xx, an account-wide 403) leaves the queue as it is for the next round.
  Ops whose project key has not arrived wait in the queue without holding back the others. Core's
  `SyncEngine`; test `sync_engine_test`.
- **SY-S-14** After each round, queued changes to a project this account is no longer an active
  member of (left or removed, on any device) are dropped, since the server takes no writes from a
  non-member, and counted (SY-U-6). A refused change (SY-S-13) to such a project counts there
  instead of as rejected.
- **SY-S-15** Resync: the merged state and the pull cursor are dropped, the queue is kept, and the
  next round takes a fresh snapshot with the queue on top and sends it (as SY-S-8). It needs the
  server: offline it is not started.

Checklist: ✅ SY-S-1…5, 5b, 8, 10…15 (`sync_engine_test`) · ✅ SY-S-12 (data), 16 (`sync_details_test`) · ✅ SY-S-6…7 (`AccountController`; untested beyond the engine) · ✅ SY-S-9 (`account_security_test`)

## Mapping (SY-M)

- **SY-M-1** The port's models are written as atlas-todo's entities with its field names: `project`,
  `section`, `task`, `label`, `saved_filter`, `habit`,
  `habit_checkin` (one per habit and day, its id derived from both as todo-core does).
- **SY-M-2** Every kind round-trips between two devices.
- **SY-M-3** What the port cannot show is left alone: fields it has no model for (units, …).
  Trashed projects, sections, labels, filters and habits are in its trash (L-6). Deleted comments,
  reminders and attachments stay in the data, unshown, so Undo still finds them after a sync
  (HI-8). Folders are projects (PF-1) and sync both
  ways.
- **SY-M-4** Reminders and attachments sync too (AT-2).
- **SY-M-6** Preferences sync as the one `preference` entity (todo-core's `PREFERENCES_ID`), with
  atlas-todo's field names (`swipe_right_action`, `smart_dates_enabled`, `toast_duration`, …): the
  theme, accent, week start, formats, region and language (an empty one keeps the device's),
  default view, features on or off, time zones,
  focus timings, swipe actions and which projects
  show done tasks, activity retention (AC-4), projects in the menu (SE-2), favourites (P-7). Device-local settings (last view, sidebar, hidden navigation) stay here. Each
  setting is its own field, so different settings changed on two devices both survive; a synced
  language change loads its strings.

Checklist: ✅ SY-M-1…4, 6 (`sync_engine_test`)

## Passkeys (SY-PK)

- **SY-PK-1** Settings → Account → Passkeys → Add a passkey (a name, then the password): the
  platform creates a passkey with the PRF extension (the browser's WebAuthn on the web, Android's
  Credential Manager on Android); its PRF output (the same input for every passkey,
  `atlas-passkey-prf-v1`) derives the key of a root key slot `passkey:<credential id>`. The output
  never leaves the device. A passkey without PRF is refused: it could not unlock anything.
- **SY-PK-2** Sign in with a passkey (any of this device's, or the typed email's): the passkey's PRF
  opens its slot, the root key the todo app key; then as a password sign-in (SY-S-9 asks about local
  data).
- **SY-PK-3** The list shows each passkey's name, when it was added and last used, and whether it is
  synced; Rename; Remove (the password confirms; the account's last way in is refused). A server
  without passkeys (`WEBAUTHN_RP_ID` unset) says so; a device without them says where they work. It
  loads as soon as an account signs in while on Settings → Account and clears on sign-out.

- **SY-PK-4** Create account with a passkey: no password; the passkey's slot holds the root key, the
  recovery phrase is shown as at any sign-up. Such an account signs in with its passkeys (and its
  phrase recovers it, setting a password).
- **SY-PK-5** Where the password confirms it is the owner (adding or removing a passkey, a new
  recovery phrase, deleting the account), a passkey-only account confirms with a passkey instead
  (a single-use re-authentication whose PRF also opens the root key). An account with a password
  and a passkey can remove its password (confirmed; refused while no passkey exists); one with a
  single passkey and no password is warned to add another.

Checklist: ✅ SY-PK-1…5 (`passkeys_test`, against a server with passkeys on through a software
authenticator; the slot crypto: core's `atlas_client` `passkey_test` against its vectors). The browser and Android ceremonies are untested on real devices
(Android needs the server's `assetlinks.json` to name this app).

## Protocol 6 rows (SY-L)

- **SY-L-1** Rows written before sync protocol 7 (their real kind on the wire, links in plaintext,
  values in version 1 or 2 envelopes) are read by the old rules: version 2 bound to its place and
  scope, version 1 under the personal key or a project key. A plaintext value in a field that kind
  encrypted is taken only until the account's key-trust state (`…e2ee`) records the migration
  finished, or the same page says so; after that it can only be a forgery and is dropped. The
  key-trust state is never deleted and never read from plaintext.
- **SY-L-2** After each round, at most hourly until nothing is left, the device lists the legacy
  entities the server still holds, re-encodes each one it has (every visible field and the
  tombstone, with their original stamps, so nothing changes anywhere), pushes them and drops the
  originals; one a current copy covers is dropped as it is. Left for later: values no key opened,
  another member's entries, ops the server defers. A server without the routes has nothing to do.

Checklist: ✅ SY-L-1…2 (`sync_engine_test`)

## Post-quantum (SY-Q)

Hybrid post-quantum keys (atlas `docs/decisions/0007`), in core's Dart client and held to core's
`pq_vectors.json`.

- **SY-Q-1** Sign-up publishes the account's X-Wing (ML-KEM-768 + X25519) and ML-DSA-65 public
  keys, derived from the DEK (`atlas-xwing-identity-v1`, `atlas-mldsa65-identity-v1`), and the
  phrase's X-Wing key (`atlas-recovery-kem-v1`). Never derived from an X25519 or Ed25519 secret.
- **SY-Q-2** Signing in publishes them once for an account that has none (`PUT /auth/pq-identity`,
  the sign-in being the proof). A server holding other keys is reported as a mismatch and nothing is
  signed with them; a server without the route is skipped.
- **SY-Q-3** Recovery answers a version 3 challenge (sealed with X-Wing to the phrase's key) as well
  as versions 1 and 2, and registers the phrase's X-Wing key when recovering. A recovery slot opens
  in any form: sealed with X-Wing, sealed with X25519, or the phrase form; the server pads every
  slot with stand-ins, so each is tried.
- **SY-Q-4** Everything symmetric was already quantum-resistant: AES-256-GCM, HKDF/HMAC-SHA256,
  Argon2id, PBKDF2. The DEK sits only under password- and phrase-derived keys.
- **SY-Q-5** For sharing: deliveries seal with X-Wing to members who published a key
  (`sealKeyPq`), signatures are hybrid Ed25519 ‖ ML-DSA-65 over the version 2 delivery message, and
  once a member's post-quantum keys are pinned only a hybrid signature counts. Safety numbers use
  version 2 with the post-quantum fingerprint.

Checklist: ✅ SY-Q-1…5 (core: `atlas_client`'s `pq_test` against `pq_vectors.json`; here
`sync_server_test` and `sharing_test` against a live server)


## API tokens (SY-T)

- **SY-T-1** Settings → Account (signed in) → API tokens lists the account's tokens (name, created,
  last used) with Revoke (confirmed; "Anything using … stops working right away"), and Create
  token: a name ("e.g. n8n at home"), then the token `atlas_pat_…`, shown once with Copy token.
  The token is made on this device: a random id and secret; HKDF over the secret (salted with the
  id) gives the auth value the server keeps (hashed) and the key that wraps copies of the DEK and
  the X25519 private key, bound to the account, the token id and the slot. The server never sees
  the secret. A server refusing because the account has no recovery phrase says so. Tests
  `api_tokens_test` (create, session, unwrap and revoke against a running server; the token
  crypto: core's `atlas_client` `api_token_test` against its vectors). The list loads as soon as an
  account signs in while on Settings → Account and clears on sign-out (`account_ui_test`).

Checklist: ✅ SY-T-1 (`api_tokens_test`, `account_ui_test`)

## Sharing (SH)

After client-core's `projectKeys.ts`, `trust.ts`, `rotation.ts` and atlas-todo's `ShareDialog`.

- **SH-1** A shared project's content is sealed under its own key. Each round fetches the account's
  project key rows (`GET /project-keys`) and opens what it trusts: its own copies (wrapped under
  the DEK, bound to the project), and keys delivered to it (sealed to its X25519 or X-Wing key),
  only for projects whose invite it accepted, or for its own projects from a co-owner it pinned.
  A delivery must be signed (Ed25519, plus ML-DSA-65 once the signer published post-quantum keys)
  by an identity that matches what this account pinned at first sight; changed keys are refused.
  Each opened delivery is stored back as the account's own wrapped copy. The server's canonical
  key is used unless the account retired it. Values under a key not held yet are kept (counted
  as locked) and opened in the round the key arrives. Hydration runs again after a pull that
  changed membership.
- **SH-2** What the account trusts (accepted invites, keys it minted, pinned identities and
  post-quantum fingerprints, verified safety numbers, retired keys) is the key-trust preference
  entity, one field per fact, synced under the personal key. Once per account, after its first
  pull, the keys it holds are recorded as its baseline (minted where it owns the project, else
  accepted); until then nothing else is.
- **SH-3** Sharing a project for the first time mints its key (stored wrapped, recorded as
  minted) and re-writes everything in the project at the next stamp up under that key. An
  entity whose scope changes (a task moved into or out of a shared project) is re-written with
  everything taking its scope from it; what someone else wrote (comments, activity) is left.
- **SH-4** Project menu → Share (Members once shared): invite by email as Editor or Commenter.
  The invite carries a preview (name, icon, colour) sealed under the project key, and the key is
  delivered sealed to the invitee and signed. Members list with role, pending state and "Key
  pending" (Retry sends it again); owners change roles and remove members; others can leave.
  "Already a member", no such account, and changed keys say so.
- **SH-5** Removing a member (or a member leaving on their own) rotates the key: a new key,
  delivered to every remaining member whose key is pinned, made canonical once the server records
  the rotation; the old keys are retired (still read, never written, and delivered to members who
  join later on invite or through `GET /project-keys/missing`). Owners run pending rotations and
  missing-key deliveries during sync rounds. What is written after reaches only the remaining
  members.
- **SH-6** Notifications (sidebar, signed in) lists invites: the project's name when its preview
  opens ("A shared project" otherwise), who invited, the role and when; Accept records the
  project as accepted and syncs it in, Decline drops it.
- **SH-7** Each member row shows the safety number both sides compute from their identity keys
  (and post-quantum fingerprints), to compare out of band; Mark as verified records it.
- **SH-8** In a shared project a task has an Assignee (the project's active editors and owners,
  or Unassigned); "Assigned to me" (sidebar, once a project is shared) lists open tasks assigned
  to this account. A commenter sees the project, its sections, board, lists, calendar and task
  detail read only ("You can comment in this project, but not edit it."): adding, editing,
  completing, reordering, moving, archiving or deleting tasks or sections is hidden or disabled,
  as are edit keyboard shortcuts, drag-and-drop, swipe actions, and bulk edit actions; they can
  still open attachments, view subtasks, copy tasks, and comment.
- **SH-8b** The commenter role holds on the server, not only in this app: a comment is a
  contribution (`"access": "contribute"` in `app-definition.json`, core's decision 0008), every
  other kind is edited content. In a shared project a commenter's device pushes comments only,
  and only to their own; anything else it sends is refused (a rejected change, SY-S-13 and SY-U-4)
  and reaches nobody. A device drops a change served as a contribution that is not a comment.
- **SH-9** Comments and activity in a shared project travel under its key; authors and actors
  show by the member's display name or email ("You" for this account, "Someone" for an unknown
  id).

- **SH-10** When every active owner of a shared project has an account scheduled for deletion (the
  member list's `deletion_scheduled`), the Members sheet says "The project owner's account is
  scheduled for deletion." and an active member who is not an owner gets **Become owner**
  (confirmed: "Are you sure you want to take over ownership of this project?"). It calls `POST
  /projects/<id>/claim-ownership`; the member becomes the owner ("You are now the owner of this
  project") and the old owners editors. Test: `sharing_ui_test`.

Checklist: ✅ SH-10 (`sharing_ui_test`) · ✅ SH-8b (`sharing_test`: a demoted guest's comment arrives, its task edit is refused; `app_definition_test`) · ✅ SH-1…9 (`sharing_test`: a live two-account share, accept, edits both ways,
assignment, comments, role change, safety numbers, removal with rotation, a second device of the
owner, and refusal of a key for an invite not accepted; locked values reopening and rescoping
against the fake server. `sharing_ui_test`: membership, the assignee picker, Assigned to me, the
commenter's read-only task, Notifications)

## Not yet

Nothing: attachments are tasks.md AT-*; comments and activity sync as AC-*, shared as SH-9.
