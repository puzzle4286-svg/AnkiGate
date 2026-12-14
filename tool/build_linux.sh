#!/usr/bin/env bash
# Builds the Linux release: the Flutter app plus the gate daemon, packed with its
# installer into build/linux/dist/ (see the end of this script).
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')"
bundle="build/linux/x64/release/bundle"

flutter build linux --release
dart compile exe bin/anki_gate_daemon.dart -o "$bundle/anki_gate_daemon"
rm -rf "$bundle/gnome-extension"
cp -r linux/gnome-extension "$bundle/gnome-extension"

# Release files, with fixed names so .../releases/latest/download/<name> always works:
# the app packed with its installer, its checksum, and the installer on its own (for
# `curl … | bash`). Installed copies of AnkiGate look for the tarball to update.
dist="build/linux/dist"
stage="build/linux/stage/anki_gate"
rm -rf "$dist" "build/linux/stage"
mkdir -p "$dist" "$stage"
cp -r "$bundle" "$stage/bundle"
cp -r linux/packaging/install.sh linux/packaging/io.github.puzzle4286svg.anki_gate.desktop \
  linux/packaging/io.github.puzzle4286svg.anki_gate.svg linux/packaging/icons "$stage/"
name="anki_gate-linux-x64.tar.gz"
tar -C build/linux/stage -czf "$dist/$name" anki_gate
(cd "$dist" && sha256sum "$name" > "$name.sha256")
cp linux/packaging/install.sh "$dist/install.sh"
echo "Built AnkiGate $version for Linux in $dist: $(ls "$dist" | tr '\n' ' ')"
