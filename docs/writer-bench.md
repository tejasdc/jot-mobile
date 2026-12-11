# Writing model bench

The bench runs Gari’s spoken instructions on a Mac through the app’s dictation pipeline. A single trailing request to delete a precise number of sentences can be applied by counting OS-detected sentence boundaries and keeping the entire preceding passage.

A single note normally sends Apple’s on-device model the adjacent passage and the editing instruction as separate sections. A note before any speech edits the following passage. An unambiguous last-sentence translation sends only that sentence, and Gari copies the preceding text back into place. My style supplies its writing preferences after the edit rules. Several notes, explicit references to other parts of the draft, and passages outside the existing model budget use the draft editor. Keeping the draft editor for several notes preserved the two-note translation result in the comparison below.

```sh
python3 scripts/writer-bench.py                              # score the working tree and record it
python3 scripts/writer-bench.py --ref origin/jot-on-hex      # score another version; not recorded
python3 scripts/writer-bench.py --only remove --repeats 5    # a few cases while tuning; not recorded
```

- Needs Apple silicon, macOS 26 or later and Apple Intelligence on. Elsewhere it compiles and says the model is unavailable.
- It compiles the files in `scripts/pipeline-sources.txt` and drives `DictationPipeline.run` with `AppleOnDeviceWriter`: the keyboard's model, guardrails, instructions and prompt assembly. Vocabulary, learned fixes and automatic translation are stubbed (`scripts/linux-check-stubs.swift`), and My style uses the built-in neutral guide.
- The full local report includes each reply, including replies the app retried or rejected. Scorecards record counts only.
- Cases are data in `ios/bench/writer/cases.json`. Every sentence there is invented, because the repository is public: never copy words from his dictation records.
- A run passes when nothing was refused, the case's check holds, each sentence listed for preservation survived (95% of its words in order; 80% in My style) and there is no chatter.
- The Mac's model is not the iPhone's: a pass here is strong evidence, not proof for the phone.

## Scorecards

Record one row per version tried. Include only counts and behavioral notes.

The first three versions used the original checks. Later checks accept valid French
imperatives, require the seventh surviving sentence in the nine-sentence case, and
require the original timing and reason in the formality case. Refusal detection
also examines long model replies and records replies from each attempt locally.

| Date | Version | Passed | Refused | Notes |
| --- | --- | --- | --- | --- |
| 2026-12-11 | `f9b87b04` (before) | 42/102 | 0 | The Mac did not reproduce the iPhone refusal. |
| 2026-12-11 | `e5153d842` (content transformations) | 41/102 | 0 | Same prompt as before. |
| 2026-12-11 | `af312f3e` (preservation prompt) | 43/102 | 0 | Preserved profanity. Missed the two long count edits. |
| 2026-12-11 | In-place edit example | 6/9 | 0 | Two-note case only, rescored for the French synonym. |
| 2026-12-11 | Two-note example and exact deletion | 61/102 | 2 flagged | Improved the two-note case to 6/9 and counted deletions to 27/27 in targeted runs. The full run preceded improved refusal detection. |
| 2026-12-11 | Draft tags and exact deletion | 55/102 | 1 flagged | Full exploratory run. Draft tags scored lower than the two-note example. |
| 2026-12-11 | Two-note example and refusal handling | 58/102 | 4 | Ran the revised checks. The example sometimes leaked into single-note replies. |
| 2026-12-11 | Separate single-note and multiple-note prompts | 68/102, then 66/102 | 0, then 1 | Set the gate at 61.7% and zero refusals. The rerun refused one tone edit. |
| 2026-12-11 | Clarified tone edits | 65/102 | 0 | Passed the gate. All three counted-deletion cases passed every repeat. |
| 2026-12-11 | Scoped passage editor with inline-note rules | 64/102 | 0 | Preserved questions in six runs. Missed shorter, warmer and the two-note example. |
| 2026-12-11 | Scoped passage editor with separate instruction and message | 79/102 | 0 | Passed shorter, warmer and both translation cases. Missed the two-note example and sometimes exposed framing tokens. |
| 2026-12-11 | Scoped single note with draft editor for multiple notes | 87/102 | 0 | Restored the earlier two-note result. Some successful edits included an echoed frame. |
| 2026-12-11 | Scoped single note rejecting all echoed frames | 50/102 | 0 | Rejected otherwise correct replies with only an outer frame. |
| 2026-12-11 | Scoped single note, outer frame removed, question example | 93/102 | 0 | Calibration. All shorter, warmer, translation, question, profanity and counted deletion runs passed. The two-note result held at 6/9. Set the gate at 86.2% and zero refusals. |
| 2026-12-11 | Scoped single note with framed-refusal handling | 90/102 | 0 | Verification run passed the gate. The question case passed 9/9. |
