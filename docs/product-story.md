# Gari: the product story

Draft for Tejas to review before any more design. The landing page, `docs/FEATURES.md` and every later round are judged against this page. Quotes are his, with their dates.

## Who it is for

People who think out loud. They would rather talk than thumb-type on an iPhone, and what they say is a first draft: they ramble, restart and change their mind mid-sentence. Three more things are true of many of them: they do not want their voice sent to someone's server, they do not want another subscription, and they like tools they can open up and read.

## The problem

Dictation gives you back what you said, and what you said is rarely what you meant to write. So you talk for ten seconds and then spend thirty fixing it with your thumbs: deleting the false start, tidying the sentence, retyping the name it always gets wrong. Tomorrow it gets the same name wrong again. The apps that do clean it up for you do it on a server, for a monthly fee.

## What is different

1. **You edit in the same breath.** His words: you "can think out loud as well as … give out commands in the same breath" (2026-12-08). Say "hashtag" and an instruction mid-dictation ("hashtag remove the previous sentence", "hashtag make that warmer") and Gari changes the words you just said before it types anything. He calls it "our biggest feature, the hashtag command language we defined to rewrite in situ" (2026-12-11).
2. **It learns from the fixes you already make.** "Every time I use the dictation and then I correct it, you need to be able to … look at what correction happened" (2026-12-09). Correct a word with the Gari keyboard, or simply dictate it again, and Gari notes the change. Make the same fix twice and later dictations get it right; your other edits teach My style how you write. He calls this "the more important feature" (2026-12-11).
3. **It happens on your iPhone, and it is given away.** Speech is recognised on the phone and edits run on Apple's on-device writing model. The public build has no server behind dictation. It is free, and the code is open under MIT, built on Hex. "This is something we are giving back to the world" (2026-12-11).

## Why each feature exists

- **Hashtag edits:** so a spoken draft can be fixed while you are still speaking, without touching the screen.
- **Learning from corrections:** so you fix a mishearing twice, not forever.
- **Writing styles and My style:** the same words belong differently in a text, a note and an email; My style writes them the way you write.
- **Rewrite:** for a change you think of after the text is already in the box.
- **A full keyboard, Undo dictation, History:** so trusting it costs nothing. You can still type, take back a whole dictation in one tap, and see what you said beside what it wrote.
- **Sign-in codes (preview):** the code you were about to go and copy is already above the keys, and it reached the phone sealed.

## The reason for each audience

- **Privacy:** your voice, your words and your history stay on the phone, and you can read the code to check.
- **Free and open source:** no price, no subscription, no account; MIT licence; built on Hex, with NVIDIA's Parakeet models, all credited.
- **Speed and quality:** talk instead of typing, fix it by voice, and stop repeating the same correction.
- **People who think out loud:** say it the messy way; Gari writes it the way you would have.

## The voice

A person who made a tool for himself and is handing it over. Plain words, said once. Show what happens (what you say, what gets typed) rather than describe it. Admit limits where they are (iOS 26, Apple Intelligence, the codes preview). No measured-sounding numbers that were never measured, no slogans. The app's own line is the register: "Think out loud. Get it written your way."

## What I could not do, and what I need from him

- **Using the app:** I could not run Gari myself. The app's own notes say the iPhone Simulator cannot transcribe speech, and reaching the Mac release session needs the main session's identity. Everything here comes from the code, its tests, the walkthroughs and his words, not from use.
- **His threads:** the thnkr.ing thread search was not reachable from this helper session; I used his words as quoted in the decision record, the taste profile and the landing spec.
- **Questions for him:** Is "people who think out loud" the right first audience? Is learning from corrections the co-headline with hashtag edits, or the headline? Should the page speak as "I" (one maker) or "we"?
