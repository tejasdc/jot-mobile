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
- `ios/` is a squashed `git subtree` of Hex's `ios/`.
- Base: tag `ios-beta-appstore-1.0.6`, commit
  `5d1fcbe27026720aea6b75182c64ad5c50807875`; its `ios/` split commit is
  `d1cd68cdde30c2ad4d9da25f9060f442a191196f`. That release passed App Review with the
  in-keyboard microphone (`ios/HEXKeyboard/KeyboardWebCapture.swift`): keep it as Hex has it.
- Take newer Hex code only on purpose.

### Merging a Hex release

```sh
git remote add hex-upstream https://github.com/anomalyco/hex.git   # once per clone
git fetch hex-upstream tag <tag> --no-tags
git worktree add --detach /tmp/hex-split <tag>
split=$(cd /tmp/hex-split && git subtree split --prefix=ios)
git worktree remove --force /tmp/hex-split
git subtree merge --prefix=ios --squash "$split"
python3 scripts/rebrand-hex.py
```

Where a conflict is only the name or an identifier, take Hex's side and run the rebrand
script again. Delete again anything Jot removed (below). `ios/fixtures/` and `ios/LICENSE`
are copies of files outside Hex's `ios/` (`tests/fixtures/hex-words`,
`tests/fixtures/vocabulary/audio/term-hex-1.wav`, `src/dictation/cleanup/v2/fixtures`,
`LICENSE`): refresh them from the same tag. Then record the new base here.

## What differs from Hex

Removed, and kept removed: Send feedback (uploads to Anomaly), the anoma.ly links, Hex's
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
