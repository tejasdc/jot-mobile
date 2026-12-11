# Gari features

The source of truth for what Gari does, what state each feature is in, and how much the landing page should make of it. Evidence paths are on the `jot-on-hex` branch unless they name a landing file. The landing page build reads this table: every feature ranked 1 or 2 must appear on the page, found by its page text (last column), or the build fails.

Ranks: **1** the headline features; **2** reasons to want Gari that the page must state; **3** worth a line when there is room; **4** not for the public page.

| Rank | Feature | What it does for you | Status | Evidence | Page text |
| --- | --- | --- | --- | --- | --- |
| 1 | Hashtag edits | While you dictate, say “hashtag” and an instruction, and Gari edits the words you just said before typing them. | shipped (needs Apple Intelligence) | `ios/HEXShared/Jot/SpokenCommands.swift`; `ios/HEXMobileTests/SpokenCommandsTests.swift`; `docs/writer-bench.md` | Say “hashtag” |
| 1 | Learning from your corrections | Correct a misheard word the same way twice and Gari can reuse the fix in later dictations, unless you have corrected that word in different ways; My style can use your other edits as examples. | shipped | `ios/HEXShared/DictationCorrections.swift` (`DictationLearningRule.minimumCount = 2`); `ios/HEXMobileTests/DictationLearningTests.swift`; commit `4c6442893` (edits anywhere in a long dictation) | learns from your corrections |
| 2 | Speech recognised on the iPhone | Your voice is turned into text on the phone: Apple’s speech model on iOS 26, NVIDIA’s Parakeet for English from iOS 18. | shipped | `ios/README.md`; `README.md`; `THIRD_PARTY_NOTICES.md` | on your iPhone |
| 2 | Nothing uploaded by the public build | The public build has no server credentials, so voice, text and history stay on the phone. | shipped | `docs/testflight.md` (“a public one with none of the owner's files”) | on your iPhone |
| 2 | Free and open source | Gari costs nothing and its code is public under the MIT licence, built on Hex. | shipped | `LICENSE`; `THIRD_PARTY_NOTICES.md`; `README.md` | open source |
| 2 | Dictation from the keyboard, in any app | Tap the Gari key in the keyboard and talk; the words land at the cursor in any app that allows added keyboards. | shipped (iOS 26 for in-keyboard dictation) | `README.md`; `ios/docs/keyboard.md` | Tap the Gari key and talk |
| 2 | Writing styles | Hold the Gari key to choose how a dictation is written: Polished, Verbatim, and Casual and Notes under More. | shipped | `ios/HEXShared/Formatting/TranscriptFormatter.swift`; `ios/HEXShared/Jot/JotStyleMenu.swift` | writing style |
| 2 | My style | Rewrites a dictation in your own voice, following a style guide and samples you can edit. | shipped (needs Apple Intelligence) | `ios/HEXMobile/Jot/JotSettingsRows.swift`; `README.md` | My style |
| 2 | Rewrite | Pick Rewrite and say a change; Gari applies it to the selected text or your last dictation, and Undo restores it. | shipped (needs Apple Intelligence) | `AGENTS.md` (`JotRewrite`); `ios/HEXMobileTests/JotRewriteTests.swift` | Rewrite |
| 2 | A full keyboard | Autocorrect, swipe typing, emoji, and other languages and layouts, for when you would rather type. | shipped (inherited from Hex) | `README.md`; `ios/docs/keyboard.md` | swipe to type |
| 2 | Undo dictation | One tap takes back the whole dictation. | shipped | keyboard capture in `landing/assets/` history; `ios/docs/keyboard.md` | Undo dictation |
| 3 | Sign-in codes on the keyboard | A code that arrives in Gmail or Messages appears above the keys, sealed to the phone’s own key; one tap types it. | preview (needs your inbox connected and the iPhone approved) | `docs/plans/2026-12-11-verification-codes-push.md`; commits `7e21a8026`, `5d0e1d29e` | Sign-in codes |
| 3 | History | Every dictation is kept on the iPhone, with what you said beside what Gari wrote. | shipped | `README.md` |  |
| 3 | Your own command word | Change “hashtag” to another word in Settings. | shipped | `ios/HEXMobile/Jot/JotSettingsRows.swift` |  |
| 3 | Backspace restores after an autocorrection | Backspace straight after an autocorrection puts back the word you typed. | shipped | `AGENTS.md` (`JotBackspaceUndo`) |  |
| 3 | Dictation from the Action Button, Control Center and Shortcuts | Start a dictation without opening the keyboard. | shipped (inherited from Hex) | `README.md`; `ios/docs/dictation.md` |  |
| 3 | Listen for this | Select a word and tell Parakeet to listen for it in later dictations. | shipped | `AGENTS.md` (`JotSpeechList`); commit `4b2e62d5c` |  |
| 4 | Shared vocabulary with thnkr.ing | Names and proven word fixes sync with the owner’s own writing tool. | private-only (needs the owner’s server) | `AGENTS.md` (`JotVocabularySync`) |  |
| 4 | Nightly correction review | A nightly review on the owner’s server sorts each correction by kind. | private-only | `docs/nightly-correction-review.md`; commit `08aa15d56` |  |
| 4 | Dictation records sent to the owner’s server | The owner’s own build archives its dictation records while the phone is idle. | private-only (the public build sends nothing) | `AGENTS.md`; `docs/testflight.md` |  |

## How learning from corrections works, exactly

- After Gari inserts a dictation it remembers that text. While the Gari keyboard is up, it follows your edits to it, anywhere in the dictation, for about a minute or until you send or leave.
- It then compares what it inserted with what you left, word by word, and stores on the phone what was heard and what you changed it to.
- A word fix made the same way at least twice, with no contradicting fix, becomes a rule: later dictations get that word right in every style.
- Your other edits become examples that My style writes by.
- Deleting a stretch and dictating it again counts as a correction: the words that changed are paired.
- A fix applies to whole words and follows your capitals; it never touches addresses, paths or tags.
- A correction pasted into History teaches it too.
- It sees only edits made with the Gari keyboard, in text boxes with autocorrect on.

Update this file whenever a feature ships, changes state or is renamed, before changing the landing page.
