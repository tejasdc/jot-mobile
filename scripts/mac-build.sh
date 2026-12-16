#!/usr/bin/env bash
# Compiles or ships a branch on the Mac, from any machine, without a Mac session:
#   ssh -i /root/.ssh/mac_ed25519 tejasdc@<mac> 'bash -s -- build <branch>' < scripts/mac-build.sh
# It works in ~/Library/Caches/jot-build (a detached worktree of ~/workspace/jot-mobile),
# so no checkout anyone is using is touched. `build` compiles for the Simulator without
# starting one. Running tests drives the Simulator, which agents do only in a Mac session
# asked for with an iOS need (sessions ask --peer mac --machine-need ios-native:...).
# `testflight` archives and uploads the branch (scripts/testflight.sh) as a
# one-off job in the logged-in session, where codesign can reach the signing key.
set -euo pipefail

action="${1:-build}"
branch="${2:-jot-on-hex}"
cache="$HOME/Library/Caches/jot-build"
src="$cache/src"
log="$cache/$action.log"
export PATH="$cache/tools/xcodegen/bin:/opt/homebrew/bin:$PATH"

mkdir -p "$cache/tools"
git -C "$HOME/workspace/jot-mobile" fetch -q origin
# A full commit ID ships exactly that commit (the reviewed one), even if the branch moved on.
ref="origin/$branch"
[[ "$branch" =~ ^[0-9a-f]{40}$ ]] && ref="$branch"
[[ -d "$src" ]] || git -C "$HOME/workspace/jot-mobile" worktree add -q --detach "$src" "$ref"
git -C "$src" checkout -q --force --detach "$ref"
echo "commit: $(git -C "$src" log --oneline -1)"

# Hex's project needs XcodeGen 2.46; this copy leaves the Mac's own install alone.
if ! xcodegen --version 2>/dev/null | grep -qE '2\.(4[6-9]|[5-9][0-9])'; then
  (cd "$cache/tools" && curl -fsSL -o xcodegen.zip \
    https://github.com/yonaskolb/XcodeGen/releases/download/2.46.0/xcodegen.zip && unzip -q -o xcodegen.zip)
  hash -r
fi
(cd "$src/ios" && xcodegen generate --quiet)

if [[ "$action" == testflight ]]; then
  job="$(mktemp -d -t jot-release)"
  label="nyc.tejas.jot-release.$$"
  : > "$job/out"
  # launchd may start a submitted job again when it ends; the marker makes that a no-op.
  launchctl submit -l "$label" -o "$job/out" -e "$job/out" -- /bin/bash -c \
    '[[ -e "$1/started" ]] && exit 0; touch "$1/started"
     export PATH="$2/tools/xcodegen/bin:/opt/homebrew/bin:$PATH"
     # Each release prepares into its own folder: a shared one kept the previous build'"'"'s
     # manifest, and the IPA pair check wants exactly one. "release" points at the newest.
     rel="$2/releases/$(date -u +%Y%m%d%H%M%S)"; mkdir -p "$rel"
     [[ -d "$2/release" && ! -L "$2/release" ]] && mv "$2/release" "$2/releases/before-$(date -u +%Y%m%d%H%M%S)"
     ln -sfn "$rel" "$2/release"
     # Built IPAs are rebuilt on demand; keep the five newest releases for their logs.
     ls -1dt "$2"/releases/*/ | tail -n +6 | while read -r old; do rm -rf "$old"; done
     export JOT_RELEASE_DIR="$rel" JOT_DERIVED_DATA_PATH="$2/dd-release"
     export TESTFLIGHT_BASE_REVISION="$4" TESTFLIGHT_NOTES_FILE="$5" PYTHON="$6" JOT_LANDING_DECISION="$7"
     "$3/scripts/testflight.sh"; echo "JOB-EXIT=$?"' \
    jot-release "$job" "$cache" "$src" "${TESTFLIGHT_BASE_REVISION:-}" \
    "${TESTFLIGHT_NOTES_FILE:-}" "${PYTHON:-$HOME/workspace/command-line-tools/.venv/bin/python}" \
    "${JOT_LANDING_DECISION:-}"
  code=""
  for _ in $(seq 1 720); do
    code="$(sed -n 's/^JOB-EXIT=//p' "$job/out" | head -1)"
    [[ -n "$code" ]] && break
    sleep 5
  done
  launchctl remove "$label" 2>/dev/null || true
  cat "$job/out"
  exit "${code:-1}"
fi

case "$action" in
  build) xcode_action=build-for-testing ;;
  *) echo "usage: mac-build.sh build|testflight [branch]" >&2; exit 2 ;;
esac

status=0
nice -n 5 xcodebuild "$xcode_action" \
  -project "$src/ios/HEXMobile.xcodeproj" -scheme HEXMobile \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$cache/dd" > "$log" 2>&1 || status=$?
echo "exit=$status log=$log"
grep -E "error:|\*\* [A-Z ]+ (SUCCEEDED|FAILED) \*\*|Executed [0-9]+ tests|Test Case .* failed|XCTAssert[A-Za-z]* failed" "$log" \
  | sed "s|$src/||g" | sort -u | head -80
exit "$status"
