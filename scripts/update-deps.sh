#!/usr/bin/env bash
# Refreshes every dependency Dependabot can't reach, so nothing sits on an old version:
#   flake.lock and devenv.lock (nixpkgs, shared by the two: Flutter, Rust, Node, …); the core pin
#   (Cargo.toml, apps/flutter/pubspec.yaml, docker/Dockerfile and nix/core.json); each Dart app's
#   pubspec.lock; Cargo.lock; and the flake's Flutter pins (scripts/nix-locks.sh). Steps for files
#   the repo doesn't have are skipped. Run by `.github/workflows/deps-refresh.yml` weekly, or
#   locally as `deps:update`. Pass `--core-only` to bump only the core pins and lockfiles without
#   upgrading flake/devenv or unrelated Dart/Cargo dependencies.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

core_only=false
case "${1:-}" in
  "") ;;
  --core-only) core_only=true ;;
  *) echo "usage: $0 [--core-only]" >&2; exit 2 ;;
esac

step() { printf '\n==> %s\n' "$*"; }
have() { type -P "$1" >/dev/null; }
devenv() { if have devenv; then command devenv "$@"; else nix run nixpkgs#devenv -- "$@"; fi; }

# flake.lock first: devenv.yaml follows the flake's nixpkgs, so `devenv update` copies the new pin.
if ! $core_only; then
  if [[ -f flake.lock ]]; then
    step "flake.lock"
    nix flake update
  fi

  if [[ -f devenv.lock ]]; then
    step "devenv.lock"
    devenv update
  fi
fi

# The core release the app builds on is pinned at one exact version across Cargo.toml,
# apps/flutter/pubspec.yaml, docker/Dockerfile and nix/core.json, so it moves here, everywhere at
# once, rather than through Dependabot. It follows the newest core release, rc or stable.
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
    old_re="${core_old//./\\.}"
    if [[ -f Cargo.toml ]]; then
      sed -i -E "/atlastodo\/atlas/s/tag = \"v${old_re}\"/tag = \"v${core_new}\"/g" Cargo.toml
    fi
    if [[ -f apps/flutter/pubspec.yaml ]]; then
      sed -i -E "s/^([[:space:]]*ref:[[:space:]]*)v${old_re}([^0-9A-Za-z.-]|$)/\1v${core_new}\2/" apps/flutter/pubspec.yaml
    fi
    if [[ -f docker/Dockerfile ]]; then
      sed -i -E "s/^(ARG ATLAS_IMAGE=[^[:space:]:]+:)${old_re}$/\1${core_new}/" docker/Dockerfile
    fi
  else
    echo "core stays at $core_old"
  fi
fi

# Each Dart app's pub dependencies (an app commits pubspec.lock; the libraries in dart/ don't).
while read -r lock; do
  dir="$(dirname "$lock")"
  if $core_only; then
    grep -qE '^\s+atlas_client:' "$dir/pubspec.yaml" || continue
    step "Dart packages in $dir (core pin only)"
    if grep -qE '^\s+sdk: flutter' "$dir/pubspec.yaml"; then
      (cd "$dir" && flutter pub get)
    else
      (cd "$dir" && dart pub get)
    fi
  else
    step "Dart packages in $dir"
    if grep -qE '^\s+sdk: flutter' "$dir/pubspec.yaml"; then
      (cd "$dir" && flutter pub upgrade)
    else
      (cd "$dir" && dart pub upgrade)
    fi
  fi
done < <(git ls-files '*pubspec.lock')

if [[ -f Cargo.lock ]]; then
  step "Cargo.lock"
  if $core_only; then
    cargo update --workspace
  else
    cargo update
  fi
fi

# The flake's Flutter pins (pubspec.lock as JSON, the git dependencies' hashes, the core archives).
if [[ -f scripts/nix-locks.sh ]]; then
  step "nix/ Flutter pins"
  bash scripts/nix-locks.sh
fi

step "Changed"
git status --short
