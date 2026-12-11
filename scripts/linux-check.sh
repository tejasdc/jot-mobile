#!/usr/bin/env bash
# For a machine without Xcode: compiles the dictation pipeline, spoken commands and My style
# with Swift on Linux (Docker), using stand-ins for the Apple-only frameworks, and runs
# their tests. It does not type-check the UI or Foundation Models; Xcode does that.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$repo/scripts/hex-footprint.py" check
work="$(mktemp -d /tmp/jot-linux-XXXXXX)"
# This run owns its scratch folder and removes it however the run ends, passing or failing.
# The container writes as another user on some machines, so a container clears what the host
# cannot. That one never pulls: swift:6.1 is cached on this machine and shared by every check
# (do not remove it between runs), and cleanup must not fetch it. The test run's exit status
# survives cleanup, and a folder that could not be removed is named.
hold_image() {
  # The server's disk cleanup removes unused images but never a running container's. This one
  # only sleeps, keeps swift:6.1 here for 12 hours after the last Jot check, then ends itself,
  # and the next cleanup may take the image. Without it, the image was removed between two
  # checks and downloaded again (4.5 GB) while the disk was short (2026-12-09).
  docker rm -f jot-swift-hold >/dev/null 2>&1 || true
  docker run -d --rm --pull=never --network=none --name jot-swift-hold swift:6.1 sleep 43200 >/dev/null 2>&1 || true
}

cleanup() {
  local status=$?
  hold_image
  rm -rf "$work" 2>/dev/null || true
  if [[ -e "$work" ]]; then
    docker run --rm --pull=never -v "$work:/work" swift:6.1 sh -c 'rm -rf /work/* /work/.[!.]*' >/dev/null 2>&1 || true
    rm -rf "$work" 2>/dev/null || true
  fi
  [[ ! -e "$work" ]] || echo "scratch folder kept, remove it by hand: $work" >&2
  exit "$status"
}
trap cleanup EXIT
src="$work/Sources/HEX"
tests="$work/Tests/HEXTests"
mkdir -p "$src" "$tests"
ios="$repo/ios/HEXShared"

cp "$ios"/DictationPipeline.swift \
  "$ios"/OnceGate.swift "$ios"/Formatting/*.swift "$ios"/Romanizers/*.swift \
  "$ios"/Jot/SpokenCommands.swift "$ios"/Jot/MyStyle.swift "$ios"/Jot/OnDeviceWriter.swift \
  "$ios"/Jot/DictationHistory.swift "$ios"/Jot/DictationDestination.swift "$ios"/Jot/LearnedPreferences.swift "$ios"/Jot/JotVocabulary.swift "$ios"/Jot/DictationRecord.swift "$ios"/Jot/JotSpeechList.swift "$ios"/Jot/JotRewrite.swift "$ios"/Jot/JotHiddenText.swift "$ios"/Jot/JotClipboardText.swift \
  "$repo"/ios/HEXMobile/Jot/DictationUploadQueue.swift "$repo"/ios/HEXMobile/Jot/DictationUploadAudio.swift \
  "$ios"/DictationEditInference.swift "$ios"/DictationEditTracker.swift "$ios"/Jot/JotWordDiff.swift "$ios"/Jot/JotDictationCopy.swift "$src/"
cp "$repo/ios/HEXMobileTests/SpokenCommandsTests.swift" "$repo/ios/HEXMobileTests/MyStyleTests.swift" "$repo/ios/HEXMobileTests/DictationDestinationTests.swift" "$repo/ios/HEXMobileTests/LearnedPreferencesTests.swift" "$repo/ios/HEXMobileTests/JotVocabularyTests.swift" "$repo/ios/HEXMobileTests/JotVocabularyDictationTests.swift" "$repo/ios/HEXMobileTests/DictationRecordTests.swift" "$repo/ios/HEXMobileTests/JotSpeechListTests.swift" "$repo/ios/HEXMobileTests/JotRewriteTests.swift" "$repo/ios/HEXMobileTests/DictationUploadTests.swift" "$repo/ios/HEXMobileTests/JotDictationCopyTests.swift" "$repo/ios/HEXMobileTests/JotClipboardTextTests.swift" "$tests/"
cp "$repo/scripts/linux-check-stubs.swift" "$src/Stubs.swift"
# Sound-alike spelling runs for real, with the keyboard's list of names. The word list's file
# goes on to the autocorrect engine's use of it, which stays out.
cp "$ios"/Spelling/SoundAlikeSpelling.swift "$ios"/Spelling/HexWordList.swift "$ios"/Jot/JotEnglishWords.swift "$src/"
sed -i "/^\/\/\/ A language's own words/,\$d" "$src/HexWordList.swift"
cp "$repo/ios/HEXKeyboard/TypingModel/en.names" "$work/en.names"
sed -i 's|if let url = Bundle.main.url(forResource: "en", withExtension: "names") { return url }|if true { return URL(fileURLWithPath: "/work/en.names") }|' "$src/JotEnglishWords.swift"
{ printf 'import XCTest\n@testable import HEX\n'
  awk '/^final class SoundAlikeSpellingTests/,/^}/' "$repo/ios/HEXMobileTests/CustomVocabularyTests.swift"
} > "$tests/SoundAlikeSpellingTests.swift"
# Linux XCTest can't run a synchronous main-actor test.
sed -i -E 's/(func test[A-Za-z0-9]*\(\)) throws \{/\1 async throws {/; s/(func test[A-Za-z0-9]*\(\)) \{/\1 async {/' "$tests"/*.swift

sed -i '/^import NaturalLanguage/d; s/^import Darwin$/import Glibc/' "$src"/*.swift
sed -i 's/\[\.atomic, \.completeFileProtectionUntilFirstUserAuthentication\]/[.atomic]/' "$src/DictationHistory.swift" "$src/LearnedPreferences.swift" "$src/JotVocabulary.swift" "$src/DictationRecord.swift" "$src/DictationUploadQueue.swift"
sed -i 's/FileManager\.default\.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge\.appGroup)?/Optional(FileManager.default.temporaryDirectory)?/' "$src/DictationHistory.swift" "$src/LearnedPreferences.swift" "$src/JotVocabulary.swift" "$src/DictationRecord.swift" "$src/DictationUploadQueue.swift"

printf '%s\n' '// swift-tools-version: 6.0' 'import PackageDescription' \
  'let package = Package(name: "HEX", targets: [.target(name: "HEX"), .testTarget(name: "HEXTests", dependencies: ["HEX"])])' \
  > "$work/Package.swift"

docker run --rm --cpus 6 -v "$work:/work" -w /work swift:6.1 swift test 2>&1
