# Autocorrect that reads the sentence: Jot, thnkr.ing and one shared design

## Why one-word checking keeps failing

"It meant a while lot to me." Every word is spelled correctly. Only the sentence says "while"
should be "whole". Good autocorrect weighs three things, then decides whether it is sure enough
to touch your text:

1. **Typing:** how likely your fingers produced these letters while meaning another word.
2. **Sentence:** how well each candidate fits the words around it.
3. **You:** what you usually mean, and which changes you have rejected.

## How others do it

| System | Documented | Not disclosed |
|---|---|---|
| Apple | A transformer model on the phone since iOS 17, underlined corrections you can tap to undo, and (iOS 27) automatic proofreading in most apps. A 2012 patent describes revisiting an earlier word. | Today's model size, window and thresholds. No new announcement about replacing previous words was found. |
| Hex (and so Jot) | A 38-million-parameter model on the phone reads up to 160 characters before the word; it can revisit the previous word; backspace undoes. | |
| Gboard | Published work on going back to fix an earlier word ("a while lot" → "a whole lot"), only briefly and only when very sure. | Which model runs on a given phone today. |
| Grammarly | Separate steps: propose candidates, score them in context, decide whether to step in. Its iPhone suggestions need its servers. | |

## What you have today

**Jot.** Hex's tap-position decoder plus "Smart context autocorrect" (Settings, Labs). In Jot's
copy it is on by default on iPhones with 6 GB of memory or more, once the model has downloaded
over Wi-Fi. It computes ahead: after each word it works out likely next words in the background,
so typing never waits. It does not look at the first word of a line and sees only one word after
the one it revisits. Not measured on your phone.

**thnkr.ing.** Visible: rules, a typo list and dictionaries, one word at a time, after a 0.9 s
pause. Silent since December 2: a small sentence-context model on your server records what it
would have fixed and changes nothing.

| On your own writing | One-word checker | With the context model |
|---|---|---|
| Your 60 real slips: fixed / wrong | 31 / 1 | 48 / 1 |
| Wrong changes per 1,000 words of clean text | 0.9 | 3.6 |

The silent run has seen little so far: 98 lines and 290 words in its first week. Model time is
3 ms typical, 16 ms at the slow end; waiting in line has reached 4 s at the slow end.

## One design for both

Share the knowledge and the rules for when to act. Keep two engines.

- **Jot** stays entirely on the phone. Text typed into other apps never leaves it.
- **thnkr.ing** keeps its server model.
- **Shared:** names and vocabulary (already syncing), a personal typo list ("what you typed,
  what you meant, how often, on which days"), rejected corrections, and one set of test cases
  from your own mistakes.
- **The sentence gets a veto.** Today the context model runs after the one-word checker, so a bad
  one-word fix can already have replaced your word. The original spelling should stay a candidate
  until the sentence has been consulted.
- **Undo means "not here".** Repeated undo demotes that fix; only "Keep this spelling" protects a
  word for good. Leaving a correction alone proves little.
- **Two correctors, one box.** Since today's fix, Jot and thnkr.ing can both correct in
  thnkr.ing's phone editor. Let Jot act there and thnkr.ing only suggest.

## Order of work

1. Compare, on the same writing: today's checker, context after it, context with a veto, and
   context ranking every candidate. Then release the veto first.
2. Add the personal typo and rejection list to the shared vocabulary.
3. Check Hex's model on your iPhone: is it downloaded, how fast, how much memory.
4. Only then try a model that reads both sides of a word, against the current one.

Training our own model is not worth it yet. Demanding "wrong less than 1 time in 1,000" before
a change is applied automatically needs thousands of observed corrections to prove, so new kinds
of fixes should start as suggestions.

## Sources

ChatGPT Pro research, December 10 (session "Autocorrect Research and Design"); Hex's keyboard
notes (`ios/docs/keyboard.md`, "Smart context autocorrect"); thnkr.ing
`docs/architecture/writing-corrections.md`; the October experiment's report; the silent run's
report script. The comparison numbers are the experiment's own and were not re-run here.
