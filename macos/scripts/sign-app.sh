#!/bin/sh
# Re-signs the built PulseNotch.app with a stable identity (PN_SIGN_IDENTITY, from
# Config/Signing.xcconfig) so macOS keeps its permissions from one build to the next.
# Runs as the scheme's build post-action; also usable by hand:  scripts/sign-app.sh <App.app> <identity>
set -eu
APP="${1:-${TARGET_BUILD_DIR:-}/${FULL_PRODUCT_NAME:-PulseNotch.app}}"
ID="${2:-${PN_SIGN_IDENTITY:-}}"
LOG="${OBJROOT:-/tmp}/pn-sign.log"
[ -n "$ID" ] || { echo "PN_SIGN_IDENTITY not set: $APP stays ad hoc" > "$LOG"; exit 0; }
[ -d "$APP" ] || { echo "no app at $APP" > "$LOG"; exit 0; }
# Xcode exports SWIFT_DEBUG_INFORMATION_* to post-actions; codesign warns about them.
unset SWIFT_DEBUG_INFORMATION_FORMAT SWIFT_DEBUG_INFORMATION_VERSION
{
  echo "signing $APP with $ID"
  # No hardened runtime here: with a local certificate (no Apple Team ID) it would stop the app from
  # loading its own libraries. Release builds get it with Developer ID signing and notarization.
  # Nested code first (the CLI helpers and the Now Playing library), then the app itself.
  # (Debug builds also carry PulseNotch.debug.dylib and __preview.dylib next to the executable.)
  for f in "$APP"/Contents/Helpers/* "$APP"/Contents/Resources/NowPlaying/*.dylib "$APP"/Contents/MacOS/*.dylib "$APP"/Contents/Frameworks/*; do
    [ -f "$f" ] && codesign --force --sign "$ID" --timestamp=none "$f"
  done
  codesign --force --sign "$ID" --timestamp=none --preserve-metadata=entitlements "$APP"
  codesign -d -r- "$APP" 2>&1 | grep designated
} > "$LOG" 2>&1
