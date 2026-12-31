#!/usr/bin/env python3
"""Run spoken-instruction cases through Apple's on-device model with the app's own code.

    python3 scripts/writer-bench.py                 # the working tree; records the score
    python3 scripts/writer-bench.py --ref <commit>  # another version of the app code, not recorded
    python3 scripts/writer-bench.py check           # what scripts/testflight.sh requires
    python3 scripts/writer-bench.py compare --eval cases.jsonl --current current.txt --candidate proposed.txt
                                                    # does a rewrite prompt do worse on his own corrections?

Needs a Mac with Apple silicon, macOS 26 or later and Apple Intelligence on. Elsewhere it
only compiles (Swift in Docker) and says the model is unavailable.
docs/writer-bench.md has the scorecards.
"""
import argparse
import datetime
import glob
import hashlib
import json
import pathlib
import platform
import re
import shutil
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
BENCH = REPO / "ios/bench/writer"
SCORE = BENCH / "score.json"
# What decides what the model is asked and how its answer is judged. A change to any of these
# makes the recorded score stale.
PROMPT_SOURCES = [
    "scripts/writer-bench.py",
    "ios/HEXShared/DictationPipeline.swift",
    "ios/HEXShared/Jot/SpokenCommands.swift",
    "ios/HEXShared/Jot/OnDeviceWriter.swift",
    "ios/HEXShared/Jot/MyStyle.swift",
    "ios/HEXShared/Jot/JotRewrite.swift",
    "ios/HEXShared/Jot/LearnedPreferences.swift",
    "ios/bench/writer/main.swift",
    "ios/bench/writer/cases.json",
]


def linux_swift(work, command):
    """The container command on Linux. scripts/swift-image.sh decides whether swift:6.1 may be
    downloaded (exit 75: deferred, not cached and no disk room); the run itself never pulls."""
    ready = subprocess.run(["bash", str(REPO / "scripts/swift-image.sh")]).returncode
    if ready:
        sys.exit(ready)
    return ["docker", "run", "--rm", "--pull=never", "-v", f"{work}:/work", "-w", "/work", "swift:6.1", *command]


def prompt_hash():
    digest = hashlib.sha256()
    for name in PROMPT_SOURCES:
        digest.update(name.encode() + b"\0" + (REPO / name).read_bytes() + b"\0")
    return digest.hexdigest()[:16]


def check():
    threshold = json.loads((BENCH / "cases.json").read_text())["threshold"]
    how = "Run python3 scripts/writer-bench.py on the Mac and commit ios/bench/writer/score.json."
    if not SCORE.exists():
        sys.exit(f"No writing-model bench score is recorded. {how}")
    score = json.loads(SCORE.read_text())
    if score["promptHash"] != prompt_hash():
        sys.exit(f"The prompt code or bench cases changed since the recorded bench run. {how}")
    if score["passRate"] < threshold["passRate"] or score["refusals"] > threshold["refusals"]:
        sys.exit(
            f"The writing-model bench is below threshold: {score['passRate']:.0%} passed "
            f"({score['refusals']} refused); needs {threshold['passRate']:.0%} and at most "
            f"{threshold['refusals']} refused. {how}"
        )
    if score["modelRuns"] == 0 or score["modelPassRate"] < threshold["modelPassRate"]:
        sys.exit(
            f"Model-handled runs passed {score['modelPassRate']:.1%}; "
            f"need {threshold['modelPassRate']:.1%}. {how}"
        )
    missing = [case for case in threshold["requiredModelCases"] if score["modelPassesByCase"].get(case, 0) == 0]
    if missing:
        sys.exit(f"No model-handled pass on {', '.join(missing)}. {how}")
    print(f"writing-model bench: {score['passRate']:.1%} overall, {score['modelPassRate']:.1%} model, "
          f"{score['refusals']} refused")


def source_paths():
    for line in (REPO / "scripts/pipeline-sources.txt").read_text().split():
        if "*" in line:
            yield from sorted(str(pathlib.Path(p).relative_to(REPO)) for p in glob.glob(str(REPO / line)))
        else:
            yield line


def build(work, ref):
    mac = platform.system() == "Darwin"
    sources = work / "Sources/Bench"
    sources.mkdir(parents=True)
    for name in source_paths():
        if ref:
            shown = subprocess.run(["git", "-C", str(REPO), "show", f"{ref}:{name}"], capture_output=True, text=True)
            if shown.returncode:  # The file did not exist yet in that version.
                continue
            text = shown.stdout
        else:
            text = (REPO / name).read_text()
        if not mac:
            text = re.sub(r"(?m)^import NaturalLanguage\n", "", text)
            text = re.sub(r"(?m)^import Darwin$", "import Glibc", text)
        # A command-line tool has no App Group, and Linux no file protection.
        text = text.replace("[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]")
        text = text.replace("FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?",
                            "Optional(FileManager.default.temporaryDirectory)?")
        (sources / pathlib.Path(name).name).write_text(text)
    stubs = (REPO / "scripts/linux-check-stubs.swift").read_text()
    if mac:  # Foundation has its own String(localized:).
        stubs = re.sub(r"extension String \{\n    init\(localized value: String\).*\n\}\n", "", stubs)
    (sources / "Stubs.swift").write_text(stubs)
    shutil.copy(BENCH / "main.swift", sources / "main.swift")
    platforms = ', platforms: [.macOS("26.0")]' if mac else ""
    (work / "Package.swift").write_text(
        "// swift-tools-version: 6.0\nimport PackageDescription\n"
        f'let package = Package(name: "Bench"{platforms}, targets: [.executableTarget(name: "Bench")])\n')


def run(args):
    starting_hash = prompt_hash() if not args.ref and not args.only else None
    work = pathlib.Path(tempfile.mkdtemp(prefix="writer-bench-"))
    try:
        build(work, args.ref)
        shutil.copy(BENCH / "cases.json", work / "cases.json")
        command = ["swift", "run", "-c", "release", "Bench", "cases.json", "results.json", str(args.repeats)]
        if args.only:
            command.append(args.only)
        if platform.system() != "Darwin":
            command = linux_swift(work, command)
        status = subprocess.run(command, cwd=work).returncode
        if status:
            sys.exit(status)
        results = json.loads((work / "results.json").read_text())
        out = pathlib.Path(args.out) if args.out else REPO / "tmp/writer-bench.json"
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(results, indent=2, ensure_ascii=False) + "\n")
        print(f"full results: {out}")
        if starting_hash is not None:
            if prompt_hash() != starting_hash:
                sys.exit("Prompt sources changed while the bench ran. Rerun before recording the score.")
            SCORE.write_text(json.dumps({
                "promptHash": starting_hash,
                "passRate": results["passRate"],
                "refusals": results["refusals"],
                "runs": results["total"],
                "modelRuns": results["modelTotal"],
                "modelPassRate": results["modelPassRate"],
                "modelPassesByCase": results["modelPassesByCase"],
                "macOS": platform.mac_ver()[0],
                "date": datetime.date.today().isoformat(),
            }, indent=2) + "\n")
            print(f"recorded: {SCORE.relative_to(REPO)}")
    finally:
        shutil.rmtree(work, ignore_errors=True)


def compare(args):
    """Score the current and a proposed `rewritePrompt` against his corrections.

    The evaluation file is his dictated words (scripts/jot-eval-set.py makes it on the server):
    it is read from where it is, never copied into the repository, and the per-case report goes
    to a local untracked path. What is printed is counts only. Exit 1 when the candidate is worse
    overall or has refusals the current prompt did not.
    """
    evaluation = pathlib.Path(args.eval)
    prompts = [("current", pathlib.Path(args.current).read_text().strip()),
               ("candidate", pathlib.Path(args.candidate).read_text().strip())]
    work = pathlib.Path(tempfile.mkdtemp(prefix="writer-bench-"))
    try:
        build(work, args.ref)
        shutil.copy(evaluation, work / "eval.jsonl")
        (work / "candidates.json").write_text(json.dumps([{"name": n, "prompt": p} for n, p in prompts]))
        command = ["swift", "run", "-c", "release", "Bench", "compare", "eval.jsonl", "candidates.json",
                   "report.json", "summary.json", str(args.repeats)]
        if platform.system() != "Darwin":
            command = linux_swift(work, command)
        status = subprocess.run(command, cwd=work).returncode
        if status:
            sys.exit(status)
        report = pathlib.Path(args.report)
        report.parent.mkdir(parents=True, exist_ok=True)
        report.write_text((work / "report.json").read_text())
        report.chmod(0o600)
        summary = json.loads((work / "summary.json").read_text())
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for row in summary:
        print(f"{row['name']}: {row['cases']} cases, mean distance to his final text {row['meanDistance']:.3f} (model's own reply {row['meanRawDistance']:.3f}), "
              f"{row['refusals']} refusals, {row['fallbacks']} not rewritten, "
              f"{row['worseThanFirst']} worse and {row['betterThanFirst']} better than current")
    current, candidate = summary
    # The app throws out a rewrite that fails its checks and types Polished instead, which hides
    # a bad prompt behind the fallback: more fallbacks, or a worse raw reply, is worse too.
    ok = (candidate["meanDistance"] <= current["meanDistance"] and candidate["meanRawDistance"] <= current["meanRawDistance"]
          and candidate["refusals"] <= current["refusals"] and candidate["fallbacks"] <= current["fallbacks"])
    print(f"verdict: {'no worse' if ok else 'WORSE'} (lower distance is closer to his text)")
    print(f"per-case report (his words, local only): {report}")
    sys.exit(0 if ok else 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", nargs="?", choices=["run", "check", "compare"], default="run")
    parser.add_argument("--ref", help="take the app's source files from this commit")
    parser.add_argument("--repeats", type=int, default=3, help="runs of each case (the model varies)")
    parser.add_argument("--only", help="only cases whose id contains this")
    parser.add_argument("--out", help="where to write the full results")
    parser.add_argument("--eval", help="compare: the evaluation JSONL (scripts/jot-eval-set.py)")
    parser.add_argument("--current", help="compare: file holding the published rewritePrompt")
    parser.add_argument("--candidate", help="compare: file holding the proposed rewritePrompt")
    parser.add_argument("--report", default=str(REPO / "tmp/rewrite-compare-report.json"),
                        help="compare: where the per-case report (his words) goes; untracked")
    args = parser.parse_args()
    if args.command == "check":
        check()
    elif args.command == "compare":
        if not (args.eval and args.current and args.candidate):
            parser.error("compare needs --eval, --current and --candidate")
        compare(args)
    else:
        if args.repeats != 3 and not (args.ref or args.only):
            parser.error("a recorded score uses 3 repeats")
        run(args)


if __name__ == "__main__":
    main()
