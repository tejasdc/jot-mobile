# Write with your voice — Gari's philosophy and the features it asks for

Source: Tejas's ChatGPT conversation "Dictation Reinvention" (Dec 11, 2026), full text kept at
`tmp/dictation-reinvention-chatgpt.md` in the main checkout (not committed; it is his private chat).
His feedback in that conversation overrides ChatGPT's proposals where they differ.

## His words (the brief)

- "the superpower that we unlock is like being able to … in the flow and really change things … have a stream of
  consciousness that you keep talking through but … when you realize you made a mistake … scratch that … rewrite in a
  really beautiful way."
- "Writing with voice is a useful concept. Write, not dictate with voice. Because … dictation is something everyone
  knows that you can do. But writing … is a different process."
- He rejected "Speak in drafts" ("doesn't even make sense") and the bottom example copy of ChatGPT's first answer.
- Keep: "when you write, your thoughts are spatial. You can go backwards, cross something out, insert"; weaving;
  marginalia; and above all the feather: "an instrument of flight … to wander, to fly. But also in the hands of human,
  it's an instrument of inscription … the freedom of wandering thought and the precision of written sentence …
  capture all of these things and keep continuing forward in every single copy."
- Invocation: not convinced by the proposals; "red pen was good"; slash is not; maybe start and end invocations;
  "quill quill" worth exploring; "Gari" as a spoken word is doubtful. He will choose the final word.
- Combine "on second thought" with Rewrite: no timer, no extra button that confuses people.
- Implement the interface ideas: how an instruction looks as it is detected and how the change appears.
- Writing in layers: different style per app (messages, Slack, email) if the keyboard can tell.

## The founding philosophy (verbatim passages he kept)

When you write, your thoughts are spatial. You can go backwards. Cross something out. Insert something between two
sentences. Return to your opening paragraph after discovering what you actually meant in the fifth.

When you speak, your thoughts are temporal. One word follows another. Everything you've already said is in the past.

Dictation has largely inherited that limitation of speech. Gari has the opportunity to remove it.

The feather begins as an instrument of flight and becomes, in human hands, an instrument of inscription. There is a
lovely relationship between the freedom of a wandering thought and the precision of a written sentence.

A manuscript has two layers: what the author is writing, and what the author is saying about the writing. Gari gives
spoken language its own invisible margin.

A specific passage is one thread within a larger piece of writing. When you ask Gari to change a sentence, it
shouldn't unravel everything around it.

The magic isn't that a machine can find the words for you. It's that, for a moment, your spoken words haven't
disappeared into the past. They're still there, within reach, waiting for your second thought.

We are not building a machine that writes for you. We are building an instrument with which you can write.

## Features to build (acceptance criteria)

1. **One spoken mark, everywhere.** The editing invocation is one configurable phrase (today "hashtag"), defined in one
   place, so the word he picks is a one-line change. It means the same thing in every situation; only its target
   changes, in this order: a passage named in the instruction; selected text; the preceding passage of the current
   dictation; the last dictation if it can still be found in the same field. If none applies, Gari says it has nothing
   to revise and inserts nothing wrong. No 30-second timer. The Rewrite menu item stays as a visible shortcut.
2. **Ending an instruction.** Stopping the recording ends an instruction. An optional return phrase (candidate "back to
   text") ends it mid-recording so the following words are writing again. Same single-definition rule.
3. **Margin ink while speaking.** In the live preview, words recognised as an instruction appear in a distinct ink
   (feather mark, amber/red-brown), separate from the writing. With type-as-I-speak on, instruction words never reach
   the app's text field.
4. **The change shown, then the margin recedes.** When an edit applies, the replaced words show struck through and the
   new words appear in place, briefly, before only the writing remains.
5. **Keep the original ("stet").** Saying the mark plus "keep the original" (or undo) restores the exact earlier text
   from history, never a regenerated approximation.
6. **Writing registers.** My style gains per-occasion profiles (chat, email, notes), chosen from what the keyboard can
   actually see (field type, return key, surrounding text; the host app's identity is not available on iOS 26.4+),
   with a visible one-tap override; uncertain cases fall back to his normal style.
7. **Spoken bookmarks** (lower priority): "mark this paragraph [as …]" and later "go back to the marked paragraph and …".

## Tests (required before anything is advertised)

- Writing-model bench (Mac, Apple's on-device model): the four landing demonstrations, run 6+ times each: deletion
  ("scratch that"), targeted replacement ("change Tuesday in the first sentence to Thursday"), tone ("make that softer
  but keep the disagreement"), structure ("make that a checklist"); plus restore-original and targeting of last
  dictation / selection.
- Invocation recognition: synthesized and real recordings, several voices, through the speech engines Gari ships,
  for hashtag, Quill quill, Red quill, Red pen, Ink note (and "back to text"): how often each is heard exactly
  (missed-command rate), and how often each fires falsely on ordinary dictation without the word (false-activation
  rate). Report a table.

## Copy direction

Headline "Write with your voice." Second line "Not just dictate." Demonstrations show You say / Gari writes for
operations conventional dictation cannot do. Name section: feather → quill → leaf/page; the dictionary entry stays.
No "free" selling point; open source and built on Hex acknowledged. Every claim verified against code and the bench.
