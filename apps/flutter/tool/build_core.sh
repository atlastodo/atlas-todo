#!/usr/bin/env bash
# Puts the Rust client core (atlas-bridge) where the Flutter app loads it:
#   native/linux-x64/libatlas_bridge.so              flutter test, Linux desktop (release.sh copies
#                                                    it into the bundle's lib/)
#   android/app/src/main/jniLibs/<abi>/…so           Android
#   web/core/atlas_bridge.js + atlas_bridge_bg.wasm  the web build (index.html loads it)
# By default from the core release this app pins (the `ref: vX.Y.Z` of atlas_client in
# pubspec.yaml): its atlas-core-X.Y.Z-<target>.tar.gz assets, checked against the release's
# SHA256SUMS.txt. With --from-source, built from a core checkout instead (ATLAS_CORE_DIR, default
# ../../../atlas, through its scripts/build-core-binaries.sh): needs Rust, and per target
# cargo-ndk and the NDK, or wasm-bindgen and wasm-opt. With ATLAS_CORE_ASSETS=<dir>, from archives
# already there (as the Nix build has them).
# Usage: build-core [--from-source] [linux] [android] [web]   (all three by default)
set -euo pipefail
app="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(cd "$app/../.." && pwd)"
from_source=false
if [ "${1:-}" = --from-source ]; then from_source=true; shift; fi
targets=("$@")
[ ${#targets[@]} -eq 0 ] && targets=(linux android web)

tag="$(awk '/^  atlas_client:/{f=1} f && /ref:/{print $2; exit}' "$app/pubspec.yaml")"
[[ "$tag" =~ ^v[0-9] ]] || { echo "build-core: no core tag in pubspec.yaml (atlas_client ref)" >&2; exit 1; }
version="${tag#v}"
asset() { case "$1" in linux) echo "atlas-core-$version-linux-x86_64.tar.gz" ;; *) echo "atlas-core-$version-$1.tar.gz" ;; esac; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
assets="${ATLAS_CORE_ASSETS:-}"
if $from_source; then
  core="${ATLAS_CORE_DIR:-$repo/../atlas}"
  for t in "${targets[@]}"; do bash "$core/scripts/build-core-binaries.sh" "$work" "$t"; done
  # A checkout's version need not be the pinned one: take whatever it built.
  for t in "${targets[@]}"; do
    suffix="$(asset "$t")"; suffix="${suffix#atlas-core-"$version"}"
    dst="$work/$(asset "$t")"
    src=("$work"/atlas-core-*"$suffix")
    [ "${#src[@]}" -eq 1 ] && [ -e "${src[0]}" ] || { echo "build-core: expected one archive matching atlas-core-*$suffix" >&2; exit 1; }
    [ "${src[0]}" = "$dst" ] || mv "${src[0]}" "$dst"
  done
  assets="$work"
elif [ -z "$assets" ]; then
  base="https://github.com/atlastodo/atlas/releases/download/$tag"
  curl -fsSL --retry 3 -o "$work/SHA256SUMS.txt" "$base/SHA256SUMS.txt"
  for t in "${targets[@]}"; do
    curl -fsSL --retry 3 -o "$work/$(asset "$t")" "$base/$(asset "$t")"
    (cd "$work" && grep -E "  $(asset "$t")\$" SHA256SUMS.txt | sha256sum -c --quiet -) ||
      { echo "build-core: $(asset "$t") does not match the release's SHA256SUMS.txt" >&2; exit 1; }
  done
  assets="$work"
fi

for t in "${targets[@]}"; do
  x="$work/x-$t"
  mkdir -p "$x"
  tar -xzf "$assets/$(asset "$t")" -C "$x"
  case "$t" in
    linux) mkdir -p "$app/native/linux-x64" && cp "$x/libatlas_bridge.so" "$app/native/linux-x64/" ;;
    android)
      rm -rf "$app/android/app/src/main/jniLibs"
      mkdir -p "$app/android/app/src/main/jniLibs"
      cp -r "$x/jniLibs/." "$app/android/app/src/main/jniLibs/"
      ;;
    web) mkdir -p "$app/web/core" && cp "$x/atlas_bridge.js" "$x/atlas_bridge_bg.wasm" "$app/web/core/" ;;
    *) echo "unknown target $t (linux, android, web)" >&2; exit 2 ;;
  esac
  echo "core ($t) $($from_source && echo "from ${ATLAS_CORE_DIR:-$repo/../atlas}" || echo "$tag")"
done
