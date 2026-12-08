#!/usr/bin/env python3
"""Keep Jot current with Hex's releases.

  hex-sync.py check          what is live on the App Store, against the base Jot is built on
  hex-sync.py merge <ref>    merge that Hex release into ios/ in the current branch

Only releases live on the App Store are taken: they passed review with the in-keyboard
microphone. `merge` resolves by itself what has one right answer (files Jot removed stay
removed, names are redone by rebrand-hex.py) and stops on anything else, naming the files.
"""
import json
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASE_FILE = ROOT / "ios" / "HEX_BASE"
UPSTREAM = "https://github.com/anomalyco/hex.git"
LOOKUP = "https://itunes.apple.com/lookup?id=6836837368"
TAG = "ios-beta-appstore-{}"

# Hex's files Jot removed on purpose (AGENTS.md); a release that changes them changes nothing.
REMOVED = (
    "ios/HEXResearch", "ios/HEXResearchKeyboard", "ios/HEXResearchTests", "ios/HEXResearchUITests",
    "ios/HEXMobile/Feedback", "ios/HEXMobile/Feedback.xcconfig", "ios/HEXMobile/HexLinks.swift",
    "ios/ci_scripts", "ios/docs/releasing.md", "ios/docs/keyboard-research.md",
    "ios/HEXMobile/Assets.xcassets/WhatsNew",
)
# Files outside Hex's ios/ that Jot keeps copies of: theirs -> ours.
COPIES = {
    "tests/fixtures/hex-words": "ios/fixtures/hex-words",
    "src/dictation/cleanup/v2/fixtures": "ios/fixtures/cleanup/fixtures",
    "tests/fixtures/vocabulary/audio/term-hex-1.wav": "ios/fixtures/vocabulary/term-hex-1.wav",
    "LICENSE": "ios/LICENSE",
}


def git(*args, cwd=ROOT, check=True):
    done = subprocess.run(["git", *args], cwd=cwd, capture_output=True)
    if check and done.returncode:
        sys.exit(f"git {' '.join(args)} failed: {done.stderr.decode()[-800:]}")
    return done


def out(*args, **kwargs):
    return git(*args, **kwargs).stdout.decode().strip()


def base():
    return json.loads(BASE_FILE.read_text())


def version_key(version):
    return [int(part) for part in version.split(".")]


def check():
    with urllib.request.urlopen(LOOKUP, timeout=30) as response:
        live = json.load(response)["results"][0]["version"]
    current = base()["version"]
    result = {"live": live, "base": current}
    if version_key(live) <= version_key(current):
        result["status"] = "current"
    elif out("ls-remote", "--tags", UPSTREAM, TAG.format(live)):
        result.update(status="new", tag=TAG.format(live))
    else:
        # Apple has it before Hex has tagged it; the next check sees the tag.
        result["status"] = "waiting-for-tag"
    print(json.dumps(result))


def merge(ref):
    if out("status", "--porcelain"):
        sys.exit("commit or set aside the current changes first")
    if git("remote", "get-url", "hex-upstream", check=False).returncode:
        git("remote", "add", "hex-upstream", UPSTREAM)
    if ref.startswith("ios-beta-appstore-"):
        git("fetch", "-q", "--no-tags", "hex-upstream", f"+refs/tags/{ref}:refs/tags/{ref}")
    else:
        git("fetch", "-q", "--no-tags", "hex-upstream", ref)
    commit = out("rev-parse", f"{ref if ref.startswith('ios-beta-appstore-') else 'FETCH_HEAD'}^{{commit}}")

    with tempfile.TemporaryDirectory() as scratch:
        tree = pathlib.Path(scratch) / "hex"
        git("worktree", "add", "-q", "--detach", str(tree), commit)
        try:
            split = out("subtree", "split", "--prefix=ios", cwd=tree).splitlines()[-1]
        finally:
            git("worktree", "remove", "--force", str(tree))

    merged = git("subtree", "merge", "--prefix=ios", "--squash", split,
                 "-m", f"Merge Hex {ref} into Jot", check=False)
    conflicts = out("diff", "--name-only", "--diff-filter=U").splitlines()
    for path in list(conflicts):
        if path.startswith(REMOVED):
            git("rm", "-q", "-f", path)
            conflicts.remove(path)
    if merged.returncode and conflicts:
        print(json.dumps({"status": "conflicts", "commit": commit, "split": split, "files": conflicts}, indent=1))
        print("Resolve them (name-only differences: take theirs, rebrand redoes them), commit the merge,\n"
              f"then run: hex-sync.py finish {ref} {commit} {split}", file=sys.stderr)
        sys.exit(3)
    if git("rev-parse", "-q", "--verify", "MERGE_HEAD", check=False).returncode == 0:
        git("commit", "-q", "--no-edit")
    finish(ref, commit, split)


def finish(ref, commit, split):
    # A release may add files under folders Jot removed.
    for path in REMOVED:
        if (ROOT / path).exists():
            git("rm", "-r", "-q", "-f", "--ignore-unmatch", path)
    for theirs, ours in COPIES.items():
        for name in out("ls-tree", "-r", "--name-only", commit, "--", theirs).splitlines():
            target = ROOT / ours / name[len(theirs) + 1:] if name != theirs else ROOT / ours
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(git("show", f"{commit}:{name}").stdout)
    subprocess.run([sys.executable, str(ROOT / "scripts" / "rebrand-hex.py")], check=True)
    version = ref.removeprefix("ios-beta-appstore-") if ref.startswith("ios-beta-appstore-") else base()["version"]
    BASE_FILE.write_text(json.dumps({"version": version, "ref": ref, "commit": commit, "split": split}, indent=1) + "\n")
    git("add", "-A", "ios")
    if out("status", "--porcelain"):
        git("commit", "-q", "-m", f"Jot on Hex {version}: removed files, fixtures, names")
    print(json.dumps({"status": "merged", "version": version, "ref": ref, "commit": commit}))


if __name__ == "__main__":
    commands = {"check": check, "merge": merge, "finish": finish}
    if len(sys.argv) < 2 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    commands[sys.argv[1]](*sys.argv[2:])
