#!/usr/bin/env bash
# N-12b: adds Atlas Todo to this user's launcher, pointing at the folder this script is in (where
# the release tarball was unpacked): the desktop entry under ~/.local/share/applications, the
# globe icons under ~/.local/share/icons. Run it again after moving the folder.
# Usage: ./install-desktop-entry.sh [--remove]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
id=dev.sejder.atlastodo
entry="$data/applications/$id.desktop"
png="$data/icons/hicolor/512x512/apps/$id.png"
svg="$data/icons/hicolor/scalable/apps/$id.svg"

refresh() {
  command -v update-desktop-database >/dev/null && update-desktop-database -q "$data/applications" || true
  command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -qtf "$data/icons/hicolor" || true
}

if [ "${1:-}" = "--remove" ]; then
  rm -f "$entry" "$png" "$svg"
  refresh
  echo "Removed Atlas Todo from the launcher."
  exit 0
fi

# The Exec line quotes the path as the Desktop Entry spec asks: within quotes, \ " ` $ take a
# backslash, which the string escaping then doubles; a literal % is %%.
exec_path="$(printf '%s' "$here/atlas_todo" | sed -e 's/\\/\\\\\\\\/g' -e 's/["`$]/\\\\&/g' -e 's/%/%%/g')"

install -Dm644 "$here/share/icons/hicolor/512x512/apps/$id.png" "$png"
install -Dm644 "$here/share/icons/hicolor/scalable/apps/$id.svg" "$svg"
mkdir -p "$(dirname "$entry")"
sed "s|^Exec=.*|Exec=\"$(printf '%s' "$exec_path" | sed 's/[\\|&]/\\&/g')\"|" \
  "$here/share/applications/$id.desktop" >"$entry.part"
mv "$entry.part" "$entry"
refresh
echo "Added Atlas Todo to the launcher ($entry)."
