# Writing model bench

Spoken instructions run on Apple's on-device model. This bench runs them through that model on a Mac with the app's own prompt code, so a prompt change is measured before it ships.

```sh
python3 scripts/writer-bench.py                              # score the working tree and record it
python3 scripts/writer-bench.py --ref origin/jot-on-hex      # score another version; not recorded
python3 scripts/writer-bench.py --only remove --repeats 5    # a few cases while tuning; not recorded
```

- Needs Apple silicon, macOS 26 or later and Apple Intelligence on. Elsewhere it compiles and says the model is unavailable.
- It compiles the files in `scripts/pipeline-sources.txt` and drives `DictationPipeline.run` with `AppleOnDeviceWriter`: the keyboard's model, guardrails, instructions and prompt assembly. Vocabulary, learned fixes and translation are stubbed (`scripts/linux-check-stubs.swift`), and My style uses the built-in neutral guide.
- Cases are data in `ios/bench/writer/cases.json`. Every sentence there is invented, because the repository is public: never copy words from his dictation records.
- A run passes when nothing was refused, the case's check holds, every sentence no instruction names survived (95% of its words in order; 80% in My style) and there is no chatter.
- The Mac's model is not the iPhone's: a pass here is strong evidence, not proof for the phone.

## Scorecards

Record one row per version tried. No outputs and no dictated words.

| Date | Version | Passed | Refused | Notes |
| --- | --- | --- | --- | --- |
