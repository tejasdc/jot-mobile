TL;DR: No objection to keeping Parakeet, and the 90-second limit can simply go. Your decisions are written into the Jot list and I've started building them. One thing is still yours to pick: the spoken word that marks an instruction.

## Your understanding of the word list is right

Parakeet writes the sentence, then a second small speech model listens for only the words on your list and swaps one in where the sound fits better.

## The two things I checked

- **Long recordings:** the library already works through anything over 30 seconds from disk, without memory growing. Hex's 90-second limit isn't needed. The one risk is dropped or doubled words where pieces join, which we'll watch for.
- **Your iPhone 17:** what matters is the memory iOS gives a keyboard, not the phone's total. Parakeet with the list needs roughly 155 MB, and Hex measured a limit of 177 MB on a 17 Pro. It should fit, but not by much, and I haven't measured your phone.

## Mishearings add themselves

Yes, you shouldn't have to. When you correct dictated text:
- the new word **sounds like** what was written ("in view" → Imbue): a mishearing. It goes on the speech list after you've fixed it twice, or at once if it's already one of your names.
- it doesn't sound alike (you reworded): ignored by the list.
- a slip in typing: stays with typing autocorrect.

"Listen for this" in the key menu is there for when you want a word on the list right away.

## Rewrite, as I understood you

Press the J. key and drag to **Rewrite**, say what to change, and it replaces the text you selected, or your last dictation. Only when you ask. It runs on the phone with Apple's writing model, which is small, so we'll see how well it follows you.

## Server comparison

Your message first said Apple with Parakeet running on the server, then settled on Parakeet on the phone. I followed the later choice, so there's no side-by-side server run. Recordings are uploaded, so we can replay them through anything later.

## What's being built, in order

1. No 90-second, 400-word or 60-second limits, and every fall back to Apple counted with its reason.
2. The speech list, "Listen for this" and automatic mishearings.
3. The Rewrite action.
4. Uploading logs and recordings to your server, in the background, never while you're using the keyboard.

On **January 4** you'll get the results: how often Parakeet served you, why it didn't, and what you corrected most.

## The instruction word

| Word | For | Against |
|---|---|---|
| "Hey Jot" | rare in normal speech, clearly addressed to it | may be heard as "hey John" |
| "Command" | clear to hear | you may say it in ordinary talk |
| "Hashtag" (today) | rarely said otherwise | awkward mid-sentence |

I'd take **"Hey Jot"** and put it on the speech list so it's heard reliably.

## Also still open

Nothing else blocks the build. Worth exploring later: how well Apple's small writing model follows free instructions, which the recorded rewrites will show.
