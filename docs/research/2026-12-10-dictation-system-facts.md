# Verified facts for the walkthrough (draft, from the code, December 10)

Pending: ChatGPT Pro request ee7d48df (model classes, on-device execution, options for
thnkr.ing). Then post one complete walkthrough to the Jot thread with a notice, closing request
b9782f0b (and 30dad002).

## Dictation in the Jot keyboard
1. While speaking: audio chunks stream to Apple SpeechAnalyzer/SpeechTranscriber, volatile
   results, preview only ("Live words": Off / In bar default / Into field). No download.
2. At finish: the whole recording is transcribed again: NVIDIA Parakeet TDT v2 (464 MB) in the
   keyboard on 6 GB+ iPhones for English (on by default), else Apple Speech. Preview and final differ.
3. DictationPipeline order: word replacements (his + thnkr.ing proven `corrections`) -> learned
   word fixes -> custom vocabulary spelling + sound-alike -> spoken commands ("hashtag ...";
   unrecognised ones go to Apple's on-device model) -> spoken symbols/counts/numbers -> cleanup
   (filler tagger model only in the app, NOT in the keyboard; keyboard has deterministic rules)
   -> Apple Intelligence cleanup (Labs, off by default) -> translation -> style.
4. Style: default is Polished = rules, no language model. My style = Apple's on-device
   Foundation Model (SystemLanguageModel) with his guide + samples + learned corrections block;
   rejected output falls back to Polished. Which style he has selected: unknown (on his phone).
5. At insert: destination formatting (email / chat / as spoken), rules.

## Where vocabulary goes
- thnkr.ing sync (1,078 spellings): keyboard fetches when it comes up, at most every 10 min.
- Typing: names are completions, exact-spelling matches and "his own words" (never argued with).
  Not fed to HexTypingLM.
- Dictation: only thnkr.ing's proven heard->term rules (those without a next-word condition),
  as replacements AFTER recognition. NOT given to the live preview, NOT to Parakeet (takes no
  hints), NOT to the My style prompt. Recognition hints = only his in-app custom vocabulary and
  learned fix words, and only Apple Speech uses them. This is a real gap.
- Back to thnkr.ing: words added or typed in 3 sessions.
- On his phone? Mac build request a255f0d6 had not reported; the Mac pushed fix b0f9b9b39.
  Check before saying it is installed. Backspace build 6d0cb98b likewise.

## Learned corrections
Edit tracker (60 s, Jot-inserted text, Jot keyboard edits, autocorrect-on boxes) -> word fixes
(apply to later dictation) and learning ledger (only reaches the My style prompt).

## Typing autocorrect (separate from dictation)
Tap-position decoder + one-word-back n-gram + HexTypingLM-38M (reads the line, on by default on
6 GB+ after Wi-Fi download).

## thnkr.ing
- Typing: dictionaries (Hunspell, SCOWL), codespell typo list, edit-distance rules, one word at a
  time, server read workers; trigram context model in shadow since Dec 2 (not an LLM).
- Speech: iPhone and Mac use Apple SpeechTranscriber on device (Mac browser through Concierge's
  helper); recordings of 10 min or more, and devices without it, use Parakeet TDT 0.6B v3 on the
  server (whisper.cpp fallback). His correction list is applied at server capture intake.
- Server: Ryzen 5 3600, 62 GB, no GPU.
