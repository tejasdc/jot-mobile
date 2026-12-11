#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
repo="$PWD"
phone="${JOT_DEVICE_ID:-1C834FA9-A3D5-5EC5-8397-086AC2677797}"
bundle=com.jot.mobile.Jot
export PATH="$HOME/Library/Caches/jot-build/tools/xcodegen/bin:/opt/homebrew/bin:$PATH"
umask 077
scratch="$(mktemp -d)"
trap 'clear_provisioned; rm -r "$scratch"' EXIT
source scripts/personal-build.sh

if ! xcrun devicectl device info details --device "$phone" --timeout 15 --json-output "$scratch/device.json"; then
  echo "The iPhone did not answer this Mac. Retry when it is awake and on the same Wi-Fi, or connected by cable." >&2
  exit 1
fi
udid="$(/usr/bin/plutil -extract result.hardwareProperties.udid raw "$scratch/device.json")"
team="${JOT_DEVELOPMENT_TEAM:-6966SNKBNF}"
key_id="${ASC_KEY_ID:-385K95QB3F}"
issuer="${ASC_ISSUER_ID:-51dde00d-7d01-49ec-af08-a750c91bfc29}"
key="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${key_id}.p8}"
test -f "$key"
build="$(date -u +%Y%m%d%H%M%S)"
derived="${JOT_DERIVED_DATA_PATH:-$repo/tmp/DerivedData-dev}"
mkdir -p "$repo/build-logs"
log="$repo/build-logs/dev-$build.log"

clear_provisioned
provision_personal_build
./build.sh
if ! xcodebuild build -project ios/HEXMobile.xcodeproj -scheme HEXMobile -configuration Release \
  -destination "id=$udid" -derivedDataPath "$derived" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  -authenticationKeyPath "$key" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer" \
  "DEVELOPMENT_TEAM=$team" "CURRENT_PROJECT_VERSION=$build" JOT_PUSH_ENVIRONMENT=development \
  > "$log" 2>&1; then
  grep -E 'error:|BUILD FAILED' "$log" >&2 || true
  echo "Build failed. Full log: $log" >&2
  exit 1
fi

app="$derived/Build/Products/Release-iphoneos/Jot.app"
test "$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$build"
test "$(/usr/bin/plutil -extract JOTPushEnvironment raw "$app/Info.plist")" = development
/usr/bin/codesign -d --xml --entitlements :- "$app" > "$scratch/entitlements.plist" 2>/dev/null
test "$(/usr/bin/plutil -extract aps-environment raw "$scratch/entitlements.plist")" = development
for extension in HEXKeyboard HEXWidgets HEXNotifications; do
  test "$(/usr/bin/plutil -extract CFBundleVersion raw "$app/PlugIns/$extension.appex/Info.plist")" = "$build"
done

xcrun devicectl device install app --device "$phone" "$app"
xcrun devicectl device info apps --device "$phone" --filter "bundleIdentifier == '$bundle'" --json-output "$scratch/apps.json"
installed="$(/usr/bin/plutil -extract result.apps.0.bundleVersion raw "$scratch/apps.json")"
if [[ "$installed" != "$build" ]]; then
  echo "Installed build $installed differs from the new build $build." >&2
  exit 1
fi
echo "Verified installed Gari build $installed"
xcrun devicectl device process launch --device "$phone" "$bundle"
