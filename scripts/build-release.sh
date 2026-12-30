#!/usr/bin/env bash
# One command from source to dist/IOTA-E-IMZO.dmg.
#
#   scripts/build-release.sh
#
# Without a Developer ID the image is ad-hoc signed: fine on this Mac, blocked by Gatekeeper on
# everyone else's. To produce one that opens with a plain double-click:
#
#   SIGN_IDENTITY="Developer ID Application: … (TEAMID)" NOTARY_PROFILE=eimzo scripts/build-release.sh
#
# NOTARY_PROFILE is a keychain profile saved once with `xcrun notarytool store-credentials`.
set -euo pipefail
cd "$(dirname "$0")/.."

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [ -n "$NOTARY_PROFILE" ] && [ "$SIGN_IDENTITY" = "-" ]; then
  echo "refusing: Apple only notarizes an app signed with a Developer ID; set SIGN_IDENTITY" >&2
  exit 2
fi

# Homebrew's own cargo ignores rust-toolchain.toml and has no Intel target.
[ -x /opt/homebrew/opt/rustup/bin/cargo ] && export PATH="/opt/homebrew/opt/rustup/bin:$PATH"

python3 scripts/check-localization.py
cargo test --locked --workspace --quiet

# Base entitlements are what adds `get-task-allow`, which lets any program read this one's memory.
xcodebuild -quiet -project macos/Eimzo.xcodeproj -scheme Eimzo -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  $([ "$SIGN_IDENTITY" = "-" ] || echo OTHER_CODE_SIGN_FLAGS=--timestamp) build

APP="build/Build/Products/Release/IOTA E-IMZO.app"
DMG=dist/IOTA-E-IMZO.dmg
codesign --verify --deep --strict "$APP"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q get-task-allow; then
  echo "refusing: the release build still allows debugging" >&2
  exit 1
fi

scripts/make-dmg.sh "$APP" "$DMG"
if [ "$SIGN_IDENTITY" != "-" ]; then codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG"; fi
if [ -n "$NOTARY_PROFILE" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
echo "done: $PWD/$DMG"
