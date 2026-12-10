TL;DR: The design you're objecting to is partly Hex's and partly ours, and our part is bad: fixed command phrases handled by code, and the rewrite skipped when you use one. I'd replace the stages with one rewrite model that gets your speech, your spoken instructions and your names together. Everything below is the Jot keyboard only.

## What happens today, with one sentence

You say: **"um I met the Versal team like yesterday hashtag make that more formal"**
("Model" = a neural network. "Code" = fixed instructions we or Hex wrote. Model outputs below are made-up illustrations.)

| Step | Who acts | Text afterwards |
|---|---|---|
| While you speak | Apple speech model | grey preview on screen only |
| You tap done | Parakeet speech model hears the whole recording again | Um, I met the Versal team like yesterday. Hashtag make that more formal. |
| Name fix | code: "Versal" sounds like "Vercel" on your name list and differs by two letters | Um, I met the **Vercel** team like yesterday. Hashtag make that more formal. |
| Command | code finds "hashtag". "make that more formal" isn't on its fixed list, so the previous sentence and your instruction go to Apple's writing model | I met with the Vercel team yesterday. |
| Clean-up | code: removes um, uh, er, ah; capitals and punctuation | same |
| "My style" rewrite | **skipped, because you used a command** | same |
| Into the box | code: email or chat formatting | same |

A command on the fixed list ("hashtag delete that") never reaches a model. Without a command and with "My style" selected, Apple's writing model rewrites the whole thing. With "Polished", no writing model runs.

**Your names ("Imbue")** are a list on your server, which the keyboard downloads when it opens (at most every 10 minutes).
- **Typing:** code treats them as your words, so "Imb" offers Imbue.
- **Dictation:** neither speech model nor writing model sees the list. Code fixes the text after hearing, in two ways: a pair already known to be a mishearing ("MBU" → "Imbue"), or a sound-alike like Versal → Vercel.

## Who designed what

- **Hex's:** the live preview then Parakeet, the Polished/Casual/Notes/Verbatim styles, the um/uh clean-up.
- **Ours:** "hashtag", the fixed command list, "My style", its rejection checks, and skipping it after a command. You asked for a discussion about the trigger and the plan an agent wrote simply set it.
- **Why code at all:** it's instant and predictable, and Apple's model is small. That doesn't serve custom instructions.
- **Why reject rewrites:** a small model sometimes answers your text or invents things. Throwing it away silently is the wrong response.

## What I know about your phone: nothing

There is **no record** of which speech model produced any of your dictations, or how often a rewrite ran or was thrown out. By the code, Parakeet is used only if all of these hold: an iPhone with 6 GB or more, its 464 MB download finished, loaded in the keyboard, enough memory, and a recording **under 90 seconds**. Otherwise Apple's model writes the final text. So your 5 or 10 minute dictations don't use Parakeet at all. Settings → Dictation → "Speech model in keyboard" shows whether it's ready.

## Editing a long dictation: no, it doesn't catch everything

- A dictation over **400 words is not learned from at all**.
- Shorter ones: it finds your text by the characters just before and after it. iOS shows the keyboard only the text near the cursor, so once you're editing the middle of a long paragraph those edges drop out of view and it **stops following**.
- It also stops after 60 seconds.

This can be fixed: the keyboard keeps its own copy of what it inserted, and for each edit matches the visible text near your cursor against that copy. Then edits anywhere are captured. How much text iOS shows in your apps still has to be measured.

## Proposed redesign

```
speech ─► speech model ─► ONE writing model ─► text box   (one tap shows what you actually said)
                              ▲
        your standing instructions · your spoken instructions · your names · your past corrections
```

- **No Polished, no My style.** You don't need them. One rewrite that follows your instructions, plus a way to get your raw words.
- **No command list.** Your instructions are read by the model.
- **Code only does exact jobs:** known mishearings, and inserting the text.

**How to mark an instruction (the discussion you didn't get)**

| Option | Good | Bad |
|---|---|---|
| A spoken word (today) | hands free | speech model mangles it; you must remember it |
| No marker, model works it out | most natural | may treat a real sentence as an order |
| **Hold a key while saying the instruction** | exact, no magic word, any phrasing | needs a thumb |

I'd do the key, and test "no marker" against your recordings.

**Which writing model: the decision that matters**

| | Following your instructions | Privacy and cost |
|---|---|---|
| Apple's, on the phone | untested; small, and long dictations must be cut up | private, free |
| A large model like Claude, called from the keyboard through your server | much stronger | your text leaves the phone; billed per use, needs a paid key from you |
| A model run on your server | no graphics chip, so likely too slow | private |

I lean to the large model with Apple's as the offline fallback, but you shouldn't take that on faith. It should be measured on your own dictations.

## Recording everything, so we can measure

For every dictation: the audio, the preview, the final speech text and **which model made it**, the text after each step, the model and instructions used, how long each took, whether a rewrite was rejected, and what you finally edited it into. Then the same recordings can be replayed through other models, and later used for training.

I'm starting on this record now, because every option above needs it and it answers "what is actually running". The redesign itself waits for your reaction.
