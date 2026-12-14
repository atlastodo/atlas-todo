#!/usr/bin/env bash
# Regenerates the pins the flake's Flutter builds (nix/packages/flutter-app.nix) read, from what
# the app's own files pin:
#   nix/pubspec.lock.json  apps/flutter/pubspec.lock as JSON (nixpkgs' buildFlutterApplication
#                          reads it; Nix has no YAML reader)
#   nix/git-hashes.json    the fixed-output hash of each git dependency (core's Dart packages,
#                          at the tag pubspec.lock resolved)
#   nix/core.json          the core release pubspec.yaml pins and the sha256 of its Linux and web
#                          archives (from the release's SHA256SUMS.txt)
# `--check` only verifies nix/pubspec.lock.json and nix/core.json's version against pubspec.yaml
# (offline; `lint`).
# Run after a pubspec.lock or core pin change (deps:update and version:bump do).
# Usage: scripts/nix-locks.sh [--check]     (needs nix; the rest of the tools come through it)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
run() { nix run --inputs-from "$root" "nixpkgs#$1" -- "${@:2}"; }

tag="$(awk '/^  atlas_client:/{f=1} f && /ref:/{print $2; exit}' apps/flutter/pubspec.yaml)"
version="${tag#v}"
lock_json="$(run yq-go -o json '.' apps/flutter/pubspec.lock)"
if [ "${1:-}" = --check ]; then
  [ "$lock_json" = "$(cat nix/pubspec.lock.json)" ] ||
    { echo "nix/pubspec.lock.json is stale: run scripts/nix-locks.sh" >&2; exit 1; }
  core_ver="$(run jq -r .version nix/core.json)"
  [ -n "$version" ] && [ "$core_ver" = "$version" ] ||
    { echo "nix/core.json ($core_ver) does not match apps/flutter/pubspec.yaml ($version): run scripts/nix-locks.sh" >&2; exit 1; }
  exit 0
fi
printf '%s\n' "$lock_json" >nix/pubspec.lock.json

# Git dependencies: one fetch per url and resolved ref, its hash under each package's name.
hashes="{}"
while IFS=$'\t' read -r name url rev; do
  hash="$(run nix-prefetch-git --quiet --url "$url" --rev "$rev" | run jq -r .hash)"
  hashes="$(run jq -c --arg n "$name" --arg h "$hash" '. + {($n): $h}' <<<"$hashes")"
done < <(run jq -r '.packages | to_entries[] | select(.value.source == "git") |
  [.key, .value.description.url, .value.description."resolved-ref"] | @tsv' nix/pubspec.lock.json)
run jq -S . <<<"$hashes" >nix/git-hashes.json

sums="$(curl -fsSL "https://github.com/atlastodo/atlas/releases/download/$tag/SHA256SUMS.txt")"
sha() { awk -v f="atlas-core-$version-$1.tar.gz" '$2 == f { print $1 }' <<<"$sums"; }
linux="$(sha linux-x86_64)" web="$(sha web)"
[ -n "$linux" ] && [ -n "$web" ] || { echo "nix-locks: $tag's SHA256SUMS.txt lacks the core archives" >&2; exit 1; }
run jq -n --arg v "$version" --arg l "$linux" --arg w "$web" \
  '{version: $v, sha256: {"linux-x86_64": $l, web: $w}}' >nix/core.json
echo "nix/pubspec.lock.json, nix/git-hashes.json and nix/core.json (core $version) updated"
