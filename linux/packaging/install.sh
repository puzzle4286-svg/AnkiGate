#!/usr/bin/env bash
# Installs AnkiGate for the current user (no root needed):
#   ~/.local/share/anki_gate                      the app and its gate
#   ~/.local/share/applications/…anki_gate.desktop launcher entry
# Run from the unpacked release folder, or from linux/packaging after tool/build_linux.sh. Uninstall with: ./install.sh --uninstall
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# From an unpacked release the app is in ./bundle; from the source tree (linux/packaging)
# it is the build output of tool/build_linux.sh.
bundle="$here/bundle"
if [[ ! -d "$bundle" ]]; then
  bundle="$here/../../build/linux/x64/release/bundle"
  if [[ ! -x "$bundle/anki_gate_daemon" ]]; then
    echo "AnkiGate isn't built yet. Run ./tool/build_linux.sh in the project folder first," >&2
    echo "or run install.sh from an unpacked release download." >&2
    exit 1
  fi
fi
bundle="$(cd "$bundle" && pwd)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
dest="$data/anki_gate"
id="io.github.puzzle4286svg.anki_gate"

stop_gate() {
  # A Dart program's process name is "dart:…", so match on its path instead.
  pkill -TERM -f "/anki_gate_daemon( |$)" 2>/dev/null || true
  sleep 0.5
}

if [[ "${1:-}" == "--uninstall" ]]; then
  stop_gate
  rm -rf "$dest"
  rm -f "$data/applications/$id.desktop" "$config/autostart/$id.daemon.desktop" \
    "$data"/icons/hicolor/*/apps/"$id".png "$data/icons/hicolor/scalable/apps/$id.svg"
  gnome-extensions disable anki-gate@puzzle4286svg.github.io 2>/dev/null || true
  rm -rf "$data/gnome-shell/extensions/anki-gate@puzzle4286svg.github.io"
  echo "AnkiGate removed. Settings are kept in $config/anki_gate."
  exit 0
fi

stop_gate
rm -rf "$dest"
mkdir -p "$dest" "$data/applications" "$data/icons/hicolor/scalable/apps"
cp -r "$bundle/." "$dest/"
# The icon as SVG plus a PNG per size, so it is drawn smoothly at every size.
cp "$here/$id.svg" "$data/icons/hicolor/scalable/apps/$id.svg"
for png in "$here"/icons/*.png; do
  size="$(basename "$png" .png)"
  mkdir -p "$data/icons/hicolor/${size}x${size}/apps"
  cp "$png" "$data/icons/hicolor/${size}x${size}/apps/$id.png"
done
sed "s|@BIN@|$dest/anki_gate|" "$here/$id.desktop" > "$data/applications/$id.desktop"
# Update AnkiGate's GNOME Shell extension if it was installed before.
ext="$data/gnome-shell/extensions/anki-gate@puzzle4286svg.github.io"
if [[ -d "$ext" ]]; then
  cp -r "$bundle/gnome-extension/anki-gate@puzzle4286svg.github.io/." "$ext/"
fi
# Restart the gate if it was turned on before.
if [[ -f "$config/autostart/$id.daemon.desktop" ]]; then
  setsid "$dest/anki_gate_daemon" >/dev/null 2>&1 < /dev/null &
fi
update-desktop-database "$data/applications" 2>/dev/null || true
if [[ -f "$data/icons/hicolor/icon-theme.cache" ]]; then
  gtk-update-icon-cache -q -t "$data/icons/hicolor" 2>/dev/null || true
fi
echo "AnkiGate installed. Open it from your app launcher."
