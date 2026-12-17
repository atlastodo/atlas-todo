#!/usr/bin/env bash
# Regenerates the pins the flake's Flutter builds (nix/packages/flutter-app.nix) read, from what
# the app's own files pin:
#   nix/pubspec.lock.json  apps/flutter/pubspec.lock as JSON (nixpkgs' buildFlutterApplication
#                          reads it; Nix has no YAML reader)
#   nix/git-hashes.json    the fixed-output hash of each git dependency (core's Dart packages,
#                          at the tag pubspec.lock resolved)
#   nix/core.json          the core release pubspec.yaml pins and the sha256 of its Linux and web
#                          archives (from the release's SHA256SUMS.txt)
#   nix/fallback-fonts.json  N-14d: the web engine's fallback fonts in the flake's Flutter, each
#                          font's path under fonts.gstatic.com/s/ to its sha256. A path names the
#                          font's version, so a locked hash is kept and only new fonts download.
# `--check` only verifies nix/pubspec.lock.json and nix/core.json's version against pubspec.yaml,
# and that nix/fallback-fonts.json locks exactly the flake Flutter's fonts (offline; `lint`).
# Run after a pubspec.lock, core pin or Flutter change (deps:update and version:bump do).
# Usage: scripts/nix-locks.sh [--check]     (needs nix; the rest of the tools come through it)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
run() { nix run --inputs-from "$root" "nixpkgs#$1" -- "${@:2}"; }
# The fallback fonts the flake's Flutter asks for, sorted, one path a line.
flutter_sdk="$(nix build --inputs-from "$root" nixpkgs#flutter --no-link --print-out-paths)"
fonts="$(bash apps/flutter/tool/fallback_fonts.sh --list "$flutter_sdk")"
locked_fonts() { run jq -r 'keys[]' nix/fallback-fonts.json 2>/dev/null | LC_ALL=C sort; }

tag="$(awk '/^  atlas_client:/{f=1} f && /ref:/{print $2; exit}' apps/flutter/pubspec.yaml)"
version="${tag#v}"
lock_json="$(run yq-go -o json '.' apps/flutter/pubspec.lock)"
if [ "${1:-}" = --check ]; then
  [ "$lock_json" = "$(cat nix/pubspec.lock.json)" ] ||
    { echo "nix/pubspec.lock.json is stale: run scripts/nix-locks.sh" >&2; exit 1; }
  core_ver="$(run jq -r .version nix/core.json)"
  [ -n "$version" ] && [ "$core_ver" = "$version" ] ||
    { echo "nix/core.json ($core_ver) does not match apps/flutter/pubspec.yaml ($version): run scripts/nix-locks.sh" >&2; exit 1; }
  [ "$fonts" = "$(locked_fonts)" ] ||
    { echo "nix/fallback-fonts.json does not lock the fonts this Flutter asks for: run scripts/nix-locks.sh" >&2; exit 1; }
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
# Fallback fonts (N-14d): keep the hash of every font still asked for, fetch and hash the new ones.
declare -A known=()
if run jq -e 'to_entries | all(.key | contains("/"))' nix/fallback-fonts.json >/dev/null 2>&1; then
  while IFS=$'\t' read -r path hash; do known[$path]=$hash; done \
    < <(run jq -r 'to_entries[] | [.key, .value] | @tsv' nix/fallback-fonts.json)
fi
new_fonts=()
while read -r path; do [ -n "${known[$path]:-}" ] || new_fonts+=("$path"); done <<<"$fonts"
if [ "${#new_fonts[@]}" -gt 0 ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  # shellcheck disable=SC2016 # expanded by the inner shell
  printf '%s\n' "${new_fonts[@]}" | xargs -P 8 -I{} sh -c \
    'mkdir -p "$(dirname "$2/$1")" && curl -fsSL --retry 5 --retry-all-errors -o "$2/$1" "https://fonts.gstatic.com/s/$1"' _ {} "$tmp"
  mapfile -t new_hashes < <(cd "$tmp" && nix hash file "${new_fonts[@]}")
  for i in "${!new_fonts[@]}"; do known[${new_fonts[$i]}]=${new_hashes[$i]}; done
fi
while read -r path; do printf '%s\t%s\n' "$path" "${known[$path]}"; done <<<"$fonts" |
  run jq -RnS '[inputs | split("\t") | {(.[0]): .[1]}] | add' >nix/fallback-fonts.json
echo "nix/pubspec.lock.json, nix/git-hashes.json, nix/core.json (core $version) and" \
  "nix/fallback-fonts.json (${#new_fonts[@]} new of $(wc -l <<<"$fonts") fonts) updated"
