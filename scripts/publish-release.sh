#!/usr/bin/env bash
# Publishes dist/IOTA-E-IMZO.dmg, made by scripts/build-release.sh, as the newest release.
#
# iota.uz/eimzo passes downloads and update checks on to the newest GitHub release, so from this
# moment every installed copy offers the new version. The version is CFBundleVersion.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=iota-uz/eimzo
DMG=dist/IOTA-E-IMZO.dmg
WORK="$(mktemp -d)"
trap 'hdiutil detach "$WORK/image" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

fail() { echo "refusing: $1" >&2; exit 1; }

[ -z "$(git status --porcelain)" ] || fail "there are uncommitted changes"
git fetch --quiet origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD is not what origin/main has"

xcrun stapler validate -q "$DMG" || fail "$DMG is not notarized"
hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$WORK/image" >/dev/null
APP="$WORK/image/IOTA E-IMZO.app"
spctl --assess --type execute "$APP" || fail "Gatekeeper does not accept the app"
VERSION="$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")"
[ "$VERSION" = "$(plutil -extract CFBundleVersion raw macos/Eimzo/Info.plist)" ] || fail "the image holds $VERSION, not this source"

printf '{"version":"%s"}\n' "$VERSION" > "$WORK/latest.json"
# The newest section of the changelog.
awk '/^## /{n++; next} n==1' CHANGELOG.md > "$WORK/notes.md"

gh release create "v$VERSION" "$DMG" "$WORK/latest.json" --repo "$REPO" --target "$(git rev-parse HEAD)" \
  --title "IOTA E-IMZO $VERSION" --notes-file "$WORK/notes.md" --latest
