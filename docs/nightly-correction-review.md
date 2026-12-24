# Nightly correction review

Runs at 3:30 AM Eastern on the server (session "Jot nightly correction review", Claude
Sonnet). It decides which of Tejas's corrections are mishearings, keeps the speech list and
the rewrite prompt, and builds software that takes over the repeatable parts
[decision: jot-nightly-agent-reviews-corrections].

## Evidence

The phone uploads each keyboard dictation to `/var/lib/jot-dictation/records/<uuid>/`
(root only): `record.json` is `{revision, record}`, `audio.wav` the recording. The record's
fields are `DictationRecord` in `ios/HEXShared/Jot/`. Nothing arrives until a build with the
upload client is on his phone. The first such build reached TestFlight on 2026-12-10: if the
folder is still empty on 2026-12-14, find out why (credential missing from the build, iOS
never running the task, or he has not updated) and ask the session "Rebuild Jot on Hex's
iPhone app" to fix it.

Start each run with `python3 scripts/jot-health.py` (`--text` to read the dictations): it counts
engines, fallbacks, speech list, rewrites and corrections, and lists what is not working.

## Judging and log

`python3 scripts/jot-corrections.py` lists unjudged corrections with its own guess; record
yours with `judge KEY CLASS` (the keys it prints), then read `agreement`. When it has agreed
nearly always for weeks, tell him the review can be retired. Add a dated entry to
[the log](nightly-correction-log.md) when something changed. **The repository is public**: no
dictated words or names go in it. After publishing a term, check the next runs' records for
the swaps it made and remove one that replaced a right word.

## Publishing

Root-only socket `/run/thinkering/session-capabilities.sock`:

- `GET http://x/jot/vocabulary-profile` gives `{"current": null | {revision, profile, …}}`.
- `PUT` the same path, `application/json`, with `X-Concierge-Agent-Source: <input id> <run id>`
  and `X-Agent-Why: <URL-encoded reason citing the evidence>`:
  `{"actionId": "<lowercase uuid>", "expectedRevision": <current or null>, "profile":
  {"speechList": [{"term": "Imbue", "heard": ["MBU"]}], "rewritePrompt": "…"}}`

Send both fields to keep both. Limits: 100 unique terms, 0 to 5 heard forms each, prompt
1,500 characters. A 409 returns the retained revision; read again before retrying. Parakeet
ignores terms under 3 characters, and his own "Listen for this" words count toward the 100
on the phone and are not visible here. `heard` forms only help the speech model; automatic
text replacement stays with the vocabulary's corrections.

## Changing the rewrite prompt

A new `rewritePrompt` is published only after it is scored against his own corrections on the
Mac's on-device model (his words: "testing those prompts and make sure that … those prompts are
actually helping produce the right kind of style that I want"; [decision:
jot-learns-from-his-dictation-corrections]).

1. On the server: `python3 scripts/jot-eval-set.py` writes `/var/lib/jot-dictation/review/rewrite-eval.jsonl`
   (root only): one case per dictation he edited where some change is a rewording or style choice,
   not a mishearing, with what the writer saw, what Gari typed and his final text. It prints counts.
   Write the published prompt and the proposed one to two files.
2. On the Mac, ask the Mac session (`sessions ask --peer mac`, machine need `mac-app: Apple on-device
   model`, project jot-mobile) to run `scripts/rewrite-prompt-compare.sh CURRENT CANDIDATE` with both
   prompts attached by `--file`. It pulls the evaluation set over `ssh remote-box`, runs each prompt through
   My style (`writer-bench.py compare`), deletes the set and returns counts only: mean word-level
   distance to his final text (also of the model's own reply before the app's checks), refusals, not-rewritten, and cases worse or better than current.
3. Publish only if the verdict is "no worse" (candidate's distances are not higher than the
   current prompt's) **and** it has no more refusals and no more not-rewritten runs than the current one
   (the app's own checks hide a bad prompt by typing Polished instead). Put those counts in the
   log entry. With fewer than about 10 cases a pass is weak evidence; say how many cases there were.

The Mac's per-case report holds his words and is deleted with the set. The repository is public:
never copy a case, input or output into it, the log or a message.
