#!/usr/bin/env python3
"""Is the Jot keyboard's data arriving, and is each feature behaving? Run on the server.

Reads the uploaded dictation records and the server's log of Jot requests, prints counts and
a PROBLEMS list. Exit status 1 when there is a problem. `--text` also prints each dictation's
text, for judging quality. Typing features (autocorrect, backspace, space bar) leave no
record, so nothing here says anything about them.
"""

import argparse
import collections
import datetime as dt
import json
import pathlib
import subprocess

RECORDS = pathlib.Path("/var/lib/jot-dictation/records")
PROFILE_SOCKET = "/run/thinkering/session-capabilities.sock"


def load(since):
    records = []
    for path in sorted(RECORDS.glob("*/record.json")):
        record = json.loads(path.read_text())["record"]
        date = dt.datetime.fromisoformat(record["date"].replace("Z", "+00:00"))
        if date >= since:
            record["_date"] = date
            record["_audio"] = (path.parent / "audio.wav").exists()
            records.append(record)
    return sorted(records, key=lambda record: record["_date"])


def requests(since):
    """Method, route and status of every Jot request the server logged."""
    log = subprocess.run(
        ["journalctl", "--since", f"@{int(since.timestamp())}", "-o", "cat", "--grep", "/api/jot/v1/"],
        capture_output=True, text=True).stdout
    seen = collections.Counter()
    last = {}
    for line in log.splitlines():
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if "route" not in entry:
            continue
        key = (entry.get("method"), entry["route"].split("/v1/")[-1], entry.get("status"))
        seen[key] += 1
        last[key] = dt.datetime.fromtimestamp(entry["time"] / 1000, dt.timezone.utc)
    return seen, last


def profile():
    out = subprocess.run(
        ["curl", "-s", "--unix-socket", PROFILE_SOCKET, "http://x/jot/vocabulary-profile"],
        capture_output=True, text=True).stdout
    try:
        return json.loads(out).get("current")
    except ValueError:
        return {"error": out[:200]}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hours", type=int, default=24)
    parser.add_argument("--since", type=dt.datetime.fromisoformat, help="ISO time with offset; replaces --hours")
    parser.add_argument("--text", action="store_true")
    args = parser.parse_args()
    now = dt.datetime.now(dt.timezone.utc)
    since = args.since or now - dt.timedelta(hours=args.hours)
    records = load(since)
    problems = []

    print(f"Dictations since {since:%m-%d %H:%M %Z}: {len(records)}")
    seen, last = requests(since)
    for key, count in sorted(seen.items(), key=str):
        print(f"  server: {key[0]} {key[1]} -> {key[2]} x{count} (last {last[key]:%H:%M} UTC)")
        if key[2] and key[2] >= 400:
            problems.append(f"server refused {key[0]} {key[1]} with {key[2]}, {count} times")
    current = profile()
    print("Speech list profile:", "none published" if not current else json.dumps(current)[:300])
    if not records:
        problems.append("no dictation records have arrived")

    count = collections.Counter
    # A recording he cancelled or that held no speech says nothing about the engine.
    heard = [r for r in records if r.get("failure") not in ("Cancelled", "No speech heard.")]
    print(f"Cancelled or silent: {len(records) - len(heard)}")
    engines = count(r.get("engine") for r in heard)
    print("Engine:", dict(engines))
    print("Why not Parakeet:", dict(count(r["parakeetFallback"] for r in heard if r.get("parakeetFallback"))))
    parakeet = sum(n for engine, n in engines.items() if engine and "parakeet" in engine.lower())
    if len(heard) >= 5 and parakeet < 0.9 * len(heard):
        problems.append(f"Parakeet served {parakeet} of {len(heard)}, under 90%")

    died = [r for r in records if any(not a.get("ended") for a in r.get("attempts") or [])
            and now - r["_date"] > dt.timedelta(minutes=10)]
    warned = sum(a.get("memoryWarnings", 0) for r in records for a in r.get("attempts") or [])
    print(f"Memory warnings: {warned}; transcriptions that never ended: {len(died)}")
    if died:
        problems.append(f"{len(died)} dictations were cut off, likely iOS closing the keyboard")

    for label, items in (
        ("no audio uploaded", [r for r in records if not r["_audio"] and now - r["_date"] > dt.timedelta(hours=10)]),
        ("dictation failed", [r for r in heard if r.get("failure")]),
        ("spoken instructions left out", [r for r in records if r.get("instructionFailure")]),
        ("My style fell back to Polished", [r for r in records if r.get("styleFallback")]),
    ):
        if items:
            reasons = count(r.get("failure") or r.get("instructionFailure") or r.get("styleFallback") for r in items)
            problems.append(f"{label}: {len(items)} {dict(reasons) if any(reasons) else ''}")

    lists = [r["wordList"] for r in records if r.get("wordList")]
    print(f"Speech list ran on {sum(not w.get('notUsed') for w in lists)} of {len(lists)}; "
          f"swaps {sum(len(w.get('swaps') or []) for w in lists)}; "
          f"not used: {dict(count(w['notUsed'] for w in lists if w.get('notUsed')))}")
    if lists and all(w.get("notUsed") for w in lists):
        problems.append("the speech list never ran")

    rewrites = [w for r in records for w in r.get("rewrites") or []]
    refused = count(w["notApplied"] for w in rewrites if w.get("notApplied"))
    print(f"Rewrites: {len(rewrites)}, undone {sum(w.get('undone', False) for w in rewrites)}, refused {dict(refused)}")
    if refused:
        problems.append(f"Rewrite changed nothing {sum(refused.values())} times: {dict(refused)}")
    print("Dictations with spoken instructions:", sum(bool(r.get("spokenInstructions")) for r in records))

    edits = [e for r in records for e in r.get("edits") or []]
    print(f"Corrections: {len(edits)} on {sum(bool(r.get('edits')) for r in records)} dictations, "
          f"outcomes {dict(count(e['outcome'] for e in edits))}")
    if len(records) >= 10 and not edits:
        problems.append("ten or more dictations and not one edit was followed")

    waits = sorted((r.get("transcriptionMilliseconds") or 0) + (r.get("pipelineMilliseconds") or 0)
                   for r in records if r.get("recordingSeconds", 0) <= 30 and r.get("transcriptionMilliseconds"))
    if waits:
        median = waits[len(waits) // 2]
        print(f"Wait after Done, recordings up to 30 s: median {median} ms, slowest {waits[-1]} ms")
        if median > 3000:
            problems.append(f"short dictations take {median} ms (median) to appear")

    print("Why recording ended:", dict(count(r["endedBecause"] for r in records if r.get("endedBecause"))))
    # Which kinds of text box he dictates into (return key|keyboard type|content type): the only
    # sign iOS gives of the app, so this shows whether Slack's box and iMessage's differ.
    print("Boxes dictated into:", dict(count(f"{r['box']} -> {r.get('destination')}" for r in records if r.get("box"))))
    for r in [r for r in records if r.get("hides")][-10:]:
        print(f"Keyboard hidden {r['_date']:%m-%d %H:%M}: {r['hides']} time(s), {r.get('hiddenSeconds', 0):.1f} s, "
              f"audio from {r.get('hiddenAudioSeconds', 0):.1f} s of it, ended {r.get('endedBecause')}")

    # What was on the clipboard, by type name: how we learn what an app (Gmail) copies.
    for r in [r for r in records if r.get("clipboard")][-5:]:
        c = r["clipboard"]
        field = {True: "empty", False: "had text", None: "unknown"}[c.get("fieldWasEmpty")]
        offer = f"not offered: {', '.join(c['notOffered'])}" if c["notOffered"] else "offered"
        print(f"Clipboard {r['_date']:%m-%d %H:%M}: {c['items']} item(s), types {c['types']}, "
              f"hasStrings {c['hasStrings']}, hasURLs {c['hasURLs']}, field {field}, Paste {offer}")

    if args.text:
        for r in records:
            print(f"\n--- {r['_date']:%m-%d %H:%M} {r.get('engine')} {r.get('recordingSeconds', 0):.0f}s {r.get('style')}")
            print("heard:   ", r.get("speechText"))
            print("inserted:", r.get("inserted"))
            for e in r.get("edits") or []:
                print("edit:    ", e.get("outcome"), [(c["from"], c["to"]) for c in e.get("changes") or []])

    print("\nPROBLEMS:" if problems else "\nNo problems found.")
    for problem in problems:
        print(" -", problem)
    raise SystemExit(1 if problems else 0)


if __name__ == "__main__":
    main()
