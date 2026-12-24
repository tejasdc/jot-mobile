# Hex parity review

Tejas asked for "a review process that goes through me and does a hex feature parity test"
(Dec 8). This is that review: a short list he runs in his own use, with Hex installed beside
Gari if he wants to compare. No agent drives his phone for it.

## How parity is kept

- Gari is Hex's iPhone app with Jot's features added through small hooks (`ios/HEX_HOOKS`).
  The base release is `ios/HEX_BASE`; the daily "Jot follows Hex releases" check merges each
  new Hex App Store release (`scripts/hex-sync.py`).
- Of Hex 1.0.6's 420 files under `ios/`, Gari lacks 38, all of them non-features: the feedback
  form, Anomaly links, What's New pictures, the research and typing-lab targets, and Hex's
  release scripts. Re-run with
  `comm -23 <(git ls-tree -r --name-only ios-beta-appstore-<v> -- ios | sort) <(git ls-tree -r --name-only HEAD -- ios | sort)`.

## Deliberate differences

| Hex | Gari | Why |
| --- | --- | --- |
| Hold the dictation key to talk | Tap the Gari key to dictate; hold it for the menu | His request for the hold menu (styles, Rewrite, Fill). The dictation bar and the voice-only keyboard keep Hex's hold-to-talk. |
| Space is held when a space already follows the cursor | Space always types | Failure case: a mid-text space did not appear. |
| Passwords chip skips email boxes | Offered on email boxes too | iOS shows saved passwords only on Apple's keyboard. |
| No domain endings | Hold the dot for .com and others | Apple's keyboard offers them. |
| Parakeet in the keyboard up to 15 s, 90 s / 400 word learning limits | No length limits | His Dec 10 request. |
| Hex's look | Ledger design, ಗರಿ wordmarks | "Where is all of our design language?" |

## His check (in normal use, about ten minutes)

1. Typing: letters, numbers, symbols, accents (hold a letter), shift and caps lock, delete
   word by word (hold delete), cursor moving by dragging the space bar.
2. Suggestions and autocorrect above the keys; backspace right after an autocorrection
   restores what he typed.
3. Dictation from the keyboard: tap the Gari key, speak, tap the tick; the words arrive and the
   wave moves while recording. Try one longer than a minute.
4. The dictation bar's hold-to-talk and the voice-only keyboard (globe key) still work as in Hex.
5. Languages: switch keyboard language; dictate in a second language if he uses one.
6. Paste chip, the emoji keyboard, and the return key's label changing (Send, Search, Go).
7. Key colours and themes in Settings, and the keyboard in dark mode.
8. Anything Hex does that Gari does not: tell the Gari thread, and it becomes a fix.
