#!/usr/bin/env bash
# Archive Jot and upload it with What to Test notes, on the Mac. Uses the App Store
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
release_tool="$HOME/workspace/command-line-tools/bin/testflight-release"
python="${PYTHON:-$HOME/workspace/command-line-tools/.venv/bin/python}"
manifest="$out/testflight/$build.json"

[[ -f "$key" ]] || { echo "error: no App Store Connect key at $key" >&2; exit 1; }
[[ -x "$release_tool" ]] && "$python" -c 'import jwt, requests' || {
  echo "Install the shared testflight-release command and set PYTHON to an interpreter with PyJWT and requests." >&2
  exit 1
}
export ASC_KEY_ID="$key_id" ASC_ISSUER_ID="$issuer" ASC_KEY_PATH="$key"
note_args=()
if [[ -n "${TESTFLIGHT_BASE_REVISION:-}" ]]; then
  note_args+=(--base "$TESTFLIGHT_BASE_REVISION")
fi
if [[ -n "${TESTFLIGHT_NOTES_FILE:-}" ]]; then
  note_args+=(--notes-file "$TESTFLIGHT_NOTES_FILE")
fi
(cd "$repo" && "$python" "$release_tool" prepare "$manifest" --bundle com.jot.mobile.Jot \
  --build "$build" --scope ios --scope scripts/testflight.sh --group internal ${note_args[@]+"${note_args[@]}"})

# Xcode's export runs rsync, and Homebrew's passes flags Apple's rejects.
export PATH="/usr/bin:/bin:$PATH:/opt/homebrew/bin"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
  -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer")

# Two credentials come from the server into this build only and are never committed: the
# keyboard's for his vocabulary, and the app's for sending dictation records, which can only
# write them. A build without them would silently not sync. The second is removed once the
# build is over, so no later build from this checkout carries it.
fetch_credential() { # name, folder
  local file="$repo/$2/Jot/Provisioned/$1"
  mkdir -p "$(dirname "$file")"
  (umask 077; ssh -o BatchMode=yes "${JOT_SERVER:-remote-box}" cat "/etc/thinkering/$1" > "$file.new")
  [[ -s "$file.new" ]] || { echo "error: could not fetch $1 from the server" >&2; exit 1; }
  mv "$file.new" "$file"
}
fetch_credential jot-vocabulary.token ios/HEXKeyboard
dictation_token="$repo/ios/HEXMobile/Jot/Provisioned/jot-dictation.token"
trap 'rm -f "$dictation_token" "$dictation_token.new"' EXIT
fetch_credential jot-dictation.token ios/HEXMobile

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
  '<key>destination</key><string>export</string>' \
  "<key>teamID</key><string>$team</string>" \
  '<key>signingStyle</key><string>automatic</string>' \
  '<key>manageAppVersionAndBuildNumber</key><false/>' \
  '</dict></plist>' > "$out/ExportOptions.plist"

echo "== export"
xcodebuild -exportArchive -archivePath "$out/Jot.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" "${auth[@]}" > "$out/export.log" 2>&1 \
  || { grep -E "error|ERROR" "$out/export.log" | sort -u | head -30; exit 1; }
ipa="$(find "$out/export" -maxdepth 1 -name '*.ipa' -print -quit)"
[[ -n "$ipa" ]] || { echo "Export returned no IPA." >&2; exit 1; }
(cd "$repo" && "$python" "$release_tool" upload "$manifest" "$ipa")
echo "Released build $build with verified notes. Logs in $out."
