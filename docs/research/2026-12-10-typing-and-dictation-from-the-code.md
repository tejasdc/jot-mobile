TL;DR: Typing and dictation share almost nothing. Typing is a scorer that picks between a few words your taps could have meant, using a word-pair table plus a small neural model. Dictation is speech model, then plain rules, and a 3-billion model only for "My style" or an unusual command. I read this from the code; two things I told you before were wrong or misleading, marked below.

# Part 1: Typing

**Three parts do the work**
- **Tap decoder (code, no model).** It keeps where each tap landed. Each key is a 2D bell curve, so every spelling gets a cost: how unlikely your taps are if you meant that word. From a word list it takes the few closest words, one slip away.
- **Word-pair table.** How often word B follows word A. Looks back exactly one word.
- **Hex's neural model.** A GPT-style transformer, 38 million parameters, reading up to 32 tokens of the current line. It only outputs next-token probabilities.

**The words above the keys.** Between words, the "next word" suggestions come from the **word-pair table, not the neural model** (I implied otherwise). While you're mid-word, the highlighted one is what Space would do right now.

**How a next-word predictor corrects typos.** It never generates the correction. The decoder proposes candidates, and the model says how likely each one is after your sentence. At the end of each word it runs once in the background and keeps the probability of every possible next token. When you press Space, the keyboard looks up the candidates in that stored list.

**At Space, in order**
1. Your text replacements, your names (thnkr.ing and your own), then typos you've fixed twice and a fixed list (dont → don't).
2. Otherwise each candidate gets: tap cost + 1.5 × language cost. Language cost is the pair table blended with the neural probability.
3. It replaces your word only if the winner beats what you typed by a margin: small (2) if you typed a non-word, large (7) if you typed a real word, and for a real word the neural model must also prefer it clearly.

**Your example: "It meant a while lot" (you meant "whole")**
- **Space after "while":** it's a real word and "meant a while" is normal English, so it stays. Nothing yet says it's wrong.
- **Space after "lot":** now it re-checks "while". The only alternatives are words your taps could have meant, here "whole" (o sits beside i). Then it asks: which is more probable, "a **while** lot" or "a **whole** lot"? That's how a left-to-right model changes history: it scores both complete phrases, including the word that came after, and compares.
  - First the pair table tries. It would likely refuse here, because "a while" is very common.
  - Then the neural model. It changes the word only if "whole lot" wins by 5.5 in log probability (about 250 times likelier), minus a penalty for how squarely you hit the "i".
- It applies only if you haven't typed or moved since, within 5 seconds. Backspace undoes it.

So it looks **one word back, never further**. I haven't run your sentence through the model, so I can't promise it flips. If you hit "i" dead centre, "whole" may not even be considered.

# Part 2: Dictation

```
you speak ──► Apple streaming recogniser ──► grey/white preview (display only)
you tap done ──► whole recording ──► Parakeet ──► rules ──► (maybe) Apple's 3B model ──► text box
```

**The live preview: who does what**
- Apple's recogniser does all the guessing and revising. It sends two kinds of result: "final" (never changes) and "volatile" (the tail, replaced each time).
- Our code only joins the finals, shows the latest tail greyed, and redraws. We compute nothing about what changed.
- Little actually gets revised: in Hex's test, 7 of 336 shown words changed. First words appear after about 1.2 s.

**Why show it and then discard it?** It's there so you can see it's hearing you. The final text comes from Parakeet because Parakeet here only works on a finished recording, and it's more accurate: on your own 17-minute journal, the server's Parakeet was right in 67 of 106 disputed places against Apple's 39 (a newer Parakeet than the phone's). The costs: the preview and result can differ, and Parakeet accepts no list of your names, which Apple's does. Recordings over 90 seconds, or low memory, use Apple for the final text. Whether this is the best choice for you is untested on the phone.

**After the final text, in order**
1. **Replacements:** your word fixes and thnkr.ing's proven ones, then names that sound like yours.
2. **Hashtag commands.** Plain code, not a model. It finds "hashtag", reads to the end of that sentence, and handles: delete/remove that, replace X with Y, new line/paragraph, make a list/bullet/question, quote, capitalise, all caps, undo. Only an instruction outside that list goes to Apple's model, with just the targeted sentence.
3. **Numbers and symbols**, by rules.
4. **Fillers.** In the keyboard the Polished style removes only **um, uh, er, ah**. It does **not** remove "like" or "you know". The "filler model" I mentioned is a small word tagger (keep or delete each word) that runs only for dictation inside the Jot app.
5. **Style.** Polished (default), Casual, Notes and Verbatim are all rules. **My style** is the only one that rewrites with a model: Apple's, given your style guide, samples and past corrections. Its output is rejected if it drops too much or adds words or numbers. **It is skipped for any dictation that used a hashtag command.**

There is no autocorrect on dictated text. Part 1 never runs on it.

**The drop-down you saw:** it opens when you press the **J.** key and drag (more than a hair) instead of tapping or holding still. Release on a style to pick it. A plain tap, or holding still, dictates.

# Part 3: How it learns

- iOS lets a keyboard read **only a window of text around your cursor**, not the whole box.
- After inserting dictation, Jot remembers that text and a bit on either side. As you edit, it finds the same spot again.
- After about 60 seconds, or when you send or leave, it compares word by word.
- Stored on the phone: what was heard, what was inserted, and the words you changed. Not the rest of the box. It sees only edits made while the Jot keyboard is up.
- **Used two ways:** a word fix you repeat becomes a rule for later dictation in every style; the rest only becomes examples in the My style prompt. So under Polished, only repeated word fixes do anything.

# Part 4: Rules, prompts or training your own

| Approach | Good at | Limit |
|---|---|---|
| Lists and rules (today) | names, exact repeat mistakes; instant | no judgement |
| Prompt with your examples (My style) | tone, fillers, phrasing | Apple's model has room for few examples, and takes seconds |
| Fine-tune the 38M typing model on your writing | your word choices at Space | needs your text in volume; I haven't checked whether Hex publishes what's needed to train it |
| Adapter trained for Apple's 3B model | your rewrite style without long prompts | needs hundreds of good before/after pairs; Apple's tooling ties it to one model version (not verified by me) |

**My recommendation:** don't train yet. You have very few recorded corrections, so there's nothing to train on. Your Mac would be enough hardware for either once there is.

**What I'd build next, in order**
1. Remove "like" and "you know" in the keyboard. You asked for filler removal, and Polished doesn't do it.
2. A visible style control, so you aren't relying on a drag you can't discover.
3. Let My style still run when you use a hashtag command.
4. Run your "while lot" cases through the real model to see whether the margins are right for you.
