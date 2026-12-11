#!/usr/bin/env python3
"""Corrections the nightly review has not judged, each with this script's guess.

    jot-corrections.py                      list new corrections and the guess for each
    jot-corrections.py judge KEY CLASS      record the review's own verdict
    jot-corrections.py agreement            how often the guess matched, by date

The guess is made before the reviewer's verdict and stored with it, so the agreement
rate says when this can take the judging over. Verdicts hold his dictated words, so
they live beside the records, root only, never in the repository (it is public).
"""
import datetime
import difflib
import json
import pathlib
import re
import sys

RECORDS = pathlib.Path("/var/lib/jot-dictation/records")
VERDICTS = pathlib.Path("/var/lib/jot-dictation/review/verdicts.jsonl")
CLASSES = ("mishearing", "spelling", "rewording", "style")

ONES = ("zero one two three four five six seven eight nine ten eleven twelve thirteen "
        "fourteen fifteen sixteen seventeen eighteen nineteen").split()
TENS = "_ _ twenty thirty forty fifty sixty seventy eighty ninety".split()


def spoken(number):
    n = int(number)
    if n < 20:
        return ONES[n]
    if n < 100:
        return TENS[n // 10] + (" " + ONES[n % 10] if n % 10 else "")
    if n < 1000:  # said as "five twelve", not "five hundred and twelve"
        return ONES[n // 100] + " " + (spoken(n % 100) if n % 100 else "hundred")
    return number


def words(text):
    return re.findall(r"[^\s.,!?;:\"()]+", text)


def sound(text):
    """A rough key for how English sounds: spoken numbers, merged look-alike consonants."""
    text = re.sub(r"\d+", lambda m: spoken(m.group()), text.lower())
    text = re.sub(r"[^a-z]", "", text)
    for old, new in (("ph", "f"), ("gh", ""), ("ck", "k"), ("c", "k"), ("q", "k"), ("z", "s")):
        text = text.replace(old, new)
    return re.sub(r"(.)\1+", r"\1", text)


def guess(old, new):
    if not new or not re.search(r"\w", old + new):
        return "style" if not re.search(r"\w", old + new) else "rewording"
    if not old:
        return "rewording"
    said = re.sub(r"\d+", lambda m: spoken(m.group()), new.lower())
    if re.sub(r"\W", "", said) == re.sub(r"\W", "", old.lower()):
        return "style"
    if len(words(old)) == len(words(new)) == 1 and old[0].lower() == new[0].lower():
        if difflib.SequenceMatcher(None, old.lower(), new.lower()).ratio() >= 0.8:
            return "spelling"
    return "mishearing" if difflib.SequenceMatcher(None, sound(old), sound(new)).ratio() >= 0.55 else "rewording"


def corrections():
    for path in sorted(RECORDS.glob("*/record.json")):
        record = json.loads(path.read_text())["record"]
        inserted = record.get("inserted") or ""
        # The latest final text covers the earlier edits of the same dictation.
        finals = [e for e in record.get("edits") or [] if e.get("final")]
        if not finals:
            continue
        before, after = words(inserted), words(finals[-1]["final"])
        diff = difflib.SequenceMatcher(None, [w.lower() for w in before], [w.lower() for w in after], autojunk=False)
        for tag, a, b, c, d in diff.get_opcodes():
            if tag == "equal":
                continue
            old, new = " ".join(before[a:b]), " ".join(after[c:d])
            yield {"key": f"{record['id'].lower()[:8]}:{old}>{new}", "date": record["date"], "from": old, "to": new}


def judged():
    if not VERDICTS.exists():
        return {}
    return {v["key"]: v for v in map(json.loads, VERDICTS.read_text().splitlines())}


def main(args):
    done = judged()
    if args[:1] == ["judge"] and len(args) == 3 and args[2] in CLASSES:
        found = {c["key"]: c for c in corrections()}.get(args[1])
        if not found:
            sys.exit(f"No correction {args[1]!r}")
        VERDICTS.parent.mkdir(mode=0o700, exist_ok=True)
        found.update(guess=guess(found["from"], found["to"]), verdict=args[2],
                     judged=datetime.date.today().isoformat())
        with VERDICTS.open("a") as out:
            out.write(json.dumps(found) + "\n")
    elif args == ["agreement"]:
        days = {}
        for v in done.values():
            days.setdefault(v["judged"], []).append(v["guess"] == v["verdict"])
        for day, hits in sorted(days.items()):
            print(f"{day}: {sum(hits)} of {len(hits)}")
        total = [h for hits in days.values() for h in hits]
        print(f"all: {sum(total)} of {len(total)}")
    elif not args:
        new = [c for c in corrections() if c["key"] not in done]
        for c in new:
            print(f"{c['key']!r}  guess: {guess(c['from'], c['to'])}")
        print(f"{len(new)} new")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
