#!/usr/bin/env python3
"""How much of Hex's code Jot has edited by hand: what a Hex release can collide with.

  hex-footprint.py          list the places, against Hex's base with the mechanical changes applied
  hex-footprint.py check    fail if a file has more places than ios/HEX_HOOKS records
  hex-footprint.py record   write the current places to ios/HEX_HOOKS

Names, removed files and anything else rebrand-hex.py does on both sides are not counted:
they cannot collide. Jot's own files are not counted either. Hex's tests are left out.
"""
import importlib.util
import json
import pathlib
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("hex_sync", HERE / "hex-sync.py")
sync = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync)
BUDGET = sync.ROOT / "ios" / "HEX_HOOKS"


def places():
    with tempfile.TemporaryDirectory() as scratch:
        base = sync.renamed_tree(sync.base()["commit"], scratch)
    diff = sync.out("diff", "-U0", "--diff-filter=M", base, "HEAD:ios", "--", ".", ":(exclude)HEXMobileTests",
                    ":(exclude)HEX_BASE", ":(exclude)HEX_HOOKS")
    counts, name = {}, None
    for line in diff.splitlines():
        if line.startswith("+++ b/"):
            name = line[6:]
        elif line.startswith("@@") and name:
            counts[name] = counts.get(name, 0) + 1
    return dict(sorted(counts.items()))


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "list"
    found = places()
    total = f"{sum(found.values())} hand-edited places in {len(found)} of Hex's files"
    if command == "record":
        BUDGET.write_text(json.dumps(found, indent=1) + "\n")
    elif command == "check":
        allowed = json.loads(BUDGET.read_text())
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
