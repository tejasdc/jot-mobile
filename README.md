# ಗರಿ Ga·ri

> Think out loud. Get it written your way.

Gari is a keyboard for iPhone that turns what you say into text, in any app. Speech becomes
text on the iPhone itself. Say “hashtag” and a change, and Gari rewrites what you just said
before it reaches the text box. A build set up with your own server also sends it the
keyboard's recordings and dictation records, while the phone is idle.

Install the public beta from [gari.tejas.nyc](https://gari.tejas.nyc/).

## What it does

- **Dictate from the keyboard** without leaving the app you are in, or from Gari, the
  Action Button, Control Center or Shortcuts.
- **A full keyboard:** autocorrect, learning how you type, swipe typing, languages and
  layouts, emoji, clipboard.
- **Styles:** Polished, Casual, Notes, Verbatim, and **My style**.
- **My style** turns thinking out loud into finished writing in your voice with Apple's
  on-device model, following a style guide you can edit (Settings › Dictation › My style).
  When it can't, the dictation goes in as Polished and Gari says why.
- **Spoken commands** in the same breath. Say the command word (default "hashtag"), then:
  - remove / delete / scratch that, the previous paragraph, the last three words, everything
  - replace X with Y
  - new line, new paragraph
  - make that a bullet, a list, a question
  - capitalise that, all caps, quote that
  - undo last command
  - anything else ("make that more polite") goes to the on-device model

  A command that can't be applied leaves your words as spoken and says so.
- **History:** every dictation on this iPhone, with what you said beside what Gari wrote.

## Build

See [AGENTS.md](AGENTS.md). Code names, the repository and the bundle identifiers still say
Jot, the app's earlier name, so that updates install over it and its data survives.

## Requirements

iOS 18 or later. Dictating inside the keyboard needs iOS 26; My style and
spoken instructions need Apple Intelligence.

## Free and open source

Gari is free and open source under the [MIT licence](LICENSE): use it, change it, share it.

## Acknowledgements

Gari is built on [Hex for iPhone](https://github.com/anomalyco/hex) by Anomaly
(MIT, Copyright 2026 Christopher Langton; its licence is kept in [ios/LICENSE](ios/LICENSE)).
Speech recognition runs on [FluidAudio](https://github.com/FluidInference/FluidAudio) with
NVIDIA's Parakeet models, and the ಗರಿ lettering is set in Noto Serif Kannada. Every
third-party licence is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and in the
app under Settings › Acknowledgements.
