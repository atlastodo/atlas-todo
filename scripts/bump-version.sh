#!/usr/bin/env bash
#
# Bump the app's version across EVERY manifest in lockstep (the Flutter app's pubspec.yaml, as
# `version: X.Y.Z+CODE`, and the CLI's Cargo workspace with its crates in Cargo.lock), ensuring all
# manifests stay synchronized with the release tag. The core (its Dart packages and atlas-client)
# is pinned to a core release by tag and has its own version line: this never touches it.
#
# Usage:
#   scripts/bump-version.sh [options] <x.y.z>     # set an explicit version
#   scripts/bump-version.sh [options] <x.y.z-rc.N> # set a pre-release (cut on the dev branch)
#   scripts/bump-version.sh [options] patch       # bump the patch component (x.y.Z -> x.y.Z+1)
#   scripts/bump-version.sh [options] minor       # bump the minor  (x.Y.z -> x.Y+1.0)
#   scripts/bump-version.sh [options] major       # bump the major  (X.y.z -> X+1.0.0)
#
# patch/minor/major need a stable current version; from an rc, name the version (x.y.z-rc.N+1, or
# x.y.z to promote). Only x.y.z and x.y.z-rc.N are accepted. Android's versionCode is derived from
# the version by scripts/version-code.mjs (it always grows, rc or stable); the version string itself
# (-rc.N and all) is the Android versionName, which accepts it.
#
# Options:
#   --no-notes   don't regenerate RELEASE_NOTES.md
#
# Re-running with the current version only verifies that every manifest agrees; it leaves
# RELEASE_NOTES.md alone, so reviewed notes are never overwritten.
#
# After running: review `git diff` (the regenerated RELEASE_NOTES.md is part of it -- it becomes
# the release notes for the tag), commit as `chore(release): vX.Y.Z`, then tag `vX.Y.Z` to release.
#
# Needs only bash and node (no GNU sed, no python), so it runs the same on Linux and macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

NOTES=1
ARG=""
for a in "$@"; do
  case "$a" in
    --no-notes) NOTES=0 ;;
    -*) echo "error: unknown option '$a'" >&2; exit 2 ;;
    *) ARG="$a" ;;
  esac
done
[[ -n "$ARG" ]] || { echo "usage: bump-version.sh [--no-notes] <x.y.z|x.y.z-rc.N|patch|minor|major>" >&2; exit 2; }

OLD="$(sed -nE 's/^version = "(.*)"$/\1/p' Cargo.toml | head -1)"
RELEASE_RE='^[0-9]+\.[0-9]+\.[0-9]+(-rc\.[1-9][0-9]*)?$'
[[ "$OLD" =~ $RELEASE_RE ]] || { echo "error: Cargo.toml's version is not x.y.z or x.y.z-rc.N: '$OLD'"; exit 1; }
if [[ "$ARG" =~ ^(patch|minor|major)$ && "$OLD" == *-* ]]; then
  echo "error: '$ARG' needs a stable current version ($OLD is a pre-release); give the version explicitly." >&2
  exit 2
fi
IFS=. read -r MAJOR MINOR PATCH <<<"$OLD"
case "$ARG" in
  patch) NEW="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  minor) NEW="$MAJOR.$((MINOR + 1)).0" ;;
  major) NEW="$((MAJOR + 1)).0.0" ;;
  *) NEW="$ARG" ;;
esac

[[ "$NEW" =~ $RELEASE_RE ]] || { echo "error: version must be x.y.z or x.y.z-rc.N, got '$NEW'"; exit 1; }
# Fails (set -e) when the version is out of range for the versionCode scheme.
VERSION_CODE="$(node "$ROOT/scripts/version-code.mjs" "$NEW")"
# "Already at X" still falls through to the verification below rather than exiting: Cargo.toml
# agreeing says nothing about the others, and a manifest quietly drifting out of step is
# the failure this script exists to prevent. Re-running with the current version is the way to check.
if [[ "$OLD" == "$NEW" ]]; then
  echo "Already at $NEW -- verifying the other manifests agree."
else
  echo "Bumping $OLD -> $NEW"
fi

# Rewrite and verify in one node pass. Edits are textual (exact-match replacements) so every file
# keeps its formatting; nothing is round-tripped through a JSON serializer.
node - "$OLD" "$NEW" "$VERSION_CODE" <<'JS'
const fs = require("fs");
const [OLD, NEW, VERSION_CODE] = process.argv.slice(2);
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const read = (f) => fs.readFileSync(f, "utf8");
const edit = (f, fn) => {
  const before = read(f);
  const after = fn(before);
  if (after !== before) fs.writeFileSync(f, after);
};

if (OLD !== NEW) {
  // The Flutter app (apps/flutter): pubspec's `version: X.Y.Z+CODE`, the Android versionName and
  // versionCode. Every new version needs a higher code (stores reject a reused or lower one):
  // derived from the version, see scripts/version-code.mjs.
  edit("apps/flutter/pubspec.yaml", (s) => s.replace(/^version: .*$/m, `version: ${NEW}+${VERSION_CODE}`));
  // The CLI's Cargo workspace version -- line-anchored so dependency pins are left alone -- and its
  // crates in Cargo.lock (only atlas-todo-*: core's atlas-* crates there have core's version).
  edit("Cargo.toml", (s) =>
    s.replace(new RegExp(`^version = "${esc(OLD)}"`, "m"), `version = "${NEW}"`),
  );
  edit("Cargo.lock", (s) =>
    s.replace(
      new RegExp(`(name = "atlas-todo-[a-z]+"\\nversion = )"${esc(OLD)}"`, "g"),
      `$1"${NEW}"`,
    ),
  );
}

// Verify by asserting every manifest now *equals* the new version, rather than grepping for
// leftover copies of the old one: that catches a manifest that silently drifted to some *other*
// version.
console.log(`Done. Verifying every manifest is at ${NEW}:`);
let failed = false;
const check = (label, actual) => {
  const ok = actual === NEW;
  if (!ok) failed = true;
  console.log(`  ${ok ? "ok  " : "FAIL"} ${label.padEnd(34)} ${actual}${ok ? "" : ` (expected ${NEW})`}`);
};
check("Cargo.toml", (read("Cargo.toml").match(/^version = "(.*)"$/m) ?? [])[1] ?? "");
for (const [, name, ver] of read("Cargo.lock").matchAll(/name = "(atlas-todo-[^"]+)"\nversion = "([^"]+)"/g))
  check(`Cargo.lock ${name}`, ver);
check("apps/flutter/pubspec.yaml", (read("apps/flutter/pubspec.yaml").match(/^version: ([^+\n]*)/m) ?? [])[1] ?? "");
// (Not when merely verifying: v0.1.3 and older carry the legacy +1 codes.)
if (OLD !== NEW) {
  const code = (read("apps/flutter/pubspec.yaml").match(/^version: [^+\n]*\+(\d+)$/m) ?? [])[1] ?? "";
  const ok = code === VERSION_CODE;
  if (!ok) failed = true;
  console.log(`  ${ok ? "ok  " : "FAIL"} ${"pubspec.yaml versionCode".padEnd(34)} ${code}${ok ? "" : ` (expected ${VERSION_CODE})`}`);
}
if (failed) {
  console.log(`WARNING: some manifests are not at ${NEW} -- see above.`);
  process.exit(1);
}
JS

# Regenerate the release notes from the commits since the previous release tag. They live in the
# chore(release) commit (review the diff!) and become the release notes for the tag.
if [[ "$NOTES" -eq 1 && "$OLD" != "$NEW" ]]; then
  echo ""
  echo ">> Regenerating release notes for v${NEW}..."
  bash "$ROOT/scripts/release-notes.sh" "$NEW"
fi
