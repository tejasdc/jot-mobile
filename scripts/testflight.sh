#!/usr/bin/env bash
# Archive Jot and upload it to TestFlight, on the Mac. Signs and uploads with the App Store
# Connect API key already on the Mac, so nothing asks for a password. Over SSH use
# `scripts/mac-build.sh testflight`, which runs this inside the logged-in session (codesign
# cannot reach the signing key from a bare SSH shell).
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$repo/scripts/hex-footprint.py" check
team="${JOT_DEVELOPMENT_TEAM:-6966SNKBNF}"
key_id="${ASC_KEY_ID:-385K95QB3F}"
issuer="${ASC_ISSUER_ID:-51dde00d-7d01-49ec-af08-a750c91bfc29}"
key="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${key_id}.p8}"
# Rises with every upload without anyone keeping count.
build="${JOT_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
out="${JOT_RELEASE_DIR:-$repo/tmp/releases/$build}"

[[ -f "$key" ]] || { echo "error: no App Store Connect key at $key" >&2; exit 1; }
# Xcode's export runs rsync, and Homebrew's passes flags Apple's rejects.
export PATH="/usr/bin:/bin:$PATH:/opt/homebrew/bin"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
  -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer")

# The keyboard's credential for his vocabulary (it reaches nothing else) comes from the server
# into this build only; it is never committed. A build without it would silently not sync.
token_file="$repo/ios/HEXKeyboard/Jot/Provisioned/jot-vocabulary.token"
mkdir -p "$(dirname "$token_file")"
(umask 077; ssh -o BatchMode=yes "${JOT_SERVER:-remote-box}" cat /etc/thinkering/jot-vocabulary.token > "$token_file.new")
[[ -s "$token_file.new" ]] || { echo "error: could not fetch the vocabulary credential from the server" >&2; exit 1; }
mv "$token_file.new" "$token_file"

"$repo/build.sh"
mkdir -p "$out"

echo "== archive (build $build)"
xcodebuild archive \
  -project "$repo/ios/HEXMobile.xcodeproj" -scheme HEXMobile -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$out/Jot.xcarchive" \
  -derivedDataPath "${JOT_DERIVED_DATA_PATH:-$repo/tmp/DerivedData-release}" \
  "${auth[@]}" DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build" \
  > "$out/archive.log" 2>&1 || { grep -E "error:" "$out/archive.log" | sort -u | head -30; exit 1; }

printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
  '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
  '<plist version="1.0"><dict>' \
  '<key>method</key><string>app-store-connect</string>' \
  '<key>destination</key><string>upload</string>' \
  "<key>teamID</key><string>$team</string>" \
  '<key>signingStyle</key><string>automatic</string>' \
  '<key>manageAppVersionAndBuildNumber</key><false/>' \
  '</dict></plist>' > "$out/ExportOptions.plist"

echo "== upload"
xcodebuild -exportArchive -archivePath "$out/Jot.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" "${auth[@]}" > "$out/upload.log" 2>&1 \
  || { grep -E "error|ERROR" "$out/upload.log" | sort -u | head -30; exit 1; }
grep -E "Upload succeeded|EXPORT SUCCEEDED" "$out/upload.log"
echo "uploaded build $build; logs in $out"
