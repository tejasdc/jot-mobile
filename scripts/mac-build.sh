#!/usr/bin/env bash
# Builds and tests a branch on the Mac, from any machine, without a Mac session:
#   ssh -i /root/.ssh/mac_ed25519 tejasdc@<mac> 'bash -s -- test <branch>' < scripts/mac-build.sh
# It works in ~/Library/Caches/jot-build (a detached worktree of ~/workspace/jot-mobile),
# so no checkout anyone is using is touched. Simulator builds need no signing and prompt
# for nothing. `testflight` archives and uploads the branch (scripts/testflight.sh) as a
# one-off job in the logged-in session, where codesign can reach the signing key.
set -euo pipefail

action="${1:-test}"
branch="${2:-jot-on-hex}"
cache="$HOME/Library/Caches/jot-build"
src="$cache/src"
log="$cache/$action.log"
export PATH="$cache/tools/xcodegen/bin:/opt/homebrew/bin:$PATH"

mkdir -p "$cache/tools"
git -C "$HOME/workspace/jot-mobile" fetch -q origin
[[ -d "$src" ]] || git -C "$HOME/workspace/jot-mobile" worktree add -q --detach "$src" "origin/$branch"
git -C "$src" checkout -q --force --detach "origin/$branch"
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
    "[ -e '$job/started' ] && exit 0; touch '$job/started'; export PATH='$cache/tools/xcodegen/bin:/opt/homebrew/bin':\$PATH; JOT_RELEASE_DIR='$cache/release' JOT_DERIVED_DATA_PATH='$cache/dd-release' '$src/scripts/testflight.sh'; echo JOB-EXIT=\$?"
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
  test) xcode_action=test ;;
  *) echo "usage: mac-build.sh build|test|testflight [branch]" >&2; exit 2 ;;
esac

udid="$(xcrun simctl list devices available | sed -nE 's/^ +iPhone 17 Pro \(([0-9A-F-]+)\).*/\1/p' | head -1)"
status=0
nice -n 5 xcodebuild "$xcode_action" \
  -project "$src/ios/HEXMobile.xcodeproj" -scheme HEXMobile \
  -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$cache/dd" > "$log" 2>&1 || status=$?
echo "exit=$status log=$log"
grep -E "error:|\*\* [A-Z ]+ (SUCCEEDED|FAILED) \*\*|Executed [0-9]+ tests|Test Case .* failed|XCTAssert[A-Za-z]* failed" "$log" \
  | sed "s|$src/||g" | sort -u | head -80
exit "$status"
