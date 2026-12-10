TL;DR: There are several separate lists, and the mishearing one can never be complete. You're right that typing and dictation need different fixes. For dictation the better fix is to give your names to the speech model before it listens, which Apple's accepts and Parakeet doesn't. That supports your idea of Apple only. This is the Jot keyboard; nothing is changed.

## The lists

| List | Example | Kept | Used for |
|---|---|---|---|
| **Names** (correct spellings only) | Imbue, Vercel | your server, copied to the phone | typing suggestions; sound matching after dictation |
| **Known mishearings** (heard → meant, checked against your old recordings) | "MBU" → Imbue | your server, copied to the phone | dictation only |
| **Your dictation fixes** (the same fix twice) | you change "cashew" → "cache" twice | phone only | later dictations |
| **Your typing typos** (fixed the same way twice) | "teh" → "the" | phone only | autocorrect on space |
| **Words you insisted on** (you undid a correction) | a slang word | phone only | never autocorrected again |

Only the first goes both ways: words you add, or type repeatedly, are sent back to the server. Your dictation fixes are **not** sent.

## A new mishearing

You say "Imbue". Today it fixes it as follows:
- writes **"MBU"**: caught, if that pair is on the known list;
- writes **"Embue"**: caught only if it looks like a name and sounds and spells close enough;
- writes **"in view"**: **not caught**. You'd have to fix it twice, and only that exact wrong form is learned.

So no, collecting mishearings isn't the right main method. The order should be:
1. **Tell the speech model your names before it listens.** Apple's takes a list of up to 100 words. Today the keyboard passes it only words from Jot's own small list and your repeated fixes, **not your server names**.
2. Sound matching afterwards, as a safety net.
3. Known pairs for the stubborn ones.

With 1,078 names and room for 100, we'd have to pick (people and recent ones first). How much this helps is unmeasured.

**Typing** is different, as you say: errors are neighbouring keys, so the names just act as dictionary words. The two should share the spellings and nothing else.

## Parakeet or Apple

- The 90-second limit is **Hex's** code, because Parakeet holds the whole recording in the keyboard's tight memory. We can change the number, but the memory limit is real.
- **Apple only** means one model every time, no switching, no length limit, no download, and it can take your names.
- The cost is possibly lower accuracy. The one comparison I have is from your server, with a different Parakeet: on a 17-minute journal it won 67 disputed places to Apple's 39, without names given to either.

I'd decide it on your own recordings: play the same ones through both, Apple with your names.

## The 400-word limit

Hex's code, not ours. Beyond it nothing is learned. You're right that we know what was inserted, so it should be kept and matched against your edits.

## Logs

Today there is a debugging log in the keyboard and an optional typing log, both **only on the phone**; nothing is uploaded and I've never seen yours. The new per-dictation record is being compiled now and also stays on the phone. Upload is now a requirement; it would run in the background afterwards, never while you wait for text.

## "One tap shows what you actually said"

That doesn't exist; it was my idea, badly worded. I meant: right after text lands in the box, a button in the strip above the keys swaps the rewritten text for your original words, and back. All in the keyboard.

## Written into your Jot list

1. The keyboard's dictation and rewriting run on the phone; no server call while you wait.
2. Text appears quickly.
3. Instructions are explicitly marked; the model never guesses.
4. Instructions are free-form and read by the writing model, not a fixed command list.
5. One consistent dictation path, no silent switching.
6. Every edit is captured, anywhere in a long dictation, at any length.
7. Logs, metrics and dictation data are collected and uploaded, for comparing and later training models.

## Still open, before any redesign

- **How long is acceptable** after you tap done, for a short dictation? 1 second, 3?
- **How you mark an instruction:** a spoken word, or holding a key while you say it?
- Do you want the **original-words button**?
