#!/usr/bin/env bash
# Archive Jot and upload it with What to Test notes, on the Mac. Uses the App Store
# Connect API key already on the Mac, so nothing asks for a password. Over SSH use
# `scripts/mac-build.sh testflight`, which runs this inside the logged-in session (codesign
# cannot reach the signing key from a bare SSH shell).
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Every release is two builds: first the public one, which carries nothing of the owner's and
# goes to the public TestFlight link, then his own with a higher build number, so his phone is
# always offered his. `--public` builds only the first.
public= prepare_only= publish_prepared=
for option in "$@"; do
  case "$option" in
    --public) public=1 ;;
    --prepare-only) prepare_only=1 ;;
    --publish-prepared) publish_prepared=1 ;;
    *) echo "Unknown option: $option" >&2; exit 2 ;;
  esac
done
if [[ -n "$prepare_only" && -n "$publish_prepared" ]]; then
  echo "Choose either --prepare-only or --publish-prepared." >&2
  exit 2
fi
if [[ -n "$publish_prepared" && ( -z "${JOT_RELEASE_DIR:-}" || -z "${JOT_BUILD_NUMBER:-}" ) ]]; then
  echo "Supply the prepared release directory and build number." >&2
  exit 2
fi
# Spoken instructions are the main feature: the prompt code being released must have passed
# the writing-model bench on a Mac (docs/testflight.md, "Writing model bench").
if [[ -z "$publish_prepared" ]]; then
  python3 "$repo/scripts/writer-bench.py" check
fi
# Every release says whether it changed the landing page (docs/testflight.md, "Landing page").
# Small fixes leave it alone; something important enough is added there first, by hand.
if [[ -z "$publish_prepared" ]]; then
  case "${JOT_LANDING_DECISION:-}" in
    "unchanged: "?*) ;;
    "updated: "?*)
      page_commit="${JOT_LANDING_DECISION#updated: }"
      git -C "$repo" fetch -q origin main
      git -C "$repo" merge-base --is-ancestor "$page_commit" origin/main 2>/dev/null \
        && [[ -n "$(git -C "$repo" diff --name-only "$page_commit^" "$page_commit" -- landing)" ]] \
        || { echo "JOT_LANDING_DECISION names $page_commit, which is not a landing page commit on origin/main." >&2; exit 1; } ;;
    *)
      echo "Set JOT_LANDING_DECISION to 'unchanged: <why this release is not for the page>' or" >&2
      echo "'updated: <origin/main commit that added it to the page>'. See docs/testflight.md." >&2
      exit 1 ;;
  esac
fi
if [[ -z "$public$prepare_only$publish_prepared" && "${JOT_PERSONAL_ONLY:-}" != 1 ]]; then
  pair_dir="$(mktemp -d)"
  public_out="$pair_dir/public"
  private_out="${JOT_RELEASE_DIR:-$pair_dir/private}"
  public_number="${JOT_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
  JOT_RELEASE_DIR="$public_out" JOT_BUILD_NUMBER="$public_number" bash "${BASH_SOURCE[0]}" --prepare-only --public
  if [[ -z "${TESTFLIGHT_NOTES_FILE:-}" ]]; then
    export TESTFLIGHT_NOTES_FILE="$public_out/notes.txt"
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["notes"])' \
      "$public_out/testflight/$public_number.json" > "$TESTFLIGHT_NOTES_FILE"
  fi
  private_number="$(date -u +%Y%m%d%H%M)"
  if [[ "$private_number" -le "$public_number" ]]; then
    echo "The private build needs a higher build number. Retry with the current UTC build number." >&2
    exit 1
  fi
  JOT_RELEASE_DIR="$private_out" JOT_BUILD_NUMBER="$private_number" bash "${BASH_SOURCE[0]}" --prepare-only
  JOT_RELEASE_DIR="$public_out" JOT_BUILD_NUMBER="$public_number" JOT_PRIVATE_RELEASE="$private_out" \
    bash "${BASH_SOURCE[0]}" --publish-prepared --public
  JOT_RELEASE_DIR="$private_out" JOT_BUILD_NUMBER="$private_number" bash "${BASH_SOURCE[0]}" --publish-prepared
  exit
fi
if [[ -n "$public" && -z "$prepare_only$publish_prepared" ]]; then
  echo "Prepare both variants before publishing the public build." >&2
  exit 1
fi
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
if [[ -z "$publish_prepared" ]]; then
note_args=()
if [[ -n "${TESTFLIGHT_BASE_REVISION:-}" ]]; then
  note_args+=(--base "$TESTFLIGHT_BASE_REVISION")
fi
if [[ -n "${TESTFLIGHT_NOTES_FILE:-}" ]]; then
  note_args+=(--notes-file "$TESTFLIGHT_NOTES_FILE")
fi
group_args=()
[[ -n "$public" ]] || group_args=(--group internal)
(cd "$repo" && "$python" "$release_tool" prepare "$manifest" --bundle com.jot.mobile.Jot \
  --build "$build" --scope ios --scope scripts/testflight.sh ${group_args[@]+"${group_args[@]}"} ${note_args[@]+"${note_args[@]}"})

# Xcode's export runs rsync, and Homebrew's passes flags Apple's rejects.
export PATH="/usr/bin:/bin:$PATH:/opt/homebrew/bin"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
  -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer")

# Nothing of the owner's may sit in a checkout between builds.
provisioned=("$repo/ios/HEXKeyboard/Jot/Provisioned" "$repo/ios/HEXMobile/Jot/Provisioned")
clear_provisioned() {
  for folder in "${provisioned[@]}"; do
    for name in jot-vocabulary.token jot-dictation.token jot-vocabulary.token.new jot-dictation.token.new my-style-guide.txt my-style-samples.txt; do
      if [[ -f "$folder/$name" ]]; then unlink "$folder/$name"; fi
    done
  done
}
clear_provisioned
trap clear_provisioned EXIT
if [[ -z "$public" ]]; then
  # Two credentials come from the server into his build only and are never committed: the
  # keyboard's for his vocabulary, and the app's for sending dictation records, which can only
  # write them. His writing guide goes with them. A build without them would silently not sync.
  fetch_credential() { # name, folder
    local file="$repo/$2/Jot/Provisioned/$1"
    mkdir -p "$(dirname "$file")"
    (umask 077; ssh -o BatchMode=yes "${JOT_SERVER:-remote-box}" cat "/etc/thinkering/$1" > "$file.new")
    [[ -s "$file.new" ]] || { echo "error: could not fetch $1 from the server" >&2; exit 1; }
    mv "$file.new" "$file"
  }
  fetch_credential jot-vocabulary.token ios/HEXKeyboard
  fetch_credential jot-dictation.token ios/HEXMobile
  for folder in "${provisioned[@]}"; do cp "$repo"/ios/personal/my-style-*.txt "$folder/"; done
fi

"$repo/build.sh"
mkdir -p "$out"

echo "== archive (build $build)"
xcodebuild archive \
  -project "$repo/ios/HEXMobile.xcodeproj" -scheme HEXMobile -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$out/Jot.xcarchive" \
  -derivedDataPath "${JOT_DERIVED_DATA_PATH:-$repo/tmp/DerivedData-release}" \
  "${auth[@]}" DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build" \
  > "$out/archive.log" 2>&1 || { grep -E "error:" "$out/archive.log" | sort -u | head -30; exit 1; }

internal_only=true
[[ -z "$public" ]] || internal_only=false
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
  '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
  '<plist version="1.0"><dict>' \
  '<key>method</key><string>app-store-connect</string>' \
  '<key>destination</key><string>export</string>' \
  "<key>teamID</key><string>$team</string>" \
  '<key>signingStyle</key><string>automatic</string>' \
  '<key>manageAppVersionAndBuildNumber</key><false/>' \
  "<key>testFlightInternalTestingOnly</key><$internal_only/>" \
  '</dict></plist>' > "$out/ExportOptions.plist"

echo "== export"
xcodebuild -exportArchive -archivePath "$out/Jot.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" "${auth[@]}" > "$out/export.log" 2>&1 \
  || { grep -E "error|ERROR" "$out/export.log" | sort -u | head -30; exit 1; }
fi
ipa="$(find "$out/export" -maxdepth 1 -name '*.ipa' -print -quit)"
[[ -n "$ipa" ]] || { echo "Export returned no IPA." >&2; exit 1; }
private_release="${JOT_PRIVATE_RELEASE:-}"
if [[ -n "$public" && -n "$publish_prepared" && -z "$private_release" ]]; then
  echo "Supply JOT_PRIVATE_RELEASE to check both IPAs before public upload." >&2
  exit 1
fi
"$python" "$repo/scripts/testflight-verify-ipa.py" "$manifest" "$ipa" "$public" "$private_release"
if [[ -n "$prepare_only" ]]; then exit 0; fi
(cd "$repo" && "$python" "$release_tool" upload "$manifest" "$ipa")
if [[ -n "$public" ]]; then
  "$python" "$repo/scripts/testflight-public.py" "$manifest" "$ipa" "$private_release"
fi
printf '%s\n' "${JOT_LANDING_DECISION:-}" > "$out/landing-decision.txt"
echo "Released build $build with verified notes. Landing page: ${JOT_LANDING_DECISION:-}. Logs in $out."
