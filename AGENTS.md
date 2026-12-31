# jot-mobile

The app is named **Gari** everywhere he reads it [decision: product-name-is-gari]. The Home
Screen name is **Ga·ri** [decision: app-name-spelled-with-middle-dot]; the space bar says only
**ಗರಿ**; the app's own wordmarks (header, setup screens, Live Activity) are ಗರಿ with
"ga·ri" smaller beside it [decision: wordmarks-lead-with-kannada]; sentences, permission strings
and Settings paths say Gari. It was
called Jot, and the repository, bundle IDs, App Group, URL scheme, `Jot.app`, the App Store
Connect record and the `Jot*` code names stay so that updates install over it and its data
survives. Where this file says Jot it means that code and its history. New user-visible text
says Gari; in Hex's files the name comes from [the rebrand](scripts/rebrand-hex.py), never
from a hand edit.

Gari's iPhone app is Hex for iPhone (github.com/anomalyco/hex, MIT, Copyright 2026
Christopher Langton), rebranded, with Jot's own features inside its dictation pipeline.
Why: [docs/plans/2026-12-08-jot-on-hex.md](docs/plans/2026-12-08-jot-on-hex.md).

## Build and ship

- [Gari Android](docs/android.md) is built and reviewed separately from TestFlight. The Android subtree tracks the tag in `android/HEX_BASE`. Release APKs go to the dedicated Mac signer. The ItemOS coordinator owns physical installation.

- `./build.sh` generates `ios/HEXMobile.xcodeproj` from `ios/project.yml` (XcodeGen
  2.46+, Xcode 26+). The project, scheme and targets keep Hex's names; the app is
  `Jot.app` (shown as Gari), module `HEX`.
- Tests: [TESTING.md](TESTING.md). Without Xcode, `bash scripts/linux-check.sh`
  compiles the pipeline and runs the command and My style tests in Docker; it does not
  type-check the UI or the Apple model code.
- Use a real iPhone for acceptance: the Simulator has no microphone or Neural Engine.
- For iteration and “install it on my phone”, use the Mac direct install in
  [the TestFlight runbook](docs/testflight.md#install-directly-from-the-mac).
- **Agents do not release.** Push a finished change to `jot-on-hex` with its `Update-note:`;
  every other day the "Gari release review" conversation reviews everything since the last
  upload for keyboard security, writes the changelog and ships ([release review](docs/release-review.md)).
  `scripts/testflight.sh` refuses any build without a passing review of that exact code. An
  urgent fix: ask that conversation for an out-of-cycle review.
- Public release mechanics: [the TestFlight runbook](docs/testflight.md), under Jot's existing App Store
  Connect app. Every release states whether it changed the landing page
  (`JOT_LANDING_DECISION`, runbook "Landing page"); the script refuses without it.

## Hex upstream

- Remote `hex-upstream` = `https://github.com/anomalyco/hex.git`.
- `ios/` is Hex's `ios/` (brought in as a squashed `git subtree`) with Jot on top. The release it
  is built on is `ios/HEX_BASE`. First base: `ios-beta-appstore-1.0.6`.
- Every App Store release passed review with the in-keyboard microphone
  (`ios/HEXKeyboard/KeyboardWebCapture.swift`): keep that file as Hex has it.

### Following Hex

A daily Concierge schedule, "Jot follows Hex releases", runs `python3 scripts/hex-sync.py check`.
In a Jot worktree, run `python3 scripts/hex-sync.py merge ios-beta-appstore-<version>`.
It rebrands both Hex releases before comparing them. A missing or ambiguous declaration stops
the merge and names the affected rule. Resolve conflicts by keeping Hex's fixes and Jot's
features, then stage the resolution and run the printed `finish` command. Ask Tejas
only about conflicts that change what he gets. `bash scripts/linux-check.sh` exits 75 (prints `DEFERRED:`) when the Swift image is not cached and the
disk has no room to download it: that is neither a pass nor a failure. Do not push or ship the merge on it,
record "deferred: Swift image not cached, server disk below floor", and let the next firing redo the check
(the validation requirement is unchanged). Run it from a checkout of `origin/jot-on-hex`, never an old worktree.
Check new screens for Ledger styling and push; the
[release review](docs/release-review.md) ships it.

## What differs from Hex

- Settings › Autofill manages details for the Gari key’s hold menu › Fill and for field-matched suggestions. Private details use the iOS AutoFill provider and a separate, biometric Keychain group. See [Gari Autofill](docs/plans/2026-12-20-gari-autofill.md).
- [The rebrand](scripts/rebrand-hex.py) applies Gari's name and Jot's signing identifiers
  and removes Hex feedback, Anomaly links, What's New content, research targets, and release tooling.
- [The brand assets](docs/design/brand-assets.md): Gari's curled sheet and feather, in colour, is
  the app icon, the still picture on both keyboards' key, the mark in setup and the Live
  Activity, and, in the app only, the writing motion on the launch, listening and processing
  screens (`JotGariArt`, `JotGariViews`: a still sheet, a quill that crosses it and ink behind
  the nib, at a calm handwriting pace, from two pictures cut by `scripts/gari-art.py`). On a
  keyboard only the wave moves [decision: keyboard-key-is-a-tick-while-recording]: while
  recording the key is Hex's amber tick, tap to finish; while transcribing and at rest it is
  the still mark (`JotGariKey`). Judge any change to the motion by rendered frames. [Ledger](docs/design/brand-assets.md)
  still supplies the colors, wordmark and themes. Jot's
  additions live primarily in `ios/*/Jot/`, with small hooks into Hex. One shared dictation
  pipeline splits spoken instructions off at the command word and applies them through [the writing pipeline](docs/writer-bench.md), including precise trailing sentence deletions; if it can't, the words go in without the instructions and the keyboard says why. Every call that edits his words (instructions, My style, Rewrite) uses Apple's `.permissiveContentTransformations` guardrails; a refusal is retried once (`OnDeviceWriting.edit`), and the exact error case goes on the dictation record. A change to those prompts is scored on the Mac's on-device model before release (`docs/writer-bench.md`; `scripts/testflight.sh` enforces it). My style falls back to Polished when
  its checks fail, and History stores one file per dictation in the App Group. Dictation is formatted for the kind of text box (`DictationDestination`), and a learning ledger (`LearningLedger`) records how he edits each dictation, automatically through Hex's edit tracker or by pasting a correction in History, and teaches My style. Saved passwords show only on Apple's keyboard, so Jot also offers Hex's Passwords chip on email boxes (`JotSignIn`) and has a Passwords row behind More in the Jot key menu. A tap on the J. key dictates; holding it still for 0.5 s (UIKit long press, `JotKeyGesture`) opens the menu without recording, and he slides to a row and lifts: a style is chosen and dictation starts, lifting anywhere else closes it, and resting on a row with a chevron opens its page (`JotMenuSlide`; a page never picks anything until the finger moves). The key has no hold-to-talk (the bar and the voice-only keyboard keep Hex's) and a drag without the hold opens nothing. The first page is Polished, My style, Verbatim, Rewrite, the selection rows and More, plus the chosen style if it is Casual or Notes; Casual, Notes, Format, History, Passwords, language, translation and Open Jot are on More, and rows that would be squeezed take the keyboard's full height beside the key. Holding the dot in web, email and search boxes offers domain endings (`JotDomainEndings`). His thnkr.ing vocabulary syncs both ways (`JotVocabulary`, `JotVocabularySync`; contract in thinkering, credential fetched by `scripts/testflight.sh`). Backspace straight after a space autocorrection restores the typed word (`JotBackspaceUndo`). The space bar always types its space, also mid-text (Hex holds it there). Every keyboard dictation leaves a record (`DictationRecords`, App Group `DictationRecords/`): engine and why not Parakeet, live words, each pipeline step, writing-model calls, timings, inserted text, later edits, and a clone of the audio (200 records, 500 MB of audio; what the server already has is dropped first). History shows it as "How this was made" and "Share dictation records" exports a zip of `records.jsonl` and audio. The records and audio are uploaded to his server (see below). The app's own dictations have none yet. Rewrite in the Jot key menu (`JotRewrite`) records a spoken change and has Apple's on-device model apply it to the selection, else to the last dictation Jot inserted, including edits made inside it while its ends are unchanged. When the field shows only the dictation's end, `JotHiddenText` walks the cursor back, matches every window, and only then deletes window by window; a mismatch leaves the text as it was, and the rewrite's Undo goes the same way. The reply may be longer than the text; only a chatting or runaway reply is refused; the instruction is taken before the pipeline, so it is never inserted, Undo restores the original, and each use is on the record (`rewrites`). Only an action he picks rewrites this way, with no server call. Parakeet V2 in the keyboard also listens for a curated speech list (`JotSpeechList`, at most 100 words): the ones he picks with Listen for this (select a word, Jot key menu) plus `speechList` from the vocabulary payload; no code on the phone adds words, because deciding what is a mishearing is the nightly review's job, on the server [decision: jot-nightly-agent-reviews-corrections]. `JotWordBooster` runs FluidAudio's CTC vocabulary boosting with strict thresholds, using a second 103 MB model the app downloads beside Parakeet (`JotWordModelDownload`); its keyboard memory is unmeasured, so every dictation's record keeps the text before and after the swaps, the swapped words, or why the list didn't run. The payload's optional `rewritePrompt` is added to My style's instructions. For rates: `engine` says who served it, `parakeetFallback` why not Parakeet (a fixed code), `attempts` each transcription with iOS's memory warnings (one never `ended` is the keyboard dying in it), and `transcriptionSecondsPerAudioSecond` the speed; only 200 records are kept.
- Verification codes from his email and texts show as a strip chip ("482913 · Google") that types them once, for five minutes, after which the keyboard deletes the stored code too (`JotCodes`, full keyboard only; iOS gives such codes only to Apple's keyboard). His server sends a sealed silent push to the app without a notification; the app opens it into the shared code keychain item, which the keyboard reads, and the notification extension still handles older alert pushes. The pairing keys are in `com.jot.mobile.Jot.codekeys` (app and extension): never give the keyboard that group: it never polls or uses the network. The extension has no App Group (the release key cannot sign it with one; [TestFlight runbook](docs/testflight.md)). Pairing is Settings › Keyboard › Verification codes on the keyboard › Turn on (`JotPush`; contract in thinkering): a sheet explains approval first, every failure shows its reason with Try again, and the passkey approval stays because agents can read the server's upload credential, so approval is what stops one enrolling itself. Never log a code or let it reach a dictation record.
- The Paste chip also takes copies that carry only formatted text (HTML, web archive, RTF, flat RTFD) and types them as plain text with paragraphs and lists (`JotClipboardText`; no WebKit in the keyboard). iOS adds plain text to HTML and web archive copies, so `hasStrings` is true for them and `.string` runs the system HTML importer; only plain text listed before any RTF is the app's own (Simulator, iOS 27.2). Offering reads type names only; a tap makes one read of one representation. Each keyboard dictation record's `clipboard` holds the pasteboard's type names, item count, `hasStrings`/`hasURLs` and why Paste would not show (`JotClipboard`), never contents; `scripts/jot-health.py` prints the newest five. It exists to learn what Gmail copies, which the Simulator can't show.
- Dictation records go to thnkr.ing (write-only; contract in thinkering, docs/architecture/capture-surfaces.md, "Jot dictation archive"). Only the app reads, shrinks or sends them (`DictationUploader`, `DictationUploadQueue`, `DictationUploadAudio`), in an iOS processing task, which runs only while the iPhone is idle, and briefly after he leaves Jot; it stops when a Jot keyboard is on screen. The keyboard only asks iOS for that task (`DictationUploadTask`), so he need not open Jot. Keep upload work out of the keyboard and off the dictation path. Recordings wait for Wi-Fi. Bookkeeping is in `DictationRecords/Upload/`. The credential is fetched by `scripts/testflight.sh`; a build without it sends nothing. iOS decides when the task runs, and swiping Jot away in the app switcher is expected to stop it until Jot is next opened.
- A keyboard recording outlasts a brief hide (`JotHiddenRecording`; Hex ends it at once): a screenshot's preview, Control Center or a quick look elsewhere. For 30 s the microphone stays open (iOS's orange dot shows) and a keyboard back in the same field carries the same dictation on, one audio file and one result; the view controller is usually new, so the recording is handed over inside the keyboard process. It ends with what was said, held as Paste dictation, after 30 s, in another field, on a new dictation, or when iOS is about to suspend the keyboard. What was said up to the hide is also closed to disk, so a keyboard iOS ends still leaves it. Rewrite instructions still end on hide. "Same field" (`JotSeenField`) is UIKit's document identifier or, because that changes when the same field loses focus or its app is backgrounded (Simulator), the same kind of box with the same text at the cursor. Apple documents nothing about what a hidden keyboard's microphone gets, so each record keeps `endedBecause`, `hides`, `hiddenSeconds` and `hiddenAudioSeconds` (what arrived while hidden), and `scripts/jot-health.py` prints them. A call and an alarm both end as `interruptionTimeout`; a keyboard can't tell them apart without CallKit.
- No length limits where Hex has them: Parakeet in the keyboard takes any recording (FluidAudio reads it from disk past one 15 s window), and a dictation of any length is followed for learning until it is sent, the field changes or the keyboard goes (Hex: 90 s, 400 words, 60 s). `JotWordDiff` keeps a long diff's memory linear. iOS shows a keyboard only the text near the cursor, so the tracker keeps a copy of the field (`JotDictationCopy`) and applies each visible window's changes to it: edits anywhere add up. A window that fits two places equally well (a repeated sentence seen alone) or none changes nothing, because a missed edit costs less than a wrong one.
- Writing with his voice (`SpokenMark`, `JotChangeLog`, `JotChangeNote`, `WritingRegister`, `JotBookmarks`): one spoken mark and ending phrase defined once; an instruction with nothing before it revises the selection, else the last dictation, else nothing; "keep the original" restores the exact earlier text; margin ink in the preview; registers from the box; bookmarks. [What each does and what is unrun](docs/write-with-your-voice.md). `scripts/command-word-test.py` measures candidate words on the Mac.
- The Linux check and TestFlight upload enforce the per-file limits in `ios/HEX_HOOKS` against the
  files on disk. Run `python3 scripts/hex-footprint.py` to see the changes still made by hand.
  The count excludes Jot-only files, mechanical changes and Hex's test suite.

Identifiers (bundle IDs, App Group, team) are in the TestFlight runbook.

## Asking Tejas to do something on his phone

Only after an agent has run that exact path on his iPhone (direct install, `devicectl`) or the nearest real stand-in. Give numbered steps starting from the Home Screen, with what he will see at each. Add no step he did not ask for unless it protects his data in a way he would choose. On 2026-12-11 a pairing step nobody had tried from the phone led to an unreachable page.

## Reporting problems outside Jot

What Tejas asks for in a thread goes straight to the Inbox router as a work request, never as `report`: a report is a proposal he has to accept, and he dismissed one filed for something he had already asked for (2026-12-10). File a report only for a problem you found yourself and doubt he wants worked [decision: agent-found-work-waits-for-his-accept].
