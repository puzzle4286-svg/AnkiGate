#!/usr/bin/env bash
# Builds the Linux release: the Flutter app plus the gate daemon, packed with an
# installer into build/linux/AnkiGate-<version>-linux-x64.tar.gz.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')"
bundle="build/linux/x64/release/bundle"

flutter build linux --release
dart compile exe bin/anki_gate_daemon.dart -o "$bundle/anki_gate_daemon"
rm -rf "$bundle/gnome-extension"
cp -r linux/gnome-extension "$bundle/gnome-extension"

name="AnkiGate-$version-linux-x64"
stage="build/linux/$name"
rm -rf "$stage"
mkdir -p "$stage"
cp -r "$bundle" "$stage/bundle"
cp -r linux/packaging/install.sh linux/packaging/io.github.puzzle4286svg.anki_gate.desktop \
  linux/packaging/io.github.puzzle4286svg.anki_gate.svg linux/packaging/icons "$stage/"
tar -C build/linux -czf "build/linux/$name.tar.gz" "$name"
echo "Built build/linux/$name.tar.gz"
