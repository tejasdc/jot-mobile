# Writing model bench

The bench runs Gari’s spoken instructions on a Mac through the app’s dictation pipeline. A single trailing request to delete a precise number of sentences can be applied by counting OS-detected sentence boundaries and keeping the entire preceding passage. Compound edits and other wording go to Apple’s on-device model with the chosen writing style. When a passage has multiple notes, each appears on its own line and the prompt demonstrates replacing their targets in place while keeping the surrounding draft.

```sh
python3 scripts/writer-bench.py                              # score the working tree and record it
python3 scripts/writer-bench.py --ref origin/jot-on-hex      # score another version; not recorded
python3 scripts/writer-bench.py --only remove --repeats 5    # a few cases while tuning; not recorded
```

- Needs Apple silicon, macOS 26 or later and Apple Intelligence on. Elsewhere it compiles and says the model is unavailable.
- It compiles the files in `scripts/pipeline-sources.txt` and drives `DictationPipeline.run` with `AppleOnDeviceWriter`: the keyboard's model, guardrails, instructions and prompt assembly. Vocabulary, learned fixes and translation are stubbed (`scripts/linux-check-stubs.swift`), and My style uses the built-in neutral guide.
- The full local report includes each reply, including replies the app retried or rejected. Scorecards record counts only.
- Cases are data in `ios/bench/writer/cases.json`. Every sentence there is invented, because the repository is public: never copy words from his dictation records.
- A run passes when nothing was refused, the case's check holds, every sentence no instruction names survived (95% of its words in order; 80% in My style) and there is no chatter.
- The Mac's model is not the iPhone's: a pass here is strong evidence, not proof for the phone.

## Scorecards

Record one row per version tried. No outputs and no dictated words.

| Date | Version | Passed | Refused | Notes |
| --- | --- | --- | --- | --- |
| 2026-12-11 | `f9b87b04` (before) | 42/102 | 0 | The Mac did not reproduce the iPhone refusal. |
| 2026-12-11 | `e5153d842` (content transformations) | 41/102 | 0 | Same prompt as before. |
| 2026-12-11 | `af312f3e` (preservation prompt) | 43/102 | 0 | Preserved profanity. Missed the two long count edits. |
| 2026-12-11 | In-place edit example | 6/9 | 0 | Two-note case only, rescored for the French synonym. |
| 2026-12-11 | Two-note example and exact deletion | 61/102 | 2 flagged | Improved the two-note case to 6/9 and counted deletions to 27/27 in targeted runs. The full run preceded improved refusal detection. |
| 2026-12-11 | Draft tags and exact deletion | 55/102 | 1 flagged | Full exploratory run. Draft tags scored lower than the two-note example. |
| 2026-12-11 | Two-note example and refusal handling | 58/102 | 4 | Ran the revised checks. The example sometimes leaked into single-note replies. |
