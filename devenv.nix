{ pkgs, lib, config, inputs, ... }:

let
  # Flutter 3.50.2, as the flake's packages build with (spec N-13).
  flutter = inputs.nixpkgs-flutter.legacyPackages.${pkgs.stdenv.hostPlatform.system}.flutter;

  # First lines of every script that needs the Android SDK, which is opt-in (see `android` below).
  requireAndroid = ''
    if [ -z "''${ANDROID_HOME:-}" ]; then
      echo "!! This needs the Android SDK, which is off by default. To enable it, create" >&2
      echo "   devenv.local.nix (gitignored) in the repo root containing:" >&2
      echo "     { android.enable = true; }" >&2
      echo "   then re-enter the shell. The first entry downloads the SDK (several GB)." >&2
      exit 1
    fi
  '';

  # The sync server lives in the core repository (atlastodo/atlas). The scripts that need one talk
  # to ATLAS_SERVER (default http://localhost:8080) and only check that it answers; start
  # one with the core repo's `devenv up` + `cargo run -p atlas-server`, or its Docker image.
  requireServer = ''
    api_url="''${ATLAS_SERVER:-http://localhost:8080}"
    if ! curl -sf "$api_url/health" >/dev/null 2>&1 && ! curl -sf "$api_url/api/health" >/dev/null 2>&1; then
      echo "!! No Atlas server answers at $api_url. The server is in the core repository" >&2
      echo "   (https://github.com/atlastodo/atlas): run it there (devenv up, then" >&2
      echo "   cargo run -p atlas-server), or its image (docs/self-hosting.md there), or point" >&2
      echo "   ATLAS_SERVER at another server. Continuing: the app starts anyway and" >&2
      echo "   shows the sign-in screen's server field." >&2
    fi
  '';
in
{
  # ---------------------------------------------------------------------------
  # Atlas Todo app development environment.
  #
  # Provides every tool needed to build and test the app reproducibly:
  #   - Flutter (apps/flutter: the app for the web, Android and Linux desktop)
  #   - the Android SDK, opt-in (Android builds)
  #   - Rust (the atlas-todo CLI in crates/)
  #   - Node (the release scripts in scripts/: plain Node, no packages)
  #
  # The sync server (Rust + PostgreSQL) and the client core are in the core repository,
  # https://github.com/atlastodo/atlas; the app takes the core's Dart packages by tag and its
  # binaries from the same release (apps/flutter/tool/build_core.sh).
  #
  # `devenv shell` drops you into this env; the scripts below wrap the common workflows. See
  # CONTRIBUTING.md for usage.
  # ---------------------------------------------------------------------------

  # --- Android SDK & Emulator ------------------------------------------------
  # Opt-in: several GB that only Android work needs.
  # Enable it per machine with a devenv.local.nix containing `{ android.enable = true; }`.
  android = {
    enable = lib.mkDefault false;
    platforms.version = [ "34" "35" "36" "37" ];
    systemImageTypes = [ "google_apis_playstore" ];
    abis = [ "x86_64" ];
    buildTools.version = [ "34.0.0" "35.0.0" "36.0.0" "37.0.0" ];
    # Flutter's Gradle plugin's NDK.
    ndk.version = [ "28.2.13676358" ];
    cmake.version = [ "3.22.1" ];
    emulator.enable = true;
    systemImages.enable = true;
  };
  # Gradle's JDK (17, as CI's setup-java). android turns on languages.java, whose language server
  # (on by default) nothing here uses.
  languages.java = {
    jdk.package = pkgs.jdk17;
    lsp.enable = false;
  };

  # The release scripts (scripts/*.mjs): plain Node, no packages.
  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_26;
  };

  # The atlas-todo CLI (crates/): nixpkgs' Rust here, rust-toolchain.toml's in CI and the release
  # builds (it follows core's, whose atlas-client crate the CLI builds on).
  languages.rust.enable = true;

  # --- Packages / tooling ----------------------------------------------------
  packages = with pkgs; [
    git
    # apps/flutter, and what its Linux desktop build compiles with
    flutter
    clang
    cmake
    ninja
    pkg-config
    gtk3
    # the focus chime (audioplayers on Linux)
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    # SY-A-17: the session in the desktop's keyring (flutter_secure_storage on Linux)
    libsecret
    curl
    cargo-nextest
  ];

  env = {
    # The android module exports FLUTTER_ROOT/DART_ROOT empty unless its own Flutter integration
    # is on; Flutter's wrapper only defaults them when unset, so they name nixpkgs' Flutter.
    FLUTTER_ROOT = lib.mkForce "${flutter}";
    DART_ROOT = lib.mkForce "${flutter}/bin/cache/dart-sdk";
  } // lib.optionalAttrs config.android.enable {
    # Gradle/JVM heap for native Android builds; mkForce replaces the android module's GRADLE_OPTS.
    GRADLE_OPTS = lib.mkForce "-Dorg.gradle.jvmargs=\"-Xmx4096m -XX:MaxMetaspaceSize=1024m -XX:+HeapDumpOnOutOfMemoryError\" -XX:MaxMetaspaceSize=1024m -Xmx4096m";
    JAVA_TOOL_OPTIONS = "-XX:MaxMetaspaceSize=1024m -Xmx4096m";
    _JAVA_OPTIONS = "-XX:MaxMetaspaceSize=1024m -Xmx4096m";
  };

  # --- Scripts (developer entry points) --------------------------------------
  # Release helper: bump the version across ALL manifests in lockstep (the "version the manifests"
  # rule). `version:bump 0.13.4` sets an explicit version; `version:bump patch|minor|major` steps it.
  # Then commit `chore(release): vX.Y.Z` and tag `vX.Y.Z` to release.
  scripts."version:bump".exec = ''bash "$DEVENV_ROOT/scripts/bump-version.sh" "$@"'';
  # Named test:all -- a script called "test" collides with the shell builtin, so `devenv shell
  # test` silently exits 0 instead of running this.
  # `set -e` so any failing step fails the script, not just the last one.
  scripts."test:all".exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT"
    cargo nextest run --workspace
    flutter:test
  '';
  # rustfmt and clippy (the CLI, as CI's `Lint (Rust)`), the Flutter app's format and analysis (as
  # CI's `Test (Flutter)`), the shipped Dart packages' licences and the devenv.lock check.
  # One command per line: under `set -e` a failure on the left of `&&` would not stop the script.
  scripts.lint.exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT"
    cargo fmt --all -- --check
    cargo clippy --workspace --all-targets --no-deps -- -D warnings
    (cd apps/flutter && dart format --output=none --set-exit-if-changed lib test tool)
    (cd apps/flutter && flutter analyze --fatal-infos)
    (cd site && dart format --output=none --set-exit-if-changed lib bin test && dart analyze --fatal-infos && dart run test/site_test.dart)
    node scripts/third-party-licenses.mjs --check
    # devenv.yaml follows the flake's nixpkgs; devenv.lock holds a copy of it.
    node scripts/check-devenv-lock.mjs
  '';
  scripts.fmt.exec = ''
    cd "$DEVENV_ROOT"
    cargo fmt --all
    (cd apps/flutter && dart format lib test tool)
    (cd site && dart format lib bin test)
  '';
  # The Flutter app (apps/flutter). `flutter:core` puts the Rust client core where it loads it
  # (from the core release pubspec.yaml pins, or `--from-source` a core checkout); `flutter:test`
  # runs its tests; `flutter:web` serves it on :8082 against ATLAS_SERVER (default
  # http://localhost:8080); `flutter:android` runs it on a device or emulator, `flutter:linux` on
  # this desktop. `release <android|linux|web> [OUT_DIR]` builds a release asset into dist/
  # (apps/flutter/tool/release.sh, as release.yml does).
  scripts."flutter:core".exec = ''bash "$DEVENV_ROOT/apps/flutter/tool/build_core.sh" "$@"'';
  scripts."flutter:test".exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT/apps/flutter"
    [ -f native/linux-x64/libatlas_bridge.so ] || bash tool/build_core.sh linux
    flutter test "$@"
  '';
  scripts."flutter:web".exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT/apps/flutter"
    [ -f web/core/atlas_bridge_bg.wasm ] || bash tool/build_core.sh web
    flutter run -d web-server --web-port 8082 --web-hostname 0.0.0.0 \
      --dart-define=ATLAS_SERVER="''${ATLAS_SERVER:-http://localhost:8080}" "$@"
  '';
  scripts."flutter:android".exec = requireAndroid + ''
    set -euo pipefail
    cd "$DEVENV_ROOT/apps/flutter"
    [ -d android/app/src/main/jniLibs ] || bash tool/build_core.sh android
    unset LD_LIBRARY_PATH
    # The emulator reaches this machine as 10.0.2.2.
    flutter run --dart-define=ATLAS_SERVER="''${ATLAS_SERVER:-http://10.0.2.2:8080}" "$@"
  '';
  scripts."flutter:linux".exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT/apps/flutter"
    [ -f native/linux-x64/libatlas_bridge.so ] || bash tool/build_core.sh linux
    flutter run -d linux --dart-define=ATLAS_SERVER="''${ATLAS_SERVER:-http://localhost:8080}" "$@"
  '';
  scripts.release.exec = ''bash "$DEVENV_ROOT/apps/flutter/tool/release.sh" "$@"'';
  # Refresh everything Dependabot cannot update (the devenv and flake locks, the core pin,
  # Cargo.lock and the Flutter app's pubspec.lock): scripts/update-deps.sh, which
  # .github/workflows/deps-refresh.yml runs weekly.
  scripts."deps:update".exec = ''bash "$DEVENV_ROOT/scripts/update-deps.sh" "$@"'';
  # `docker:build` -- the server image (docker/Dockerfile) as atlas-todo:local: this checkout's
  # Flutter web build and third-party notices on the pinned core server image (ATLAS_IMAGE picks
  # another base). Needs Docker.
  scripts."docker:build".exec = ''
    set -euo pipefail
    cd "$DEVENV_ROOT"
    context="$(mktemp -d)"
    trap 'rm -rf "$context"' EXIT
    bash apps/flutter/tool/release.sh web "$context"
    rm -f "$context"/*.sha256
    node scripts/third-party-licenses.mjs --notices "$context/THIRD_PARTY_NOTICES.txt" --rust
    docker build -f docker/Dockerfile ''${ATLAS_IMAGE:+--build-arg "ATLAS_IMAGE=$ATLAS_IMAGE"} \
      -t atlas-todo:local "$context"
  '';

  # Android Emulator workflow scripts
  scripts."emulator:create".exec = requireAndroid + ''
    echo ">> Checking/creating Android Virtual Device (pixel-11-pro)..."
    if avdmanager list avd | grep -q "Name: pixel-11-pro"; then
      echo ">> AVD 'pixel-11-pro' already exists."
    else
      echo "no" | avdmanager create avd \
        --force \
        --name pixel-11-pro \
        --package 'system-images;android-34;google_apis_playstore;x86_64' \
        --device 'pixel_7_pro'
      ini_file="$HOME/.android/avd/pixel-11-pro.ini"
      if [ -f "$ini_file" ]; then
        echo "avd.ini.displayname=Pixel 11 Pro" >> "$ini_file"
      fi
      echo ">> AVD 'pixel-11-pro' (Pixel 11 Pro) created successfully."
    fi
  '';
  scripts."emulator:start".exec = requireAndroid + ''
    if ! avdmanager list avd | grep -q "Name: pixel-11-pro"; then
      echo ">> AVD not found. Creating..."
      emulator:create
    fi
    export LD_LIBRARY_PATH="$ANDROID_HOME/emulator/lib64:$ANDROID_HOME/emulator/lib64/qt/lib:''${LD_LIBRARY_PATH:-}"
    echo ">> Starting Android emulator (Pixel 11 Pro)..."
    emulator -avd pixel-11-pro -gpu host "$@"
  '';
  scripts."emulator:headless".exec = requireAndroid + ''
    if ! avdmanager list avd | grep -q "Name: pixel-11-pro"; then
      echo ">> AVD not found. Creating..."
      emulator:create
    fi
    export LD_LIBRARY_PATH="$ANDROID_HOME/emulator/lib64:$ANDROID_HOME/emulator/lib64/qt/lib:''${LD_LIBRARY_PATH:-}"
    echo ">> Starting headless Android emulator (Pixel 11 Pro)..."
    emulator -avd pixel-11-pro -no-window -no-audio -gpu off "$@"
  '';
  enterShell = ''
    if [ -n "''${DEVENV_PROFILE:-}" ]; then
      export PATH="$DEVENV_PROFILE/bin:$PATH"
    fi
    echo "Atlas Todo app dev shell -- $(flutter --version 2>/dev/null | head -1)"
    echo "Scripts: flutter:web, flutter:linux, flutter:test, test:all, lint, fmt, release (the server is in atlastodo/atlas)"
    if [ -n "''${ANDROID_HOME:-}" ]; then
      # The android module puts a build-tools' lib64 and the NDK's lib on LD_LIBRARY_PATH; their libc++
      # breaks the newest aapt, which `flutter run` uses to read the APK (it falls back to the
      # namespace and launches the wrong activity). Each tool finds its own lib64 without it.
      LD_LIBRARY_PATH="$(printf '%s' "''${LD_LIBRARY_PATH:-}" | tr ':' '\n' | grep -v '/android-sdk/' | paste -sd: -)"
      export LD_LIBRARY_PATH
      echo "Android: emulator:start, flutter:android, release android"
    else
      echo "Android SDK off -- enable it with a devenv.local.nix containing { android.enable = true; }"
    fi
  '';

  enterTest = ''
    test:all
  '';

  # See full reference at https://devenv.sh/reference/options/
}
