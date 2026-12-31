# Release review: how Gari reaches TestFlight

Gari's keyboard sees everything Tejas types: messages, passwords, verification codes. So no
agent releases a build after finishing a change. Changes are pushed to `jot-on-hex` with their
`Update-note:`, and every other day one reviewer reads everything since the last upload, writes
a plain changelog and ships only if the review passes. Tejas, 2026-12-14: "Since we're using
this keyboard for a lot of sensitive information, we need to make sure that when we publish
changes, someone actually takes a look at them … maybe it's worthwhile to do it only every
other day … notify me if there's anything that needs my approval or anything worth flagging."

## The parts

| Part | Where it runs | What it does |
| --- | --- | --- |
| "Gari release review" (`session:WzIsMTE3NzMsMV0`) | Repeating Concierge conversation on the server (project jot-mobile, Claude Opus), daily at 10:00 New York | Runs the steps below. A release happens once 44 hours have passed since the last upload, so every other day. |
| `scripts/release-review.py status` | Server | Reads the last upload (revision, time) from the Mac's upload receipt over SSH, lists the changes since, their update notes and the risk scan; says whether a release is due. |
| `scripts/release-review.py record` | Server | Writes the review record `docs/release-reviews/<date>-<commit>.json`: the exact code (a hash of `ios/`, `build.sh`, `scripts/`), the range reviewed, verdict, findings, flags and changelog. |
| `scripts/release-review.py check` | Mac, inside `scripts/testflight.sh` | Refuses a release unless a passing record matches this exact code, covers everything since the last upload, and the last upload is 44 h old (or the record is out of cycle). Writes the changelog as TestFlight's What to Test. |
| "Jot Ledger look: build, screenshots, TestFlight" (`mac/session:WzIsNDQxLDFd`, Codex on the Mac) | Mac | Asked by the review to run `scripts/mac-build.sh testflight <commit>`, which ships exactly the reviewed commit even if the branch moved on. Server agents cannot send that script to the Mac over SSH (a Concierge rule refuses it). |

Software enforces the gate and the cadence; it cannot tell who wrote a record. Only the
release review conversation writes records; an agent never reviews its own change.

## Each firing

1. In the conversation's own worktree (`/root/workspace/jot-mobile/.wt/gari-release-review`):
   `git fetch origin && git checkout --detach origin/jot-on-hex`, then
   `python3 scripts/release-review.py status`.
   Exit 10 (nothing new) or 11 (too soon): outcome `done`, nothing else. Exit 12 (Mac asleep):
   `done`, unless the last upload is over four days old with changes waiting; then `response`
   saying the release waits on the Mac being awake.
2. Due (exit 0): read the whole diff `git diff <base>..<head> -- ios build.sh scripts`, not only
   the scan. A Hex upstream merge is read as Hex's code arriving in the keyboard.
3. Check every point of the checklist below. Write the findings (each scan item: what it does,
   why it is safe or not) and the changelog.
4. `python3 scripts/writer-bench.py check` must pass; if the score is stale, ask the Mac session
   that does Gari releases to rerun the bench and commit it, and ship at the next firing.
   Exit 75 (`DEFERRED:`) from `scripts/linux-check.sh` or the bench means the Swift image is not
   cached and the server disk is below its floor: neither a pass nor a failure. Ship nothing on
   it, record "deferred: Swift image not cached, server disk below floor", and check again at the
   next firing. Run checks only from the fresh `origin/jot-on-hex` checkout of step 1.
5. Pass: record with `--verdict pass`, commit the record alone ("Release review <date>"), `git push origin
   HEAD:jot-on-hex` (rebase on conflict; the record's code hash is unaffected), then decide the landing
   page per [the TestFlight runbook](testflight.md#landing-page) and ask the Mac release session
   (`sessions ask mac/session:WzIsNDQxLDFd --requested-effect work --return-to-requester`) to
   run, on the Mac, `JOT_LANDING_DECISION='…' bash scripts/mac-build.sh testflight <full commit>`
   and reply with the last lines. Its reply comes back to this conversation; a failure there is
   reported to Tejas with `response`.
6. Hold: record with `--verdict hold`, push it, ship nothing. A problem an agent can fix goes as
   a work request to the session that made the change (or the Gari keyboard session); the next
   firing reviews the fix.
7. Outcome: `done` for a clean release (the changelog is in TestFlight, where he looks for
   builds [decision: testflight-builds-keep-tester-email-quiet]). `response` with the finding in
   plain words when the review holds something, records a `--flag`, or ships out of cycle.
   Anything only he can decide (a change that sends keyboard text somewhere new, a new
   permission) is held and put to him in that response, with what he can say to let it through.

## Checklist (keyboard and what it can reach)

The baseline, as of 2026-12-14: the keyboard has open access and makes exactly one kind of
network call, the vocabulary sync with thnkr.ing (`JotVocabularySync`). Hex's in-keyboard
microphone (`KeyboardWebCapture.swift`) stays as Hex has it.

- **Network.** No new network call, endpoint or web view in keyboard code (`ios/HEXKeyboard`,
  `ios/HEXShared`). Nothing typed, dictated or pasted is sent anywhere new, from any target.
- **Keychain and App Group.** The keyboard has only `com.jot.mobile.Jot.codes`; never
  `com.jot.mobile.Jot.codekeys`. No new keychain group or App Group on any target.
- **Codes.** A verification code is never logged, written to a dictation record, kept past its
  five minutes or typed more than once.
- **Logs.** No new log line carries typed text, dictated text, clipboard contents or codes.
- **Dictation records and uploads.** What leaves the phone changes only as the thinkering
  contract says; uploads stay out of the keyboard.
- **Entitlements, Info.plist, privacy manifest, packages.** Every new entitlement, permission
  string or third-party package is named in the findings with why it is needed.
- **Public build.** Nothing from `ios/personal/` or a server credential reaches the public
  build (`scripts/testflight-verify-ipa.py` also checks).
- **Release scripts.** A change to the release scripts or this gate is read as a change to the
  gate itself and flagged to Tejas.

## Changelog

What to Test is the changelog, at most 4000 characters, in plain words for him: one line per
improvement he could notice, what to try first, then fixes. No code names, no commit IDs.
Built from the changes' `Update-note:` lines, rewritten where they are vague.

## Out of cycle

An urgent fix (a crash, something broken on his phone) need not wait: ask the "Gari release
review" conversation to review now (`status --now`, record with `--out-of-cycle "<why>"`). The
record carries a flag and the firing tells him.
