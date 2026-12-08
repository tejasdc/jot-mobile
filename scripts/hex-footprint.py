#!/usr/bin/env python3
"""Count Jot's hand edits to the files it inherited from Hex.

  hex-footprint.py          list the places, against Hex's base with the mechanical changes applied
  hex-footprint.py check    fail if a file has more places than ios/HEX_HOOKS records
  hex-footprint.py record   write the current places to ios/HEX_HOOKS

The comparison is between the rebranded Hex baseline and the files on disk. Jot-only
files, Hex's test suite, and all mechanical changes applied to the baseline are excluded.
Each separate text hunk counts once. A binary edit or mode-only edit counts once.
An upstream file removed outside the mechanical recipe is reported separately.
"""
import argparse
import importlib.util
import json
import os
import pathlib
import sys
import tempfile

# Checking the footprint must leave the checkout clean on machines without a shared Python cache.
sys.dont_write_bytecode = True
HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("hex_sync", HERE / "hex-sync.py")
sync = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync)
BUDGET = sync.ROOT / "ios" / "HEX_HOOKS"


def baseline_commit():
    try:
        base = sync.base()
        commit, ref = base["commit"], base["ref"]
        if not all(isinstance(value, str) and value for value in (commit, ref)):
            raise ValueError("commit and ref must be nonempty strings")
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(f"Cannot read the Hex baseline in ios/HEX_BASE: {error}")

    tree = f"{commit}:ios"
    if not sync.git("cat-file", "-e", tree, check=False).returncode:
        return commit
    print(f"Fetching the recorded Hex baseline {ref} ({commit})", file=sys.stderr)
    try:
        sync.fetch(ref)
    except SystemExit as error:
        sys.exit(f"Cannot fetch the Hex baseline {ref} ({commit}): {error}")
    if sync.git("cat-file", "-e", tree, check=False).returncode:
        sys.exit(f"The recorded Hex baseline {commit} has no available ios tree after fetching {ref}.")
    return commit


def places():
    commit = baseline_commit()
    with tempfile.TemporaryDirectory() as scratch:
        base = sync.renamed_tree(commit, scratch)
        # Seed a private index with Hex's paths so Jot-only additions stay out of the count.
        # Staging into that index reads the files the build will use and preserves the real index.
        env = {**os.environ, "GIT_INDEX_FILE": str(pathlib.Path(scratch) / "index")}
        sync.git("read-tree", "--prefix=ios/", base, env=env)
        baseline = sync.out("write-tree", env=env)
        sync.git("add", "-u", "--", "ios", env=env)
        working = sync.out("write-tree", env=env)

    diff = ("diff", "--no-renames", "--no-ext-diff", "--no-textconv")
    paths = sync.git(*diff, "--name-status", "-z", baseline, working, "--", "ios",
                     ":(exclude)ios/HEXMobileTests", ":(exclude)ios/HEX_BASE",
                     ":(exclude)ios/HEX_HOOKS").stdout.split(b"\0")
    counts, removed = {}, []
    for status, path in zip(paths[::2], paths[1::2]):
        path = os.fsdecode(path)
        name = path.removeprefix("ios/")
        if status == b"D":
            removed.append(name)
            continue
        patch = sync.git(*diff, "--no-color", "--diff-algorithm=myers", "--indent-heuristic",
                         "--inter-hunk-context=0", "-U0", baseline, working,
                         "--", f":(top,literal){path}").stdout
        counts[name] = max(1, sum(line.startswith(b"@@ ") for line in patch.splitlines()))
    return dict(sorted(counts.items())), sorted(removed)


def budget():
    try:
        allowed = json.loads(BUDGET.read_text())
        if not isinstance(allowed, dict) or any(type(count) is not int or count < 1 for count in allowed.values()):
            raise ValueError("expected a JSON object of file paths and positive counts")
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot read the recorded Hex footprint in ios/HEX_HOOKS: {error}")
    return allowed


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", nargs="?", choices=("list", "check", "record"), default="list")
    command = parser.parse_args().command
    allowed = budget() if command == "check" else {}
    found, removed = places()
    total = f"{sum(found.values())} hand-edited places in {len(found)} of Hex's files"
    if removed:
        for name in removed:
            print(f"{name}: removed from the working tree", file=sys.stderr)
        if command != "list":
            sys.exit("Hex files disappeared. Restore them or put intentional removals in the mechanical rebrand.")
    if command == "record":
        BUDGET.write_text(json.dumps(found, indent=1) + "\n")
    elif command == "check":
        grown = {name: (count, allowed.get(name, 0)) for name, count in found.items() if count > allowed.get(name, 0)}
        if grown:
            for name, (count, was) in grown.items():
                print(f"{name}: {count} places, {was} recorded", file=sys.stderr)
            sys.exit("Jot's changes to Hex's files grew. Put the code in a Jot file and leave a one-line "
                     "hook, or a mechanical change in rebrand-hex.py; record only what neither can hold.")
    else:
        for name, count in found.items():
            print(f"{count:4}  {name}")
    print(total)


if __name__ == "__main__":
    main()
