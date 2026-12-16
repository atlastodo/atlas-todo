#!/usr/bin/env bash
# N-14 (spec/navigation.md): the fallback fonts Flutter's web engine loads for text Inter lacks
# (emoji, symbols, CJK and other scripts), downloaded at build time so the app serves them itself
# (fontFallbackBaseUrl "fonts/fallback/" in web/flutter_bootstrap.js) and a user's text never
# reaches Google. The list is the engine's own, from the Flutter SDK that builds the app, so it
# matches what that engine asks for.
# Usage: fallback_fonts.sh FLUTTER_SDK DEST   (DEST/<font path> for each font in the list)
set -euo pipefail
sdk="${1:?usage: fallback_fonts.sh FLUTTER_SDK DEST}"
dest="${2:?usage: fallback_fonts.sh FLUTTER_SDK DEST}"
data="$sdk/bin/cache/flutter_web_sdk/lib/_engine/engine/font_fallback_data.dart"
[ -f "$data" ] || { echo "fallback_fonts: no $data (build for the web once first)" >&2; exit 1; }
base="https://fonts.gstatic.com/s/"
mkdir -p "$dest"
list="$(grep -oE "'[a-z0-9]+/v[0-9]+/[^']+'" "$data" | tr -d "'" | sort -u)"
[ -n "$list" ] || { echo "fallback_fonts: no fonts listed in $data" >&2; exit 1; }
# shellcheck disable=SC2016 # expanded by the inner shell
printf '%s\n' "$list" | xargs -P 8 -I{} sh -c \
  'mkdir -p "$(dirname "$2/$1")" && curl -fsSL --retry 5 --retry-all-errors -o "$2/$1" "$3$1"' _ {} "$dest" "$base"
echo "fallback_fonts: $(printf '%s\n' "$list" | wc -l) fonts in $dest"
