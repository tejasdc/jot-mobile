# Write with your voice: as built

Design and his words: [the plan](plans/2026-12-11-write-with-your-voice.md). This page says what the code
does today and what has only been compiled on Linux.

## One mark, defined once

`ios/HEXShared/Jot/SpokenMark.swift` holds the editing mark (`word`, "hashtag" now), the optional
ending phrase (`endingPhrase`, "back to text"), the "keep the original" phrases and the bookmark
phrases. Changing the word is changing `word`. Settings › Dictation › Command word still overrides it
per phone; its starting value is `word`. The writer bench writes the mark as `{mark}` in
`ios/bench/writer/cases.json`, and `scripts/command-word-test.py` reads both words from the same file.

A mark and its instruction run to the end of the sentence, to the ending phrase, or to the end of the
recording, whichever comes first. The ending phrase also counts when said right after the sentence that
ended the instruction. The words after it are writing again.

## What an instruction changes (the target order)

1. A passage the instruction names: a quoted phrase, "the pizza bit", "the first sentence", "the last two
   sentences", "the whole draft". "Scratch that" and counted removals delete exactly.
2. Words dictated before it in the same recording (the sentence before it; "that" is that sentence).
3. With nothing before it in the recording: the selection, else the last dictation if the field still
   holds it (the Rewrite menu item does exactly this, with the same reading), else the keyboard says
   "Nothing to revise" and inserts nothing. "That" and "it" are then the whole text.

There is no timer. Rewrite stays in the Jot key menu.

## Keep the original

Every change leaves the exact earlier text in `JotChangeLog` (App Group, eight newest): a rewrite's
original, or for spoken edits inside a dictation the words as dictated (kept on that dictation's History
entry as `beforeInstructions`). The mark plus "keep the original" / "undo" / "put it back" with nothing
before it puts that text back, never a regenerated one, and can itself be undone the same way.

## Margin ink and the change in place

The live preview sets the mark and its instruction in the margin ink (`JotLedger.marginInkUI`: amber on
a dark keyboard, a red-brown on a light one) on a faint tint. With type-as-I-speak, `SpokenCommands.writing`
filters them out before anything is typed into the app. When a change applies, the keyboard's strip shows
the replaced words struck through and the new ones in the margin ink for 3.5 seconds (`JotChangeNote`),
then returns to what it was.

## Registers

My style adds a short occasion guide to his own guide (`WritingRegister`): chat when the box shows a
Send/Go key, email when a greeting or sign-off is above the cursor, notes only when he sets Format to
Notes, otherwise nothing is added. iOS gives a keyboard no host app name, so nothing claims one. The
Format row in the Jot key menu is the visible one-tap override (Automatic, Email, Chat, As spoken,
Notes). The four guides are starting points kept in the App Group (`jot.myStyle.register.<name>`);
there is no editor for them yet.

## Bookmarks

"Mark this paragraph [as the plan]" remembers a paragraph (inside a dictation: the paragraph the words
before it became; alone: the last dictation's last paragraph). "Go back to the marked paragraph and
make it shorter" (or "…the plan paragraph…") changes that paragraph where it stands if its dictation
is still in the field as Gari wrote it. Eight bookmarks are kept.

## Not yet run

Everything under `ios/` that is UI or Apple-only (the strip, the preview ink, the keyboard hooks, the
bookmarks' keyboard flow, the command-word runner) was written without Xcode. Linux covers the
splitter, the pipeline, change log, change marks, registers and bookmarks (`scripts/linux-check.sh`).
On the Mac: build, then on a Simulator or phone try each of the above, then

```sh
python3 scripts/writer-bench.py                  # new cases; the recorded score is stale until this runs
python3 scripts/command-word-test.py --quick     # then without --quick; see its header
```
