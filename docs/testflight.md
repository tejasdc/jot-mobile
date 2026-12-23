# TestFlight Runbook

## Install directly from the Mac

For iteration and “install it on my phone”, run `./dev.sh` on the Mac. It defaults to
jPhone. Set `JOT_DEVICE_ID` to install on another paired development phone. The phone
needs Developer Mode and a live Wi-Fi or cable connection to the Mac.

The script builds Release with development signing and the personal vocabulary, dictation
and My Style configuration used by personal TestFlight. The app registers for Apple's
development push service. The script verifies the signed push entitlement, installs the app
and its extensions, reads back the installed build number, and launches it.

A direct install replaces the TestFlight copy. Reinstall Gari from TestFlight to go back.
Use TestFlight for the public group and the daily known-good build.

## Identifiers

- Main app bundle ID: `com.jot.mobile.Jot`
- Keyboard extension: `com.jot.mobile.Jot.Keyboard`
- Widget extension: `com.jot.mobile.Jot.Widget`
- Notification extension: `com.jot.mobile.Jot.Notifications` (opens pushed verification codes)
- AutoFill provider: `com.jot.mobile.Jot.AutoFill` (supplies text through iOS AutoFill)
- Shared App Group: `group.com.jot.mobile.shared`
- Apple Developer team: `6966SNKBNF`
- App Store Connect app: `6763163205`; internal beta group `internal` (gets every build)

Only the main app has an App Store Connect record; the extensions ride inside it.

Signing is automatic: the archive registers a new extension's ID, Push Notifications on the
app and two keychain groups with the App Store Connect key: `com.jot.mobile.Jot.codekeys`
(app and notification extension, the pairing keys) and `com.jot.mobile.Jot.codes`
(app, notification extension and keyboard, the pushed code). The app's entitlements file says
`aps-environment` `development`; the App Store export signs it `production`, and a Release
TestFlight build tells the server `production`. The server sends with an Apple push key of this team,
which lives on the server and is not part of the build.

The notification extension has no App Group, on purpose: signing with the App Store Connect
key cannot assign an App Group to a new App ID, so the archive fails with it (Dec 11). Without
it, archive and export succeed and the profiles allow the team's keychain groups, so a pushed
code reaches the keyboard through the keychain. Do not add the App Group to that extension.

### AutoFill signing

The main app and the AutoFill provider App IDs both need the AutoFill Credential Provider
capability. The provider uses the two Autofill Keychain access groups and does not require
an App Group. The keyboard can access only the everyday group.

Use the release API key and Python environment described below. Once per developer team,
run `python scripts/testflight-autofill-signing.py --register` with the same
`ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_PATH` as the release. The command registers
the provider App ID if it is missing and verifies the capability on both App IDs. The
release runs the read-only check before archiving. Xcode's automatic signing obtains
the updated app profile and the new extension profile when it archives.

## Public link

Anyone can install Jot from the external group `public`'s TestFlight link. Every release
uploads two builds: first a public one with none of the owner's files (no server
credentials, no personal writing guide; `scripts/testflight.sh` refuses to upload it
otherwise), which `scripts/testflight-public.py` adds to that group and submits to Beta App
Review, then the owner's own with a higher build number, so his phone is always offered his.
`python scripts/testflight-public.py` (no arguments, on the Mac) prints the link.
His guide and samples are in `ios/personal/`; the app's built-in ones are neutral.

[Join the public Jot TestFlight beta](https://testflight.apple.com/join/26kKxD21).
The link offers builds after Apple clears them for external testing.

For an independent package inspection, set a distinct build number and output folder
for each variant and run `scripts/testflight.sh --prepare-only --public` and
`scripts/testflight.sh --prepare-only`. With the same numbers and folders, set
`JOT_PRIVATE_RELEASE` to the prepared private release folder and run
`--publish-prepared --public`, then publish the private build with
`--publish-prepared`. The public upload compares both packages and their release
manifests. Apple restricts the private export to internal testing.

## Ship a build

Only the "Gari release review" conversation ships, every other day, after a security review of
everything since the last upload; the script refuses a build without a passing review record of
that exact code, and uses the review's changelog as What to Test ([release review](release-review.md)).
It ships the reviewed commit (a full commit ID in place of the branch):

```sh
ssh -i /root/.ssh/mac_ed25519 -o IdentitiesOnly=yes tejasdc@100.90.183.122 \
  'bash -s -- testflight <branch>' < scripts/mac-build.sh
```

On the Mac itself: `bash scripts/testflight.sh`.

It signs and uploads with the App Store Connect API key already at
`~/.appstoreconnect/private_keys/`, so nothing asks for a password. The build number is the
UTC time, so it always rises; `MARKETING_VERSION` is in `ios/project.yml`. Over SSH the
upload runs as a one-off job in the logged-in session, because codesign cannot reach the
signing key from a bare SSH shell.

The shared `testflight-release` command requires **What to Test** notes before uploading and verifies their exact text in App Store Connect. After the first verified release it collects `Update-note:` lines from the iOS changes since the previous release. For the first release, set `TESTFLIGHT_BASE_REVISION` to the verified revision of the previous beta. If the range includes older changes without notes, review the range and set `TESTFLIGHT_NOTES_FILE` to an absolute path on the Mac containing the complete text. The Mac job passes both settings to the uploader.

### Writing model bench

Run the bench before releasing any change to how Gari asks Apple's model to edit words. On the Mac:

```sh
python3 scripts/writer-bench.py
```

It compiles the app's own prompt code, runs every case in `ios/bench/writer/cases.json` three times on the Mac's on-device model, and records `ios/bench/writer/score.json` keyed to a hash of the prompt-building files. Commit that file. `scripts/testflight.sh` refuses to release when the score is missing, was recorded for other prompt code, or is below the threshold in `cases.json`. Scorecards: `docs/writer-bench.md`.

### Landing page

Every release decides whether it belongs on https://gari.tejas.nyc/, and the release refuses to start until that is stated in `JOT_LANDING_DECISION`. Small fixes and minor changes never change the page. Tejas, 2026-12-11: "I don't want smaller bug fixes and smaller changes to reflect on the page. Just start a release step that says: is it important enough? Look through the landing page and add this in the right place."

1. Read the What to Test notes and ask: would someone deciding whether to try Gari care about this? A new ability or a visible change to a main one counts. A fix, a speed-up or a tweak does not.
2. If not, release with `JOT_LANDING_DECISION='unchanged: <one line why>'`.
3. If so, update the page first, on `main`, by hand. Read the page as it is now (`landing/` and `docs/landing-page.md`), and add the feature where it fits, in the page's own voice. A main feature can get its own section or tab with a short narrative and bullets. Every feature named must exist in the app. Publish through the route in `docs/landing-page.md`, then check the live page at desktop and phone width. Then release with `JOT_LANDING_DECISION='updated: <the main commit>'`. The release checks that the commit is on `origin/main` and changes `landing/`.

Over SSH, put it before the command: `ssh … "JOT_LANDING_DECISION='unchanged: fixes only' bash -s -- testflight <branch>" < scripts/mac-build.sh`. The release prints the decision on its last line and keeps it in `landing-decision.txt` in the release folder. Report it to Tejas with the release.

The uploader uses the shared command’s Python environment with PyJWT, cryptography and requests. An interrupted upload can resume with `testflight-release finish <manifest>` and the uploader’s App Store Connect credentials. The manifest is saved under the release directory in `testflight/<build>.json`. Keep the job running until Apple reports the notes verified and the build in testing. Jot’s automatic tester group may list a processed build while Apple is still saving the notes. The uploader flags that setting and fails the release if the notes cannot be read back.

`bash -s -- build` compiles the app and its tests the same way. Running the tests takes a
Mac session with an iOS need (see TESTING.md).

## Things that have failed before

- **Icon with an alpha channel:** upload refused ("can't be transparent"). The 1024 icon
  must be RGB.
- **XcodeGen older than 2.46:** the project is refused. `mac-build.sh` downloads its own
  copy and leaves the Mac's install alone.
- **No Metal toolchain** (a new Xcode): `xcodebuild -downloadComponent MetalToolchain`,
  which asks for no password.
- **App Intent descriptions naming Apple products** ("iPhone", "Siri"): App Store Connect
  rejects the build while processing it. Say "device".
- **Not listed in TestFlight on the phone:** likely an internal tester who never accepted
  the invitation (not yet confirmed). Resend it (App Store Connect API,
  `betaTesterInvitations`) and have him tap View in TestFlight in the email. TestFlight
  names the app `Jot..`, from its App Store record. (Dec 8: build was available, app absent.)
