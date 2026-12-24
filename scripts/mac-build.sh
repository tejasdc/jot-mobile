#!/usr/bin/env bash
# Compiles or ships a branch on the Mac, from any machine, without a Mac session:
#   ssh -i /root/.ssh/mac_ed25519 tejasdc@<mac> 'bash -s -- build <branch>' < scripts/mac-build.sh
# It works in ~/Library/Caches/jot-build (a detached worktree of ~/workspace/jot-mobile),
# so no checkout anyone is using is touched. `build` compiles for the Simulator without
# starting one. Running tests drives the Simulator, which agents do only in a Mac session
# asked for with an iOS need (sessions ask --peer mac --machine-need ios-native:...).
# `prune` only applies the derived-data caps below, without fetching or building.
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

# This script owns two derived-data folders: dd (build) and dd-release (testflight). Each is fully
# rebuildable, and xcodebuild reuses it, but nothing capped its growth (Mac full-disk case, Dec 24).
# Ownership is a kernel lock on <folder>.lock (macOS lockf), taken before the size check and held
# by the producer for its whole run (-k keeps the file, so every run locks the same file); the
# kernel drops the lock when that run exits, so it is never left
# stale and nothing else can remove it. Inside the lock, a folder over its cap is removed before the
# producer starts. A busy folder is never checked, pruned or rebuilt by a second run: build and
# testflight wait for it, prune skips it. Other folders under jot-build, such as dd-public, have no
# known producer and are never touched.
derived_cap_kb=$((10 * 1024 * 1024))   # 10 GB each; a fresh build of this project is about 1-2 GB
derived_bound() {
  local dir="$1"
  [[ -d "$dir" ]] || { echo "retention: $dir absent"; return 0; }
  local kb; kb="$(du -sk "$dir" | cut -f1)"
  if (( kb > derived_cap_kb )); then
    mv "$dir" "$dir.removing.$$" && rm -rf "$dir.removing.$$"
    echo "retention: removed $dir (${kb} KB, over ${derived_cap_kb} KB)"
  else
    echo "retention: $dir ${kb} KB, under ${derived_cap_kb} KB"
  fi
}
bound_script="$cache/derived-bound.sh"
# Written whole and renamed into place, so a run reading it never sees a half-written file.
{ echo "derived_cap_kb=$derived_cap_kb"; declare -f derived_bound; echo 'derived_bound "$1"'; } > "$bound_script.$$"
mv -f "$bound_script.$$" "$bound_script"
# derived_locked <folder> <wait seconds> <producer...>: check, bound and run the producer under one lock.
derived_locked() {
  local dir="$1" wait="$2"; shift 2
  lockf -k -s -t "$wait" "$dir.lock" bash -c 'bash "$0" "$1" && shift && exec "$@"' "$bound_script" "$dir" "$@"
}

if [[ "$action" == prune ]]; then
  for dir in "$cache/dd" "$cache/dd-release"; do
    status=0; derived_locked "$dir" 0 true || status=$?
    (( status == 75 )) && echo "retention: $dir in use by a running build, kept"
    (( status == 0 || status == 75 )) || exit "$status"
  done
  exit 0
fi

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
     # The release holds dd-release for its whole run; another release waits up to an hour.
     lockf -k -s -t 3600 "$2/dd-release.lock" bash -c '"'"'bash "$0" "$1" && exec "$2"'"'"' \
       "$2/derived-bound.sh" "$2/dd-release" "$3/scripts/testflight.sh"; echo "JOB-EXIT=$?"' \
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
  *) echo "usage: mac-build.sh build|testflight|prune [branch]" >&2; exit 2 ;;
esac


status=0
derived_locked "$cache/dd" 3600 nice -n 5 xcodebuild "$xcode_action" \
  -project "$src/ios/HEXMobile.xcodeproj" -scheme HEXMobile \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$cache/dd" > "$log" 2>&1 || status=$?
echo "exit=$status log=$log"
grep -E "error:|\*\* [A-Z ]+ (SUCCEEDED|FAILED) \*\*|Executed [0-9]+ tests|Test Case .* failed|XCTAssert[A-Za-z]* failed" "$log" \
  | sed "s|$src/||g" | sort -u | head -80
exit "$status"
