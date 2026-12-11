#!/usr/bin/env bash
# Refreshes every dependency Dependabot can't reach, so nothing sits on an old version:
#   flake.lock and devenv.lock (nixpkgs, shared by the two: Flutter, Rust, Node, …); the core pin
#   (pubspec.yaml's git `ref:`, the CLI's atlas-client tag, the server image and the docs); each Dart
#   app's pubspec.lock; Cargo.lock; and the flake's Flutter pins (scripts/nix-locks.sh). Steps for
#   files the repo doesn't have are skipped. Run by `.github/workflows/deps-refresh.yml` weekly, or
#   locally as `deps:update`.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

step() { printf '\n==> %s\n' "$*"; }
have() { type -P "$1" >/dev/null; }
devenv() { if have devenv; then command devenv "$@"; else nix run nixpkgs#devenv -- "$@"; fi; }

# flake.lock first: devenv.yaml follows the flake's nixpkgs, so `devenv update` copies the new pin.
if [[ -f flake.lock ]]; then
  step "flake.lock"
  nix flake update
fi

if [[ -f devenv.lock ]]; then
  step "devenv.lock"
  devenv update
fi

# The core release the app builds on is pinned at one exact version across pubspec.yaml's git
# `ref:`, CI's server image, the CLI's atlas-client tag, devenv and the docs, so it moves here,
# everywhere at once, rather than through Dependabot. It follows the newest core release, rc or
# stable.
core_old="$(awk '/^  atlas_client:/{f=1} f && /ref: v/{sub(/^v/, "", $2); print $2; exit}' $(git ls-files '*pubspec.yaml') 2>/dev/null)" || true
core_new=""
if [[ -n "$core_old" ]]; then
  # The newest release of atlastodo/atlas, prereleases included (the API lists newest first).
  core_new="$(gh api 'repos/atlastodo/atlas/releases?per_page=20' --jq '[.[] | select(.draft | not)][0].tag_name' | sed 's/^v//')"
fi
if [[ -n "$core_old" && -n "$core_new" ]]; then
  step "Atlas core"
  if [[ "$core_new" != "$core_old" ]]; then
    echo "core $core_old -> $core_new"
    mapfile -t files < <(git grep -lF "$core_old" -- ':!RELEASE_NOTES.md' ':!*pubspec.lock' ':!nix/*.json')
    sed -i -E "/atlastodo|atlas:|atlas_|CORE_VERSION|[Cc]ore|ref: v|tag = \"v/s/(^|[^0-9.])${core_old//./\\.}([^0-9A-Za-z.-]|$)/\1${core_new}\2/g" "${files[@]}"
  else
    echo "core stays at $core_old"
  fi
fi

# Each Dart app's pub dependencies (an app commits pubspec.lock; the libraries in dart/ don't).
while read -r lock; do
  dir="$(dirname "$lock")"
  step "Dart packages in $dir"
  if grep -qE '^\s+sdk: flutter' "$dir/pubspec.yaml"; then
    (cd "$dir" && flutter pub upgrade)
  else
    (cd "$dir" && dart pub upgrade)
  fi
done < <(git ls-files '*pubspec.lock')

if [[ -f Cargo.lock ]]; then
  step "Cargo.lock"
  cargo update
fi

# The flake's Flutter pins (pubspec.lock as JSON, the git dependencies' hashes, the core archives).
if [[ -f scripts/nix-locks.sh ]]; then
  step "nix/ Flutter pins"
  bash scripts/nix-locks.sh
fi

step "Changed"
git status --short
