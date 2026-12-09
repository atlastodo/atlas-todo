# Handoff: moving the protocol and crypto into the Rust client core

Status as of 2026-12-09, second session. The user asked: "Move the protocol and crypto into the
rust atlas-core/client crates and call them from their respective points."

## Decisions already made (do not re-ask)

- **Boundary: "Pure core, host does I/O".** Rust owns crypto, the wire codec, policy/scope,
  conflict resolution, key trust and key hydration. Hosts keep HTTP, websocket, storage and UI.
- **Scope: both apps together.** This Flutter port (`~/atlas-flutter`) and the React Native app
  (`~/atlas-todo`, via `~/atlas/packages/client-core`).
- **Git: feature branch, no commits.** Branch `feat/core-bridge` in `~/atlas` and `~/atlas-todo`.
  Everything is uncommitted. `~/atlas-flutter` is not a git repo.
- **Web: yes, via WASM.**
- **Unreleased packages in atlas-todo: local `file:` links** (user's choice). The root `overrides`
  in `~/atlas-todo/package.json` point `@atlastodo/{client-core,core-wasm,core-native,sdk}` at
  `../atlas/dist-packages/*.tgz`. Packed tarballs are used rather than directories, because Bun
  rejects client-core's `workspace:*` dev dependency. The dependents keep plain `0.1.22`, so there
  is one store entry and one module instance. Swap the overrides for an rc version once one is
  published.
- **Rules from AGENTS.md:** never mention Claude or AI in commits, PRs or release notes (no
  Co-Authored-By trailers or "Generated with" footers). Ask before planning a bug fix.
- **Phasing:**
  - Phase 1 (crypto through the bridge): **done** in all hosts.
  - Phase 2 (not started): a sans-IO sync engine in Rust (store, LWW merge, wire encode/decode,
    scope, key hydration and trust). This needs `atlas-client`'s `sync.rs` and `project_keys.rs`
    refactored away from `ApiClient`. Field policy and scope rules still live in each host.

## Architecture

- **`~/atlas/crates/atlas-bridge`:** `call(method, argsJson)` answers `{"ok"}` or
  `{"err": {code, message}}`. Bytes travel as base64; keys and signatures as hex.
  - Exports: the C ABI (`atlas_bridge_call` / `atlas_bridge_free`), JNI
    (`Java_dev_atlas_core_AtlasCore_call`; the symbol is checked in the `.so`), and wasm-bindgen.
  - Methods added this session:
    - `xwingSeal` / `xwingOpen`, `mlDsaSign` (from the seed)
    - blob chunk steps: `blobHeader`, `parseBlobHeader`, `sealBlobChunk`, `openBlobChunk`,
      `openLegacyBlob`
    - `formatApiToken`; token arguments may be `{token}` or `{id, secret}`
    - `pqSeed` accepted by `signDeliveryHybrid` and `sealDelivery`; `derivePqIdentity` also
      returns `signingSeed`
  - `wrapSigningKey` now returns `v: 1`.
  - `deriveAuthAndMek` takes a host-chosen KDF; `kdfFromWire` keeps the protocol bounds.
- **Packages in `~/atlas/packages`:**
  - `core-wasm` (`@atlastodo/core-wasm`):
    - `build.sh` writes `pkg/` and strips `import.meta` from the glue so Metro can bundle it.
    - `loadCoreWasm(source)` requires a source (URL, bytes, Response or module).
    - `coreWasmSync(bytes)`; `coreWasmNode()` from `./node`.
  - `core-native` (`@atlastodo/core-native`): `build.sh` uses cargo-ndk to write
    `android/jniLibs/<abi>/libatlas_bridge.so` for arm64-v8a, armeabi-v7a and x86_64, API 24+.
    No iOS yet (needs macOS).
  - `client-core`: `src/core.ts` (`setCoreBackend` / `coreCall` / `coreCallAsync` / `CoreError`).
    Every `src/crypto` module is a wrapper over the core.
    - Removed exports: `setPbkdf2Provider`, `setArgon2idProvider`, `argon2idPortable`,
      `padPlaintext`, `unpadPlaintext`.
    - Added: `argon2id()`.
    - `PqIdentity.signingSecretKey` is now the 32-byte ML-DSA seed.
    - noble ciphers/curves/post-quantum and scure moved to dev dependencies; `@noble/hashes` stays.
  - `sdk`: `src/core.ts` loads `coreWasmNode()` on import unless a backend is already set.
    `ensureCore` is exported.
- **atlas repo tooling:**
  - `devenv.nix`: the wasm32 target, plus the Android targets and cargo-ndk when
    `android.enable`. Scripts `core:wasm` and `core:native`; `test:all` builds both (native only
    with an NDK).
  - CI (`test-ts`) and `release.yml` install Rust with the wasm32 and Android targets,
    wasm-bindgen 0.2.130, binaryen and cargo-ndk, then build core-wasm and core-native. The
    `test_ts` filter now also covers the core crates, `Cargo.lock` and `rust-toolchain.toml`.
  - `pack-core-packages.sh` packs, and release publishes, in the order core-wasm, core-native,
    client-core, sdk. `smoke-core-packages.sh` runs a real key wrap in Node through the SDK-loaded
    core.
  - `third-party-licenses.mjs` lists the new workspaces. `.gitignore` covers
    `/packages/core-wasm/pkg/` and `/packages/core-native/android/`.
  - The server CSP comment now names the client core instead of Argon2id.
- **atlas-todo (RN):**
  - `apps/mobile/modules/atlas-core`: an Expo module.
    - Android: Kotlin `object dev.atlas.core.AtlasCore` (JNI) and
      `expo.modules.atlascore.AtlasCoreModule` (sync `call`, async `callAsync`). `build.gradle`
      takes jniLibs from `@atlastodo/core-native` via `node require.resolve`, so no Rust toolchain
      is needed at app build time, EAS included.
    - iOS: `AtlasCore.podspec`, `AtlasCoreModule.swift` and `atlas_bridge.h` over the C ABI.
      **Unbuilt**: the podspec expects `AtlasBridge.xcframework`, which nothing produces yet.
  - App wiring:
    - `src/lib/core.ts` (native module) and `src/lib/core.web.ts` (core-wasm; the `.wasm` comes
      through Metro `assetExts` and `expo-asset`) export `coreReady`.
    - `src/lib/CoreGate.tsx` wraps `AuthProvider` in `app/_layout.tsx` and shows
      `app.coreFailed` (added to all 9 locales in todo-core) if the core can't load.
  - Removed:
    - files: `src/lib/argon2id*`, `src/lib/nativePbkdf2*`, `hash-wasm-argon2.d.ts`,
      `modules/atlas-argon2`
    - dependencies `hash-wasm` and `react-native-quick-crypto`, and the quick-crypto plugin in
      `app.json`
  - Added the `expo-asset` dependency and a `*.wasm` declaration in `assets.d.ts`.
  - Tests:
    - `jest-setup.ts` sets the backend from the WASM bytes.
    - `packages/todo-core` preloads `src/testCore.testutil.ts` and has the core-wasm dev
      dependency.
    - The `AuthContext.test.tsx` import of `argon2id.web` was removed.
  - The CSP comments in `apps/electron/src/security*.ts` now name the client core.

## Verified this session

- **~/atlas:**
  - `lint` passes in full (fmt, clippy, typecheck, oxlint, prettier, licences, bun.nix,
    devenv.lock).
  - client-core: 831 tests pass; sdk: 2 pass.
  - `cargo nextest --workspace --exclude atlas-server`: 71 pass.
  - `pack-core-packages.sh` and `smoke-core-packages.sh` succeed.
  - **Not run:** atlas-server's DB tests. This shell's Postgres env points at :5432, but the only
    running Postgres (:5433) belongs to another stack and has no `atlas` role. `atlas-server`
    depends on neither `atlas-client` nor the bridge.
- **~/atlas-todo:**
  - `test:all` passes: Rust 17, todo-core 1566, electron 136, mobile Jest 1182.
  - Typecheck, oxlint, prettier and the licence check pass.
  - `lint`'s last step (bun2nix) fails: it can't parse the lockfile's local `file:` tarball
    entries. This is expected while the overrides are local.
  - `expo prebuild` + `./gradlew assembleDebug` succeed, and the APK has `libatlas_bridge.so` for
    3 ABIs and no Argon2 or quick-crypto.
  - The web export loads in headless Chromium: the `.wasm` asset is fetched (200) and React
    renders past `CoreGate`.
  - **Not verified:** the app running on an Android device or emulator (the first real JNI call),
    and anything on iOS.
- **~/atlas-flutter** (from the previous session): 929 tests, analyze, web and APK all pass.

## Remaining work

1. A device smoke test on Android (emulator + Metro): sign in to the dev server on :8787, which
   exercises Argon2 via `callAsync`, and create or sync a task.
2. iOS: a macOS script building `AtlasBridge.xcframework` (`aarch64-apple-ios`,
   `aarch64-apple-ios-sim`, `x86_64-apple-ios`, staticlib, `xcodebuild -create-xcframework`).
   Ship it in `@atlastodo/core-native` and point the podspec at it, then build on macOS.
   **Without it, iOS builds cannot decrypt anything** (client-core no longer has a JS fallback).
3. Before merging:
   - publish an rc of the four core packages and replace atlas-todo's `file:` overrides
   - run `nix:bun-lock`
   - bump atlas-todo's `atlas-client` git tag for the Rust CLI if it should use the new crate
4. CI changes in both repos are unexercised (no push). Watch the taiki-e `cargo-ndk` and
   `wasm-bindgen@0.2.130` installs, and the runner's NDK env (`ANDROID_NDK_LATEST_HOME`).
5. Phase 2: the sans-IO engine (see Decisions).
6. Rough edges:
   - blobs travel base64 in JSON
   - the PQ identity is re-derived per call
   - each streamed blob chunk re-sends the key and header

## Unrelated pending items (spec/MISSING.md §4 Housekeeping)

- Quiet the test warnings: pub's notice, the smoke_test missed tap, the sharing test's "sync
  failed" log, and google_fonts' Inter-Regular warning.
- Update Flutter dependencies.

## Working notes

- Bun is only inside the repos' devenvs: `cd ~/atlas && devenv shell -- bash -c '…'`. The same
  goes for `~/atlas-todo`.
- After changing the bridge or client-core:
  1. `cd ~/atlas && devenv shell -- scripts/pack-core-packages.sh` (rebuilds the tarballs)
  2. `cd ~/atlas-todo && devenv shell -- bun install` (bun caches by the tarball's integrity, so
     a changed tarball updates the lock)
  3. For Flutter: `devenv shell -- build-core` in `~/atlas-flutter`.
- Flutter tests: `timeout 900 systemd-run --user --scope -q -p MemoryMax=6G -- devenv shell
  -- flutter test <file>`
- Never `pkill -f` a pattern from the same command line; kill by pid.
- Don't disturb the dev server on :8787 or its Postgres.
- Keep the user's personal details private.

## Session 3 (2026-12-09): Dart client packages, for comparing Flutter with React Native

The user's goal: atlas-flutter is the Flutter rewrite of atlas-todo; atlas gets Dart client packages
on a branch, so that both clients work against the same core and server and can be compared.
Decisions: "Dart client packages", "New branches + git init", "Leave atlas-todo as is".

- **Branches.**
  - `~/atlas`: `feat/flutter-client`, made from `feat/core-bridge`'s uncommitted state; nothing is
    committed.
  - `~/atlas-flutter`: `git init` with a baseline commit on `main`, then `feat/flutter-client`
    (uncommitted).
- **`~/atlas/dart/`.** Not under `packages/`, which is the Bun workspace glob.
  - `atlas_core`: the binding (ffi, plus web via `atlasCore` from index.html).
    - The library comes from `ATLAS_BRIDGE_LIB`, the app's bundle, or `native/linux-x64`.
    - Test: `test/core_test.dart` (3 tests).
  - `atlas_client`: what was `lib/sync` minus the app glue.
    - `crypto/*`, `api`, `hlc`, `wire`, `policy`, `account`, `passkeys`, `sharing`, `engine`.
    - New `entity.dart` (`MappedEntity`, `jsonEqual`) and `listeners.dart` (the `Listeners`
      mixin replaces ChangeNotifier; failures are logged through `atlasLog`).
    - The engine takes a `SyncHost` (entities / createDefaults / isMappable / rebuild / dataOf)
      instead of the AppStore.
    - The policy has `registerApp`; `FieldPolicy()` joins the registered definitions.
    - `AtlasApi` gained `reauthenticate` for sessions without a refresh token.
    - Tests: crypto, hlc, policy, pq (47), moved from the app and reading `../../test-vectors`.
  - `atlas_sdk`: `TokenSession.connect(serverUrl, token)` with a `MemoryStore` host (`create` /
    `update` / `delete` / `get` / `all`), `push`, `syncOrThrow` and `cursor`.
    - Tests: 2, one of them end to end against :8787 (skipped when the server is down).
  - `dart/test.sh [pkg…]` builds the bridge and runs analyze and tests per package. Run it from
    atlas-flutter's devenv: atlas's devenv has no Dart yet.
- **atlas-flutter.**
  - Path dependencies on `../atlas/dart/atlas_{client,core}`.
  - Remaining in `lib/sync`: `account_controller`, `attachment_remote`, `mapping` (re-exports
    `entity.dart`), `passkey_platform*`, `state_store*`, and the new `todo_sync.dart`
    (`todoDefinition`, `registerTodoApp()`, `TodoSyncHost`).
  - `main()` calls `registerTodoApp()` and sets `atlasLog = debugPrint`.
  - `test/flutter_test_config.dart` registers the todo app for every test.
- **Drawers (N-8 in spec/navigation.md).** `lib/ui/widgets/sheet.dart` `showSheet` replaces
  `showModalBottomSheet` everywhere except the compose palette.
  - The route's surface and drag are off; `SheetPull` paints the M3 sheet and moves it 1:1 with
    the finger, whether the pull starts on the handle, a still part, or scrolling content that is
    at its top. The content is frozen while the sheet moves.
  - It closes past 80 px or 400 px/s (atlas-todo's values), otherwise it springs back.
  - An earlier attempt drove the route's controller: its private curve made the sheet lag behind
    the finger.
  - Test: `test/sheet_pull_test.dart`.
- **Verified:** app analyze clean, 888 tests pass; packages 3 + 47 + 2 pass; mid-pull golden
  checked by eye.
- **Not done:**
  - Dart in atlas's devenv and CI (a `test-dart` job running `dart/test.sh`), and the licence
    script.
  - A pub/release story for the packages.
  - Binaries in `atlas_core` (an FFI plugin bundling `core-native`'s .so files and the iOS
    xcframework; today the app's `build-core` bundles them).
  - Device check of N-8 on the phone.
  - Phase 2: the Rust bridge already has `registerApp` and the field policy, which the Dart policy
    duplicates; a sans-IO engine in Rust would replace `engine.dart` and the TS SyncClient.
