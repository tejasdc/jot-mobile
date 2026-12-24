# Optimising Gari's rewrite prompt: DSPy and what we do instead, for now

Tejas, Dec 9: "probably also look into like things like DSPy and things like that to like
optimize our prompt here." Dec 10: the nightly agent updates the prompt and tests "that those
prompts are … actually helping produce the right kind of … style that I want."

## What DSPy is

DSPy (Stanford) treats a prompt as a program: a signature (inputs → outputs), a metric that
scores an output, and a set of examples. Its optimizers (few-shot bootstrapping, MIPROv2,
and GEPA, which rewrites the instruction text from reflections on failures) search for the
prompt that scores best on the examples. It runs in Python against any model it can call.
This summary is from DSPy's documentation as of mid-2026; releases after that are unchecked.

## How it fits Gari

| Needs | Gari today |
| --- | --- |
| A model DSPy can call | Apple's on-device model, reachable only from Swift on a Mac or the phone. A small adapter around the writer bench's Swift harness would make it callable. |
| A metric | His own edits: how far My style's output is from the text he ended with. The prompt check built on Dec 24 computes exactly this (`docs/nightly-correction-review.md`). |
| Examples | Dictations he reworded after insertion: 6 usable cases on Dec 24 (`scripts/jot-eval-set.py`), out of 57 dictations with tracked edits in 30 days. |
| A prompt to optimise | `rewritePrompt` in the vocabulary profile (1,500 characters), added to My style's instructions. |

## Decision

- Built now: the metric and the evaluation set (the prompt check). Every change to the rewrite
  prompt is scored against his corrections on Apple's model before it is published. This is the
  part of DSPy that matters at any data size.
  On Dec 24 the check flagged a deliberately formal prompt as worse (more fallbacks to Polished,
  farther raw replies) on the Mac's on-device model.
- Not yet: running DSPy's optimizers. With six examples, a search over prompts would fit those
  six edits rather than his style, and each evaluation needs the Mac. Revisit when the evaluation
  set holds at least 30 cases; `scripts/jot-eval-set.py` prints the count each time it runs.
  Then wrap the Mac harness as a DSPy model and let GEPA propose candidates, keeping the same
  publish rule.
- Alternatives considered: hand-tuning by the nightly agent with the same metric (what happens
  now); fine-tuning a model (not possible for Apple's on-device model; an adapter would need
  Apple's adapter toolkit and far more data).
