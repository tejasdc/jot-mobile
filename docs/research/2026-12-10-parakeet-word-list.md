TL;DR: I was wrong that Parakeet can't take a word list. The speech library Jot already ships can do it, and Hex just doesn't switch it on. So you don't have to give up Parakeet to get your list. I'd keep it and add your curated list, if it fits in the keyboard's memory.

## How the list works with Parakeet

It's a second check, not a hint given up front:
1. Parakeet writes the sentence, say "I met the in view team".
2. A second, smaller speech model listens to the same audio for the words on your list.
3. Where the sound matches "Imbue" better than what was written, it swaps it in.

Each word can carry its known mishearings ("MBU", "in view"), so your repeated corrections make it better.

## It fits your curated list

The library's own advice is a focused list of words that really do get misheard, not every name. It has been tested to about 230 words. A list of about 100 is right.

## What it costs

- A **97 MB extra download** and about **64 MB more memory** while it runs. This is the real risk: iOS gives a keyboard very little, and Parakeet already uses much of it. It has to be measured on your phone.
- **Wrong swaps.** In the library's own small dictation test, the standard settings replaced 3 correctly heard words. The strict settings replaced none, but caught only 3 of the 9 corrections. We'd tune this on your recordings.

## Parakeet or Apple

You're worried about Apple's accuracy, and I have no reason to dismiss that: the one comparison on your voice favoured Parakeet. To get one consistent engine with Parakeet, the other thing to solve is length. Past 90 seconds Hex hands over to Apple, so Parakeet would have to work through long recordings in pieces. I haven't checked how well that works in the keyboard.

## Your curated list, as I've written it down

- A short list for the speech model, separate from the full list of names.
- You can add a word to either list yourself.
- Words that are repeatedly misheard go onto the short list.

How do you want to add a word? My suggestion: select it in the text, and the Jot key menu offers "Listen for this". Telling an agent "add Imbue to my list" would work too.

## What I'd test first

Run your recorded dictations three ways: Parakeet alone, Parakeet with your list, and Apple with your list. Then we pick on your own voice. It needs a handful of real recordings, which the new dictation record now keeps.
