#!/usr/bin/env bash
# Installs or updates AnkiGate for the current user (no root needed):
#   ~/.local/share/anki_gate                      the app, its gate and this script
#   ~/.local/share/applications/…anki_gate.desktop launcher entry
#
#   curl -fsSL https://github.com/puzzle4286-svg/AnkiGate/releases/latest/download/install.sh | bash
#
# downloads and installs the latest release; run it again to update. AnkiGate runs the
# installed copy itself when you press Update in the app. It also installs a release
# you unpacked yourself (run it from that folder), or your own build when run from
# linux/packaging after tool/build_linux.sh.
#
# ANKIGATE_TARBALL=/path/to/anki_gate-linux-x64.tar.gz installs that file instead of
# downloading. Uninstall with: ./install.sh --uninstall (add --purge to also remove
# your settings).
set -euo pipefail

repo="puzzle4286-svg/AnkiGate"
here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
dest="$data/anki_gate"
id="io.github.puzzle4286svg.anki_gate"

stop_gate() {
  # A Dart program's process name is "dart:…", so match on its path instead.
  pkill -TERM -f "/anki_gate_daemon( |$)" 2>/dev/null || true
  sleep 0.5
}

uninstall=""
purge=""
for arg in "$@"; do
  case "$arg" in
    --uninstall) uninstall=1 ;;
    --purge) uninstall=1 purge=1 ;;
    *)
      echo "Unknown option: $arg (use --uninstall, or --uninstall --purge)" >&2
      exit 2
      ;;
  esac
done

if [[ -n "$uninstall" ]]; then
  stop_gate
  rm -rf "$dest"
  rm -f "$data/applications/$id.desktop" "$config/autostart/$id.daemon.desktop" \
    "$data"/icons/hicolor/*/apps/"$id".png "$data/icons/hicolor/scalable/apps/$id.svg"
  gnome-extensions disable anki-gate@puzzle4286svg.github.io 2>/dev/null || true
  rm -rf "$data/gnome-shell/extensions/anki-gate@puzzle4286svg.github.io"
  # What the user chose: gate settings, the gate's state, and the app's look (theme),
  # which Flutter keeps under the app id.
  kept=("$config/anki_gate" "${XDG_STATE_HOME:-$HOME/.local/state}/anki_gate" "$data/$id")
  if [[ -n "$purge" ]]; then
    rm -rf "${kept[@]}"
    echo "AnkiGate removed, with its settings."
  else
    echo "AnkiGate removed. Your settings are kept in:"
    printf '  %s\n' "${kept[@]}"
    echo "Run with --uninstall --purge to remove them too."
  fi
  exit 0
fi

# Where the app to install is: an unpacked release has it in ./bundle; in the source
# tree (linux/packaging) it is the output of tool/build_linux.sh. Otherwise (piped from
# curl, or the copy installed in ~/.local/share/anki_gate) the latest release is
# downloaded and its own install.sh does the rest.
bundle=""
if [[ -d "$here/bundle" && -z "${ANKIGATE_TARBALL:-}" ]]; then
  bundle="$here/bundle"
elif [[ "$here" == */linux/packaging && -z "${ANKIGATE_TARBALL:-}" ]]; then
  bundle="$here/../../build/linux/x64/release/bundle"
  if [[ ! -x "$bundle/anki_gate_daemon" ]]; then
    echo "AnkiGate isn't built yet. Run ./tool/build_linux.sh in the project folder first." >&2
    exit 1
  fi
fi

if [[ -z "$bundle" ]]; then
  case "$(uname -m)" in
    x86_64 | amd64) arch=x64 ;;
    *)
      echo "Sorry, there is no AnkiGate download for $(uname -m) yet." >&2
      exit 1
      ;;
  esac
  name="anki_gate-linux-$arch.tar.gz"
  mkdir -p "$data"
  work="$(mktemp -d "$data/.anki_gate-new.XXXXXX")"
  trap 'rm -rf "$work"' EXIT
  if [[ -n "${ANKIGATE_TARBALL:-}" ]]; then
    cp "$ANKIGATE_TARBALL" "$work/$name"
  else
    url="https://github.com/$repo/releases/latest/download"
    echo "Downloading AnkiGate…"
    curl -fsSL -o "$work/$name" "$url/$name"
    curl -fsSL -o "$work/$name.sha256" "$url/$name.sha256"
    (cd "$work" && sha256sum --quiet -c "$name.sha256") || {
      echo "The download is damaged (checksum mismatch). Try again." >&2
      exit 1
    }
  fi
  tar -xzf "$work/$name" -C "$work"
  if [[ ! -d "$work/anki_gate/bundle" ]]; then
    echo "The download doesn't contain AnkiGate. Try again later." >&2
    exit 1
  fi
  # The release's own installer installs its ./bundle (without the variable, it
  # can't download again). Run as a child, not exec, so the download is cleaned up
  # afterwards; replacing $dest, where this script may live, is safe: bash keeps
  # reading the removed file.
  env -u ANKIGATE_TARBALL bash "$work/anki_gate/install.sh"
  exit $?
fi

bundle="$(cd "$bundle" && pwd)"
stop_gate
rm -rf "$dest"
mkdir -p "$dest" "$data/applications" "$data/icons/hicolor/scalable/apps"
cp -r "$bundle/." "$dest/"
# Kept with the app, so the app can update itself by running it again.
cp "$here/install.sh" "$dest/install.sh"
# The icon as SVG plus a PNG per size, so it is drawn smoothly at every size.
cp "$here/$id.svg" "$data/icons/hicolor/scalable/apps/$id.svg"
for png in "$here"/icons/*.png; do
  size="$(basename "$png" .png)"
  mkdir -p "$data/icons/hicolor/${size}x${size}/apps"
  cp "$png" "$data/icons/hicolor/${size}x${size}/apps/$id.png"
done
sed "s|@BIN@|$dest/anki_gate|" "$here/$id.desktop" > "$data/applications/$id.desktop"
# Blocking is on from the start: installing AnkiGate is the go-ahead, as pressing
# "Turn on blocking" in the app was before.
#
# On GNOME the gate needs AnkiGate's Shell extension to see which window you open.
# GNOME loads a new or updated extension only at the next login (on Wayland), so it is
# also put on the enabled list directly.
uuid="anki-gate@puzzle4286svg.github.io"
ext="$data/gnome-shell/extensions/$uuid"
relogin=""
if [[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* ]]; then
  mkdir -p "$ext"
  cp -r "$bundle/gnome-extension/$uuid/." "$ext/"
  if ! gnome-extensions enable "$uuid" 2>/dev/null; then
    enabled="$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null || echo "@as []")"
    if [[ "$enabled" != *"'$uuid'"* ]]; then
      list="${enabled#@as }"
      if [[ "$list" == "[]" ]]; then list="['$uuid']"; else list="${list%]}, '$uuid']"; fi
      gsettings set org.gnome.shell enabled-extensions "$list" 2>/dev/null || true
    fi
  fi
  # Not running yet: GNOME loads it at the next login.
  if ! gdbus introspect --session --dest org.gnome.Shell \
    --object-path /io/github/puzzle4286svg/AnkiGate >/dev/null 2>&1; then
    relogin=1
  fi
fi
# Start the gate at every login, and now.
autostart="$config/autostart/$id.daemon.desktop"
mkdir -p "$(dirname "$autostart")"
printf '%s\n' \
  "[Desktop Entry]" \
  "Type=Application" \
  "Name=AnkiGate gate" \
  "Comment=Blocks apps until you have answered your Anki cards" \
  "Exec=\"$dest/anki_gate_daemon\"" \
  "Icon=$id" \
  "NoDisplay=true" \
  "X-GNOME-Autostart-enabled=true" > "$autostart"
setsid "$dest/anki_gate_daemon" >/dev/null 2>&1 < /dev/null &
update-desktop-database "$data/applications" 2>/dev/null || true
if [[ -f "$data/icons/hicolor/icon-theme.cache" ]]; then
  gtk-update-icon-cache -q -t "$data/icons/hicolor" 2>/dev/null || true
fi
echo "AnkiGate is installed and blocking is on. Open it from your app launcher to"
echo "choose your deck and the apps to block."
if [[ -n "$relogin" ]]; then
  echo "Log out and back in once, so GNOME loads AnkiGate's window tracking. Until then"
  echo "nothing is blocked."
fi
