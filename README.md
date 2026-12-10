# Jot

> Think out loud. Get it written your way.

On-device dictation for iPhone, with a full keyboard that dictates where you type.
Speech becomes text on the iPhone. A build set up with your own server also sends it the
keyboard's recordings and dictation records, while the phone is idle.

Jot is built on [Hex for iPhone](https://github.com/anomalyco/hex) by Anomaly
(MIT, Copyright 2026 Christopher Langton; the licence is in [ios/LICENSE](ios/LICENSE) and
in Settings › Acknowledgements).

## What it does

- **Dictate from the keyboard** without leaving the app you are in, or from Jot, the
  Action Button, Control Center or Shortcuts.
- **A full keyboard:** autocorrect, learning how you type, swipe typing, languages and
  layouts, emoji, clipboard.
- **Styles:** Polished, Casual, Notes, Verbatim, and **My style**.
- **My style** turns thinking out loud into finished writing in your voice with Apple's
  on-device model, following a style guide you can edit (Settings › Dictation › My style).
  When it can't, the dictation goes in as Polished and Jot says why.
- **Spoken commands** in the same breath. Say the command word (default "hashtag"), then:
  - remove / delete / scratch that, the previous paragraph, the last three words, everything
  - replace X with Y
  - new line, new paragraph
  - make that a bullet, a list, a question
  - capitalise that, all caps, quote that
  - undo last command
  - anything else ("make that more polite") goes to the on-device model

  A command that can't be applied leaves your words as spoken and says so.
- **History:** every dictation on this iPhone, with what you said beside what Jot wrote.

## Build

See [AGENTS.md](AGENTS.md).

## Requirements

iOS 18 or later. Dictating inside the keyboard needs iOS 26; My style and free-form
spoken commands need Apple Intelligence.

## Related

[Jot for macOS](https://jot.ideaflow.page), the desktop sibling.
