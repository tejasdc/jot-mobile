#!/usr/bin/env bash
# Build Jot for iPhone and sideload it via devicectl.
#
# Usage:
#   export JOT_DEVICE_ID=<Identifier from `xcrun devicectl list devices`>
#   ./dev.sh
#
# Requires: xcodegen 2.46.0+, xcbeautify, Xcode 26+.

set -euo pipefail

cd "$(dirname "$0")"

BUNDLE_ID="com.jot.mobile.Jot"
BUILD_LOG_DIR="build-logs"

if [[ -z "${JOT_DEVICE_ID:-}" ]]; then
  echo "error: JOT_DEVICE_ID is not set."
  echo
  echo "  xcrun devicectl list devices"
  echo "  export JOT_DEVICE_ID=<Identifier column value>"
  exit 1
fi

for bin in xcodegen xcbeautify xcodebuild; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "error: $bin not found on PATH. Install with 'brew install xcodegen xcbeautify' or Xcode."
    exit 1
  fi
done

mkdir -p "$BUILD_LOG_DIR"
BUILD_LOG="$BUILD_LOG_DIR/dev-$(date +%Y%m%d-%H%M%S).log"

echo "==> xcodegen"
./build.sh

echo "==> xcodebuild (log: $BUILD_LOG)"
DERIVED="$PWD/tmp/DerivedData-dev"
set +e
xcodebuild \
  -project ios/HEXMobile.xcodeproj \
  -scheme HEXMobile \
  -destination "id=$JOT_DEVICE_ID" \
  -derivedDataPath "$DERIVED" \
  -configuration Debug \
  -allowProvisioningUpdates \
  build 2>&1 | tee "$BUILD_LOG" | xcbeautify
BUILD_STATUS=${PIPESTATUS[0]}
set -e
if [[ "$BUILD_STATUS" -ne 0 ]]; then
  echo "error: xcodebuild failed. Full log: $BUILD_LOG"
  exit "$BUILD_STATUS"
fi

APP_PATH="$DERIVED/Build/Products/Debug-iphoneos/Jot.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "error: no Jot.app at $APP_PATH"
  exit 1
fi
echo "==> product: $APP_PATH"

echo "==> devicectl install ($JOT_DEVICE_ID)"
xcrun devicectl device install app --device "$JOT_DEVICE_ID" "$APP_PATH"

echo "==> devicectl launch $BUNDLE_ID"
xcrun devicectl device process launch --device "$JOT_DEVICE_ID" "$BUNDLE_ID"

cat <<EOF

done. Tail logs in Console.app (select iPhone, filter process = Jot) or:
  idevicesyslog | grep -iE 'Jot(|Keyboard|Widget)'
EOF
