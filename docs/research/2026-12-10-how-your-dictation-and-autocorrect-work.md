TL;DR: Dictation and typing are two separate systems with different models. When you dictate, one model shows live words, a second re-hears the whole recording when you stop, and then mostly plain rules tidy it. A language model rewrites only if you picked "My style". Your thnkr.ing names barely help dictation today, and that is a real gap.

## The four kinds of model here

| Kind | What goes in, what comes out | Where it's used | Size |
|---|---|---|---|
| Speech recogniser | sound → words | live words and the final text | NVIDIA Parakeet about 600 million parameters; Apple's is undisclosed |
| Next-word predictor | the words so far → how likely each next word is. It can't chat or rewrite. | typing autocorrect (Hex's model) | 38 million |
| Writing model | instructions plus your text → new text | "My style" (Apple's built-in iPhone model) | about 3 billion |
| Word-count table | counts of which three words occur together; not a neural network | thnkr.ing's silent context checker | small |

A "parameter" is one learned number; more of them means more knowledge, memory and time. Claude and GPT are writing models hundreds of times larger than the iPhone's.

## What happens when you dictate with the Jot keyboard

1. **While you speak:** Apple's recogniser reads the audio as it arrives. It guesses early and revises as it hears more, which is the text you see changing. This is only a preview.
2. **When you tap done:** the preview is thrown away and the whole recording is heard again, by Parakeet (on iPhones with 6 GB or more, English) or Apple's recogniser otherwise. Hearing it whole is more accurate. This is the first thing that looks like a rewrite.
3. **Rules, in this order:** your word replacements and learned word fixes; your spoken "hashtag" commands (an unusual command is handed to Apple's writing model); numbers and symbols; filler cleanup. The filler-removing model runs only for dictation inside the Jot app; in the keyboard it is rules only.
4. **Style:**
   - "Polished", the default: punctuation and capitals by rules. No language model.
   - "My style": Apple's writing model rewrites using your style guide, your samples and what you've corrected before. If it adds words or changes numbers, its output is thrown out and Polished is used.
   I can't see which one your phone is set to.
5. **Into the box:** a last formatting step for email, chat or as spoken, by rules.

Everything above runs on the iPhone. Audio doesn't leave it.

## What happens when you type

A separate path. It weighs where your fingers landed, a table of which word usually follows which, and Hex's 38-million model, which reads the line you're on. After each word the model works out likely next words in the background, so a key press only looks the answer up. At space it can fix the word, and after the next word it can go back one. It runs on the iPhone's AI chip, and stands down if the keyboard runs short of memory (iOS gives a keyboard very little).

## Where your thnkr.ing names go

| Stage | Do your names reach it? |
|---|---|
| Typing suggestions and autocorrect | Yes: suggested, and never "corrected" away |
| Hex's 38-million model | No |
| Live words while speaking | No |
| Final recogniser | No. Parakeet accepts no word list |
| After recognition | Only thnkr.ing's proven "heard this, meant that" replacements |
| "My style" rewrite | No |

So a name the recogniser mishears is fixed only if that exact mishearing is already a proven replacement. The names are in the phone only once the build with vocabulary sync is installed; the Mac session hasn't confirmed that upload yet.

**What Jot learns:** when you fix dictated text with the Jot keyboard within about a minute, it records the change. A repeated word fix applies to later dictations. Everything else it learns reaches only the "My style" instructions. With Polished selected, there is no prompt to improve.

## thnkr.ing

- **Typing:** dictionaries, a list of known typos and spelling-distance rules, one word at a time, on your server. No neural network.
- **Silent since December 2:** the word-count table, recording what it would change. It fixed 48 of 60 of your past slips against 31, but changes more clean text wrongly (3.6 against 0.9 per 1,000 words).
- **Speech:** your iPhone and Mac use Apple's recogniser; recordings of 10 minutes or more go to Parakeet on your server. Your correction list is applied when the server takes the recording in.

**What bigger machines allow** (options, none measured):
- Your server has no graphics chip. It can run small neural models (tens of millions to a few hundred million parameters), such as Hex's predictor or one that reads both sides of a word.
- Your Mac is far stronger. It could run Apple's writing model, or a 1 to 4 billion model, through a small helper like the one that already does speech there, to review a whole sentence after you pause.
- A model in the browser itself is possible but costs a large download and memory in the app you type in.

## What I'd change, in order

1. Connect your thnkr.ing names to the sound-alike matcher Hex already has for its own word list (it turns "Versal" into "Vercel"), so a misheard name is caught without a proven replacement. This closes the biggest gap.
2. Give your names to the "My style" instructions.
3. In thnkr.ing, let the sentence veto a one-word fix, then compare Hex's predictor and a both-sides model against the word-count table on your past mistakes.
