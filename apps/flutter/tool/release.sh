#!/usr/bin/env bash
# Builds a release asset of the Flutter app into OUT_DIR (default <repo>/dist), as release.yml
# does, with the client core from the core release pubspec.yaml pins (tool/build_core.sh):
#   android  atlas-todo-X.Y.Z.apk and atlas-todo-X.Y.Z.aab, signed with the upload key when
#            ANDROID_KEYSTORE (a path), ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS and
#            ANDROID_KEY_PASSWORD are set (android/app/build.gradle.kts), else with the debug key
#   linux    atlas-todo-X.Y.Z-linux-x86_64.tar.gz: one directory, atlas-todo-X.Y.Z/, holding the
#            Flutter bundle (atlas_todo, lib/ with libatlas_bridge.so, data/), the desktop entry
#            and icons (share/) and install-desktop-entry.sh, which adds them to the launcher
#   web      atlas-todo-web-X.Y.Z.tar.gz (+ .sha256, `sha256sum` format): one directory,
#            atlas-todo-web-X.Y.Z/, whose contents are a server's static dir (STATIC_DIR, what
#            the server image serves). The app talks to the API on the page's origin.
# X.Y.Z is pubspec.yaml's version (version:bump sets it). ATLAS_SERVER, when set, is the server
# the sign-in screen suggests (`--dart-define`); unset, the web build suggests its own origin and
# the others none. The archives are reproducible for a given build (sorted entries, fixed owner
# and mtime, no gzip timestamp).
# Usage: release <android|linux|web> [OUT_DIR]
set -euo pipefail
app="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(cd "$app/../.." && pwd)"
target="${1:?usage: release <android|linux|web> [OUT_DIR]}"
out="${2:-$repo/dist}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
version="$(sed -nE 's/^version: ([^+]+)\+[0-9]+$/\1/p' "$app/pubspec.yaml")"
[ -n "$version" ] || { echo "release: no version X.Y.Z+CODE in pubspec.yaml" >&2; exit 1; }
epoch="${SOURCE_DATE_EPOCH:-$(git -C "$repo" log -1 --format=%ct 2>/dev/null || echo 0)}"
defines=()
[ -n "${ATLAS_SERVER:-}" ] && defines+=("--dart-define=ATLAS_SERVER=$ATLAS_SERVER")

pack() { # pack ARCHIVE PARENT DIRNAME
  tar -C "$2" --sort=name --mtime="@$epoch" --owner=0 --group=0 --numeric-owner --format=gnu -cf - "$3" |
    gzip -9n >"$out/$1"
  echo "$out/$1"
}

cd "$app"
bash tool/build_core.sh "$target"
flutter pub get
case "$target" in
  android)
    flutter build apk --release "${defines[@]}"
    flutter build appbundle --release "${defines[@]}"
    cp build/app/outputs/flutter-apk/app-release.apk "$out/atlas-todo-$version.apk"
    cp build/app/outputs/bundle/release/app-release.aab "$out/atlas-todo-$version.aab"
    ls -l "$out/atlas-todo-$version.apk" "$out/atlas-todo-$version.aab"
    ;;
  linux)
    flutter build linux --release "${defines[@]}"
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    cp -r build/linux/x64/release/bundle "$stage/atlas-todo-$version"
    cp "$repo/LICENSE" "$stage/atlas-todo-$version/"
    # N-12b: the desktop entry, its icons and the script that installs them for the user.
    b="$stage/atlas-todo-$version"
    install -Dm755 linux/packaging/install-desktop-entry.sh "$b/install-desktop-entry.sh"
    install -Dm644 linux/packaging/dev.sejder.atlastodo.desktop "$b/share/applications/dev.sejder.atlastodo.desktop"
    install -Dm644 web/icons/Icon-512.png "$b/share/icons/hicolor/512x512/apps/dev.sejder.atlastodo.png"
    install -Dm644 web/favicon.svg "$b/share/icons/hicolor/scalable/apps/dev.sejder.atlastodo.svg"
    [ -f "$stage/atlas-todo-$version/lib/libatlas_bridge.so" ] || { echo "release: the bundle lacks libatlas_bridge.so" >&2; exit 1; }
    pack "atlas-todo-$version-linux-x86_64.tar.gz" "$stage" "atlas-todo-$version"
    ;;
  web)
    # N-14: CanvasKit from this build, not Google's CDN (the server's CSP allows only itself).
    flutter build web --release --base-href / --no-web-resources-cdn "${defines[@]}"
    # N-14: the fallback fonts from this build too, not Google's font CDN.
    sdk="${FLUTTER_ROOT:-$(cd "$(dirname "$(readlink -f "$(command -v flutter)")")/.." && pwd)}"
    bash "$app/tool/fallback_fonts.sh" "$sdk" build/web/fonts/fallback
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    cp -r build/web "$stage/atlas-todo-web-$version"
    # What a local tool left in web/ (git-ignored: an Android SDK's local.properties, an
    # emulator's .android/) is not the app's: it stays out. The client core (web/core/) ships.
    while IFS= read -r p; do
      [ "$p" = core ] || rm -rf "${stage:?}/atlas-todo-web-$version/$p"
    done < <(cd web && git ls-files --others --ignored --exclude-standard --directory . | sed 's#/$##')
    cp "$repo/LICENSE" "$stage/atlas-todo-web-$version/"
    # N-14c: brotli and gzip copies the server sends to browsers that take them.
    node "$app/tool/precompress.mjs" "$stage/atlas-todo-web-$version"
    pack "atlas-todo-web-$version.tar.gz" "$stage" "atlas-todo-web-$version"
    (cd "$out" && sha256sum "atlas-todo-web-$version.tar.gz" >"atlas-todo-web-$version.tar.gz.sha256")
    ;;
  *) echo "unknown target $target (android, linux, web)" >&2; exit 2 ;;
esac
