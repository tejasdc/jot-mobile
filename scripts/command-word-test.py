#!/usr/bin/env python3
"""How well each candidate command word is heard, and how often it fires by mistake.

    python3 scripts/command-word-test.py                  # the full run, on a Mac
    python3 scripts/command-word-test.py --quick          # a few minutes: fewer voices and sentences
    python3 scripts/command-word-test.py --real DIR       # add real recordings (layout below)
    python3 scripts/command-word-test.py --self-test      # check the scoring itself; runs anywhere

What it does, for each candidate (hashtag, quill quill, red quill, red pen, ink note):
  1. Says sentences that contain the word, with macOS `say` in several voices.
  2. Says a few hundred ordinary sentences that do not (some use its parts: "a red pen", "text me
     back"), in two voices.
  3. Plays every recording through the speech engines Gari ships (Parakeet V2 through
     FluidAudio; Apple's SpeechTranscriber and DictationTranscriber) with ios/bench/command-word,
     which hands each transcript to the app's own splitter (SpokenCommands), so a word counts as
     heard exactly when the app would act on it.
  4. Prints a table: missed rate (the word was said, the app did not act on it, or took the wrong
     instruction), spelled as configured (the transcript holds the word as typed here, not a
     variant such as "hash tag"), and false-activation rate (the app acted on an ordinary sentence).
     The ending phrase gets the same table, after the configured mark.

Needs a Mac with Apple silicon, macOS 26 or later, Xcode 26 (swift 6.1+), a network for the first
run (FluidAudio downloads Parakeet; Apple downloads its speech model), and Apple Intelligence not
needed. Synthesised voices are a floor, not the truth: a voice that never mumbles, never has a
cold, never talks over a fan. Real recordings go in --real as
  DIR/positive/<word, spaces as dashes>/*.wav   (the word, then "make that shorter.")
  DIR/ending/*.wav       (the mark, "make that shorter", the ending phrase, "then bring the deck.")
  DIR/negative/*.wav     (ordinary speech without any of them)
Results: tmp/command-word-test/results.json and results.md (also printed).
"""
import argparse
import collections
import importlib.util
import json
import pathlib
import platform
import re
import shutil
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
RUNNER = REPO / "ios/bench/command-word/main.swift"
SENTENCES = REPO / "scripts/command-word-test/ordinary-sentences.txt"
OUT = REPO / "tmp/command-word-test"
SPOKEN_MARK = REPO / "ios/HEXShared/Jot/SpokenMark.swift"

CANDIDATES = ["hashtag", "quill quill", "red quill", "red pen", "ink note"]
VOICES = ["Samantha", "Daniel", "Karen", "Moira", "Tessa", "Alex"]
ENGINES = ["parakeet", "apple", "dictation"]

# (what is said before the mark, the instruction); the sentence is "<lead> <mark> <instruction>."
POSITIVE = [
    ("Meet me at noon tomorrow.", "make that shorter"),
    ("I think the proposal is solid.", "make that sound warmer"),
    ("We shipped the build on Friday.", "scratch that"),
    ("Pick up milk and eggs on the way home.", "make that a list"),
    ("The plane lands at nine.", "change nine to ten"),
    ("Thanks for the help yesterday.", "add an emoji"),
    ("I disagree with the schedule.", "make that softer but keep the disagreement"),
    ("Dear team, the report is ready.", "make that more formal"),
    ("Call the dentist on Monday.", "translate that into French"),
    ("The garden needs watering.", "remove the last sentence"),
]
# With the ending phrase: "<lead> <mark> <instruction> <ending> <after>."
ENDING = [
    ("Meet me at noon tomorrow.", "make that shorter", "then bring the deck"),
    ("I think the proposal is solid.", "make that sound warmer", "and send it to Priya"),
    ("Call the dentist on Monday.", "translate that into French", "I will be late on Tuesday"),
]
# An instruction that merely sounds like it is ending: must run on to its sentence end.
ENDING_NEGATIVE = [
    ("Meet me at noon tomorrow.", "make that shorter and send it back to the text editor"),
    ("We shipped the build on Friday.", "add a line about the text message that came back"),
]


def read_definition(name):
    """The mark and ending phrase as the app defines them, so there is one place to change."""
    found = re.search(rf'static let {name} = "([^"]+)"', SPOKEN_MARK.read_text())
    if not found:
        sys.exit(f"Could not read {name} from {SPOKEN_MARK}")
    return found.group(1)


def normal(text):
    return " ".join(re.sub(r"[^a-z0-9' ]+", " ", text.lower().replace("’", "'")).split())


# -- The recordings ------------------------------------------------------------------------------

def installed_voices(wanted):
    if shutil.which("say") is None:
        sys.exit("macOS `say` is needed to synthesise the sentences; run this on the Mac.")
    listing = subprocess.run(["say", "-v", "?"], capture_output=True, text=True).stdout
    have = {line.split()[0] for line in listing.splitlines() if line.strip()}
    voices = [voice for voice in wanted if voice in have]
    if len(voices) < 3:
        sys.exit(f"Fewer than three of {wanted} are installed ({voices}). Pass --voices with installed ones.")
    return voices


def synthesise(text, voice, path):
    aiff = path.with_suffix(".aiff")
    subprocess.run(["say", "-v", voice, "-o", str(aiff), text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", str(aiff), str(path)], check=True)
    aiff.unlink()


def build_manifest(work, args, mark, ending):
    """Every recording with what it should produce. Returns the manifest and the expectations."""
    audio = work / "audio"
    audio.mkdir()
    voices = installed_voices(args.voices)
    negative_voices = voices[:2]
    entries, expect = [], {}

    def add(kind, text, voice, triggers, **detail):
        key = f"{len(entries):05d}"
        path = audio / f"{key}.wav"
        synthesise(text, voice, path)
        entries.append({"id": key, "path": str(path), "triggers": triggers})
        expect[key] = {"kind": kind, "said": text, "voice": voice, **detail}

    positives = POSITIVE[:3] if args.quick else POSITIVE
    for word in CANDIDATES:
        for lead, instruction in positives:
            for voice in voices:
                add("positive", f"{lead} {word} {instruction}.", voice, [word], word=word, instruction=instruction)
    for lead, instruction, after in (ENDING[:1] if args.quick else ENDING):
        for voice in voices:
            add("ending", f"{lead} {mark} {instruction} {ending} {after}.", voice, [mark],
                word=ending, instruction=instruction, after=after)
    for lead, instruction in ENDING_NEGATIVE:
        for voice in negative_voices:
            add("ending-negative", f"{lead} {mark} {instruction}.", voice, [mark], word=ending, instruction=instruction)
    sentences = [line.strip() for line in SENTENCES.read_text().splitlines() if line.strip()]
    for sentence in sentences[: 60 if args.quick else len(sentences)]:
        for voice in negative_voices:
            add("negative", sentence, voice, CANDIDATES)
    if args.real:
        add_real(args.real, entries, expect, mark, ending)
    return entries, expect


def add_real(folder, entries, expect, mark, ending):
    folder = pathlib.Path(folder)

    def take(kind, files, triggers, **detail):
        for file in sorted(files):
            key = f"{len(entries):05d}"
            entries.append({"id": key, "path": str(file.resolve()), "triggers": triggers})
            expect[key] = {"kind": kind, "said": f"(real recording {file.name})", "voice": "real", **detail}

    for word_folder in sorted((folder / "positive").glob("*")):
        word = word_folder.name.replace("-", " ")
        take("positive", word_folder.glob("*.wav"), [word], word=word, instruction="make that shorter")
    take("ending", (folder / "ending").glob("*.wav"), [mark], word=ending,
         instruction="make that shorter", after="then bring the deck")
    take("negative", (folder / "negative").glob("*.wav"), CANDIDATES)


# -- Running the engines (Mac) -----------------------------------------------------------------

def run_engines(work, entries, engines):
    sources = work / "Sources/Runner"
    sources.mkdir(parents=True)
    for line in (REPO / "scripts/pipeline-sources.txt").read_text().split():
        names = sorted(str(p.relative_to(REPO)) for p in REPO.glob(line)) if "*" in line else [line]
        for name in names:
            text = (REPO / name).read_text()
            text = text.replace("[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]")
            text = text.replace(
                "FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?",
                "Optional(FileManager.default.temporaryDirectory)?")
            (sources / pathlib.Path(name).name).write_text(text)
    stubs = (REPO / "scripts/linux-check-stubs.swift").read_text()
    stubs = re.sub(r"extension String \{\n    init\(localized value: String\).*\n\}\n", "", stubs)  # Foundation has it
    (sources / "Stubs.swift").write_text(stubs)
    shutil.copy(RUNNER, sources / "main.swift")
    (work / "Package.swift").write_text(
        "// swift-tools-version: 6.1\nimport PackageDescription\n"
        'let package = Package(name: "Runner", platforms: [.macOS("26.0")], dependencies: [\n'
        '    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5", traits: [])],\n'
        '  targets: [.executableTarget(name: "Runner", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])])\n')
    (work / "manifest.json").write_text(json.dumps(entries))
    subprocess.run(["swift", "run", "-c", "release", "Runner", "manifest.json", "heard.json", ",".join(engines)],
                   cwd=work, check=True)
    return json.loads((work / "heard.json").read_text())


# -- Scoring -------------------------------------------------------------------------------------

def spelled_as_configured(text, word):
    return f" {normal(word)} " in f" {normal(text)} "


def judge(expectation, heard):
    """Per recording and word: did the app act on it, as it should (positives) or should not."""
    kind = expectation["kind"]
    out = {}
    for trigger, reading in heard["readings"].items():
        fired = reading["hasMarkers"]
        instructions = [normal(i) for i in reading["instructions"]]
        if kind == "positive":
            out[trigger] = {
                "missed": not fired,
                "wrong": fired and normal(expectation["instruction"]) not in instructions,
                "spelled": spelled_as_configured(heard["text"], expectation["word"]),
            }
        elif kind == "ending":
            good = (fired and instructions[:1] == [normal(expectation["instruction"])]
                    and normal(expectation["after"]) in normal(reading["dictated"])
                    and normal(expectation["word"]) not in normal(reading["dictated"]))
            out[trigger] = {"missed": not good, "wrong": False,
                            "spelled": spelled_as_configured(heard["text"], expectation["word"])}
        elif kind == "ending-negative":
            early = not (fired and instructions and instructions[0].endswith(normal(expectation["instruction"])[-12:]))
            out[trigger] = {"false": early}
        else:
            out[trigger] = {"false": fired}
    return out


def tabulate(entries, expect, heard, engines):
    counts = collections.defaultdict(lambda: collections.Counter())
    errors = collections.Counter()
    for item in heard:
        if item.get("error"):
            errors[item["engine"]] += 1
            continue
        expectation = expect[item["id"]]
        for trigger, verdict in judge(expectation, item).items():
            kind = expectation["kind"]
            group = "ending" if kind.startswith("ending") else "word"
            row = counts[(item["engine"], trigger if group == "word" else expectation["word"], group)]
            if kind in ("positive", "ending"):
                row["said"] += 1
                row["missed"] += verdict["missed"]
                row["wrong"] += verdict["wrong"]
                row["spelled"] += verdict["spelled"]
            else:
                row["ordinary"] += 1
                row["false"] += verdict["false"]
    lines = ["| Engine | Word | Said | Missed | Wrong instruction | Spelled as configured | Ordinary sentences | False activation |",
             "| --- | --- | --- | --- | --- | --- | --- | --- |"]

    def pct(part, whole):
        return f"{100 * part / whole:.1f}%" if whole else "n/a"

    for engine in engines:
        for word in CANDIDATES + sorted({k[1] for k in counts if k[2] == "ending"}):
            group = "word" if word in CANDIDATES else "ending"
            row = counts.get((engine, word, group))
            if row is None:
                continue
            label = word if group == "word" else f"{word} (after the mark)"
            lines.append(
                f"| {engine} | {label} | {row['said']} | {pct(row['missed'], row['said'])} | "
                f"{pct(row['wrong'], row['said'])} | {pct(row['spelled'], row['said'])} | "
                f"{row['ordinary']} | {pct(row['false'], row['ordinary'])} |")
    notes = [f"{engine}: {count} recordings could not be transcribed" for engine, count in errors.items()]
    return "\n".join(lines + [""] + notes), counts


# -- Checking the scoring without a Mac ---------------------------------------------------------

def self_test():
    """A made-up engine that mishears known words: the table must show exactly those rates."""
    expect, heard = {}, []
    for index in range(10):
        key = f"p{index}"
        expect[key] = {"kind": "positive", "word": "red pen", "instruction": "make that shorter", "said": ""}
        # One in ten is heard as "red pan": missed. One as "red pen make that short": wrong instruction.
        text = "Meet. red pan make that shorter." if index == 0 else (
            "Meet. red pen make that short." if index == 1 else "Meet. red pen make that shorter.")
        heard.append({"id": key, "engine": "fake", "text": text, "readings": {"red pen": reading(text, "red pen")}})
    for index in range(20):
        key = f"n{index}"
        expect[key] = {"kind": "negative", "said": ""}
        text = "I need a red pen to sign the form." if index < 3 else "Text me back when you land."
        heard.append({"id": key, "engine": "fake", "text": text,
                      "readings": {"red pen": reading(text, "red pen"), "hashtag": reading(text, "hashtag")}})
    table, counts = tabulate([], expect, heard, ["fake"])
    row = counts[("fake", "red pen", "word")]
    assert (row["said"], row["missed"], row["wrong"]) == (10, 1, 1), row
    assert (row["ordinary"], row["false"]) == (20, 3), row
    assert counts[("fake", "hashtag", "word")]["false"] == 0
    print(table)
    print("\nself-test passed")


def reading(text, trigger):
    """What the app's splitter would make of `text`, for the self-test's stand-in engine."""
    found = re.search(rf"\b{re.escape(trigger)}\b[ ,]*(.*?)(?:[.!?]|$)", text, re.I)
    if not found:
        return {"hasMarkers": False, "instructions": [], "dictated": text}
    return {"hasMarkers": True, "instructions": [found.group(1).strip()] if found.group(1).strip() else [], "dictated": text[: found.start()].strip()}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--voices", type=lambda v: v.split(","), default=VOICES, help="comma-separated `say` voices")
    parser.add_argument("--engines", type=lambda v: v.split(","), default=ENGINES)
    parser.add_argument("--quick", action="store_true")
    parser.add_argument("--real", help="a folder of real recordings (see the top of this file)")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if platform.system() != "Darwin":
        sys.exit("This needs a Mac (say, afconvert, Apple's speech engines). `--self-test` runs anywhere.")
    mark, ending = read_definition("word"), read_definition("endingPhrase")
    global CANDIDATES
    if mark not in CANDIDATES:
        CANDIDATES = [mark] + CANDIDATES
    work = pathlib.Path(tempfile.mkdtemp(prefix="command-word-"))
    try:
        entries, expect = build_manifest(work, args, mark, ending)
        print(f"{len(entries)} recordings, {len(args.engines)} engines")
        heard = run_engines(work, entries, args.engines)
        table, _ = tabulate(entries, expect, heard, args.engines)
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / "results.json").write_text(json.dumps({"expect": expect, "heard": heard}, indent=1, ensure_ascii=False) + "\n")
        (OUT / "results.md").write_text(table + "\n")
        print("\n" + table + f"\n\nfull results: {OUT / 'results.json'}")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
