#!/usr/bin/env python3
"""Build the private evaluation set the nightly review scores a rewrite prompt against.

    jot-eval-set.py             write the set and print counts only
    jot-eval-set.py --path P    write somewhere else (still root only)

One case per dictation he edited after it was inserted where some change is a rewording or
style choice, not a mishearing or spelling fix (those belong to the speech list). A case holds
what the writer saw (`input`), what Gari typed (`inserted`) and his last text (`final`), so it
is his dictated words: the file is mode 0600 under /var/lib/jot-dictation/review, never in the
repository (it is public), a log or a message. Only counts are printed.
"""
import difflib
import importlib.util
import json
import os
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
DEFAULT = pathlib.Path("/var/lib/jot-dictation/review/rewrite-eval.jsonl")
WORDING = {"rewording", "style"}


def load_corrections():
    spec = importlib.util.spec_from_file_location("jot_corrections", HERE / "jot-corrections.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def cases(corr):
    for path in sorted(corr.RECORDS.glob("*/record.json")):
        record = json.loads(path.read_text())["record"]
        inserted = record.get("inserted") or ""
        finals = [e for e in record.get("edits") or [] if e.get("final")]
        steps = record.get("steps") or {}
        heard = steps.get("cleaned") or steps.get("heard") or ""
        if not (finals and inserted and heard):
            continue
        final = finals[-1]["final"]
        before, after = corr.words(inserted), corr.words(final)
        diff = difflib.SequenceMatcher(None, [w.lower() for w in before], [w.lower() for w in after], autojunk=False)
        kinds = []
        for tag, a, b, c, d in diff.get_opcodes():
            if tag != "equal":
                kinds.append(corr.guess(" ".join(before[a:b]), " ".join(after[c:d])))
        if any(kind in WORDING for kind in kinds):
            yield {"id": record["id"].lower()[:8], "input": heard, "inserted": inserted, "final": final,
                   "date": record["date"]}


def main(args):
    path = pathlib.Path(args[1]) if args[:1] == ["--path"] and len(args) == 2 else DEFAULT
    if args and args[:1] != ["--path"]:
        sys.exit(__doc__)
    found = list(cases(load_corrections()))
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as out:
        for case in found:
            out.write(json.dumps(case, ensure_ascii=False) + "\n")
    print(f"{len(found)} evaluation cases written (counts only; file is root-only)")


if __name__ == "__main__":
    main(sys.argv[1:])
