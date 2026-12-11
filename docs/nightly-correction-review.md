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
