# Writing model bench

The bench runs Gari’s spoken instructions on a Mac through the app’s dictation pipeline. Gari finds a range for each note in the current draft and applies the notes in spoken order. An unqualified “that” or “it” selects the preceding sentence. A note can name a sentence, count, phrase or whole passage. An opening note edits the passage that follows it. When the scope is unclear, Gari gives the model the adjacent passage.

The model gets only the selection and edit. Gari escapes delimiters, replaces that range and preserves the surrounding text and separators. Exact trailing count deletions and “scratch that” use OS sentence boundaries directly. Spoken edits use Apple’s greedy decoding for repeatability. The bench compares explicit edits with and without a short My style voice hint.

```sh
python3 scripts/writer-bench.py                              # score the working tree and record it
python3 scripts/writer-bench.py --ref origin/jot-on-hex      # score another version; not recorded
python3 scripts/writer-bench.py --only remove --repeats 5    # a few cases while tuning; not recorded
```

- Needs Apple silicon, macOS 26 or later and Apple Intelligence on. Elsewhere it compiles and says the model is unavailable.
- It compiles the files in `scripts/pipeline-sources.txt` and drives `DictationPipeline.run` with `AppleOnDeviceWriter`: the keyboard's model, guardrails, instructions and prompt assembly. Vocabulary, learned fixes and automatic translation are stubbed (`scripts/linux-check-stubs.swift`), and My style uses the built-in neutral guide.
- The full local report includes each reply, including replies the app retried or rejected. Scorecards record counts only.
- Cases are data in `ios/bench/writer/cases.json`; the spoken mark is written `{mark}` there and read from `SpokenMark.word`. Cases with `target` (selection, last dictation) run the instruction with nothing before it on text already in the field; one with `original` checks that "keep the original" returns that exact text.
- Every sentence there is invented, because the repository is public: never copy words from his dictation records.
- A run passes when nothing was refused, the case's check holds, each sentence listed for preservation survived (95% of its words in order; 80% in My style) and there is no chatter.
- The release check requires separate overall and model-required pass rates, zero refusals, and a model-handled pass in each of shorter, warmer and translate. A missing instruction or model failure cannot count as a pass.
- The Mac's model is not the iPhone's: a pass here is strong evidence, not proof for the phone.

## Scoring a rewrite prompt on his corrections

`python3 scripts/writer-bench.py compare --eval FILE --current A.txt --candidate B.txt` runs My style
through the real pipeline with each `rewritePrompt` over his own corrections (the private set from
`scripts/jot-eval-set.py`) and prints counts only: mean word-level distance to his final text, refusals,
and cases worse or better than the current prompt. Exit 1 when the candidate is worse. On the Mac, use
`scripts/rewrite-prompt-compare.sh`, which pulls the set from the server and deletes it afterwards.
The gate and its use are in [the nightly review](nightly-correction-review.md).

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

### Range-based editing with the stricter two-note case

This comparison requires distinct French action and object words, plus warmth in the greeting’s wording. Exact deletion accounts for 33 runs in the range-based editor and 27 in the earlier version.

| Version | Overall | Model required | Refused | Notes |
| --- | --- | --- | --- | --- |
| `057d00ec` rescored with the stricter case | 86/102 | 59/75 | 0 | No pass on the stricter two-note case. |
| General prompt, selection first, no style hint | 82/102 | 49/69 | 0 | Exact “scratch that” passed. Shorter reached 3/6. |
| Edit first with expanded rules and question examples | 71/102 | 38/69 | 1 | Some replies repeated the edit tags or added chatter. |
| Delimited message with explicit tone rules | 74/102 | 41/69 | 0 | Both translations passed. Shorter and warmer lost ground. |
| Delimited message with a short style hint | 87/102 | 54/69 | 0 | Shorter, warmer, both translations and questions all passed. |
| Preserve original formatting with a multiple-note cue | 90/102 | 57/69 | 0 | My style passed all three warmer attempts. |
| Same range editor without the style hint | 90/102 | 57/69 | 0 | My style had one fewer warm pass and one more pass each on formality and combined edits. |
| Multiple-note examples | 90/102 | 57/69 | 0 | Preserved the ambiguous borrowed term in the two-note translation. Its greeting still missed the warmth check. |
| Restate the current instruction after the multiple-note examples | 88/102 | 55/69 | 0 | Only candidate with a pass on the stricter two-note case. Selected for that result while retaining full shorter, warmer, translation and question results. |
| Repeat with sampling after range fixes | 94/102, then 85/102 | 61/69, then 52/69 | 0 | Variation crossed both gates. The higher run passed the stricter two-note case 4/9. |
| Greedy decoding with the same examples | 90/102 | 57/69 | 0 | Shorter, warmer, translation and questions passed every repeat. The two-note greeting still missed the warmth check. |
| Greedy decoding with compact examples | 90/102 | 57/69 | 0 | Same score in calibration and verification. Passed the 83.2% overall and 77.6% model-required gates. |
| Cleanup and writing settings restored, merged head `377eef108` | 90/102 | 57/69 | 0 | Matched every case and style in the preceding verification. Both gates passed. |

Seven cases were added for writing with his voice (named-word change, softer-but-keep-the-disagreement, checklist, selection, last dictation twice, keep the original). The recorded score above is stale until the Mac runs the bench again; the threshold is unchanged.
