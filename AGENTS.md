# jot-mobile

Jot's iPhone app is Hex for iPhone (github.com/anomalyco/hex, MIT, Copyright 2026
Christopher Langton), rebranded, with Jot's own features inside its dictation pipeline.
Why: [docs/plans/2026-12-08-jot-on-hex.md](docs/plans/2026-12-08-jot-on-hex.md).

## Build and ship

- `./build.sh` generates `ios/HEXMobile.xcodeproj` from `ios/project.yml` (XcodeGen
  2.46+, Xcode 26+). The project, scheme and targets keep Hex's names; the app is
  `Jot.app`, module `HEX`.
- Tests: [TESTING.md](TESTING.md). Without Xcode, `bash scripts/linux-check.sh`
  compiles the pipeline and runs the command and My style tests in Docker; it does not
  type-check the UI or the Apple model code.
- Use a real iPhone for acceptance: the Simulator has no microphone or Neural Engine.
- Release: [the TestFlight runbook](docs/testflight.md), under Jot's existing App Store
  Connect app.

## Hex upstream

- Remote `hex-upstream` = `https://github.com/anomalyco/hex.git`.
- `ios/` is Hex's `ios/` (brought in as a squashed `git subtree`) with Jot on top. The release it
  is built on is `ios/HEX_BASE`. First base: `ios-beta-appstore-1.0.6`.
- Every App Store release passed review with the in-keyboard microphone
  (`ios/HEXKeyboard/KeyboardWebCapture.swift`): keep that file as Hex has it.

### Following Hex

Tejas wants Hex's releases taken almost automatically, and to be asked only about a real
conflict that changes what he gets (2026-12-08). A daily Concierge schedule, "Jot follows Hex
releases", runs `python3 scripts/hex-sync.py check`. On a new release:

```sh
python3 scripts/hex-sync.py merge ios-beta-appstore-<version>   # in a worktree of the Jot branch
```

It renames both the old and the new Hex release to Jot before comparing them, so only real
overlaps stop it (exit 3, with the files). Keep both sides: Hex's fix and Jot's addition
(design, commands, My style, History). Then `git add` and `hex-sync.py finish`. Build, test and
upload through a Mac session (`docs/testflight.md`), and look at the screens for Hex's mark or
blue creeping back.

## What differs from Hex

Removed, and kept removed (`hex-sync.py` lists them too): Send feedback (uploads to Anomaly), the anoma.ly links, Hex's
What's new lists, the `HEXResearch*` targets, Xcode Cloud scripts, Hex's release docs.

**Jot looks like Jot, not like Hex.** Its design language is Ledger
([docs/design/brand-assets.md](docs/design/brand-assets.md)): ink, amber, ruled paper, the serif
"J.", monospaced capitals. It sits on Hex's colour, mark and theme points
(`ios/HEXShared/Jot/Ledger.swift`, `HexTheme.swift`, the Ledger key theme). Keep it through every
Hex merge, and look at new Hex screens for Hex's mark or blue before shipping.

Added, mostly in `ios/*/Jot/`:

- **One pipeline** (`ios/HEXShared/DictationPipeline.swift`) for the app, keyboard, warm
  session and Action Button. Anything about what gets written goes there.
- **Spoken commands** run on the words as spoken, before cleanup, so a command's "previous
  sentence" is the one that was said.
- **My style** is a fifth `DictationStyle`; deterministic checks fall back to Polished.
- **History** is one file per dictation in the App Group. Hex keeps none.
- `ios/README.md` and `ios/docs/` are Hex's own docs and describe Hex's code.

Identifiers (bundle IDs, App Group, team) are in the TestFlight runbook.
