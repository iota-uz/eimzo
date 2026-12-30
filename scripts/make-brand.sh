#!/bin/sh
# Redraws the app icon, the logo, the local web pages' images and the disk image background.
set -eu
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/AppIcon.iconset"
cp scripts/make-brand.swift "$WORK/main.swift"
swiftc -O -o "$WORK/brand" "$WORK/main.swift" macos/OpenImzo/Design/Guilloche.swift
"$WORK/brand" "$WORK/AppIcon.iconset"
iconutil -c icns -o macos/OpenImzo/Resources/AppIcon.icns "$WORK/AppIcon.iconset"
[ -z "${KEEP_ICONSET:-}" ] || cp -R "$WORK/AppIcon.iconset" "$KEEP_ICONSET"
