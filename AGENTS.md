# jot-mobile

Generate the Xcode project from the checked-in specification using the
[README build steps](README.md#build). Use a real iPhone for on-device
transcription acceptance, since Simulator lacks the Neural Engine.

Use [the TestFlight runbook](docs/testflight.md) for signing, packaging, upload,
and verification under Jot's existing App Store Connect app.

The [Jot-on-Hex plan](docs/plans/2026-12-08-jot-on-hex.md) records the proposed
cutover. The Hex remote is `hex-upstream` at
`https://github.com/anomalyco/hex.git`. The proposed base is
`ios-beta-appstore-1.0.6` (`5d1fcbe27026720aea6b75182c64ad5c50807875`).
The current app still builds from Jot's own source. For an upstream fix,
compare the change under Hex's `ios/` against the recorded base and apply the
relevant change in a Jot worktree. Verify Jot's signing, shared app group,
on-device processing, and device behavior before release.
