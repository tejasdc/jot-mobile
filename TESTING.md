# Testing Jot

## Unit tests (Mac)

Agents run these in a Mac session asked for with an iOS need. On Xcode 27.2 five emoji,
number-pad and trackpad tests fail in untouched Hex 1.0.6 too (51 assertions).

```sh
./build.sh
xcodebuild test -project ios/HEXMobile.xcodeproj -scheme HEXMobile -destination "id=<SIM_UDID>"
```

Jot's own tests are `SpokenCommandsTests` and `MyStyleTests`; the rest are Hex's.
What the Simulator proves, and what needs an iPhone, is in
[ios/docs/verification.md](ios/docs/verification.md).

## On the iPhone

The acceptance list is in
[docs/plans/2026-12-08-jot-on-hex.md](docs/plans/2026-12-08-jot-on-hex.md#acceptance-on-his-iphone-through-testflight).
`./dev.sh` installs a debug build; [docs/testflight.md](docs/testflight.md) ships one.

Two things only the iPhone can show:

- Whether Apple's on-device model runs inside the keyboard for My style, and what the
  keyboard's memory does while it does. The keyboard's probe log records memory around
  each dictation. If it can't run there, a keyboard dictation in My style says
  "Polished instead: …" in the bar.
- Whether iOS rate-limits the model while the app serves a keyboard from the background
  (warm session). It shows the same way.
