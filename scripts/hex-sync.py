#!/usr/bin/env python3
"""Keep Jot current with Hex's releases.

  hex-sync.py check                  what is live on the App Store, against Jot's Hex base
  hex-sync.py merge <tag>            apply what Hex changed since the base to ios/, and commit
  hex-sync.py finish <tag> <commit>  after resolving what `merge` couldn't, and `git add`

Only releases live on the App Store are taken: they passed review with the in-keyboard
microphone. The base release and the new one are both renamed to Jot (rebrand-hex.py)
before they are compared, so only real changes can collide with Jot's own. Files Jot
removed stay removed.
"""
import json
import os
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

# Hex's files Jot removed on purpose (AGENTS.md), relative to ios/.
REMOVED = (
    "HEXResearch", "HEXResearchKeyboard", "HEXResearchTests", "HEXResearchUITests",
    "HEXMobile/Feedback", "HEXMobile/Feedback.xcconfig", "HEXMobile/HexLinks.swift",
    "ci_scripts", "docs/releasing.md", "docs/keyboard-research.md",
    "HEXMobile/Assets.xcassets/WhatsNew",
)
# Files outside Hex's ios/ that Jot keeps copies of: theirs -> ours.
COPIES = {
    "tests/fixtures/hex-words": "ios/fixtures/hex-words",
    "src/dictation/cleanup/v2/fixtures": "ios/fixtures/cleanup/fixtures",
    "tests/fixtures/vocabulary/audio/term-hex-1.wav": "ios/fixtures/vocabulary/term-hex-1.wav",
    "LICENSE": "ios/LICENSE",
}


def git(*args, check=True, **kwargs):
    done = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, **kwargs)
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


def fetch(ref):
    """The commit `ref` names upstream: a release tag, or a branch for a rehearsal."""
    if ref.startswith("ios-beta-appstore-"):
        git("fetch", "-q", "--no-tags", "hex-upstream", f"+refs/tags/{ref}:refs/tags/{ref}")
        return out("rev-parse", ref + "^{commit}")
    git("fetch", "-q", "--no-tags", "hex-upstream", ref)
    return out("rev-parse", "FETCH_HEAD^{commit}")


def renamed_tree(commit, scratch):
    """Hex's ios/ at `commit` with Jot's names, as a git tree."""
    work = pathlib.Path(scratch) / commit
    (work / "ios").mkdir(parents=True)
    (work / "scripts").mkdir()
    (work / "scripts" / "rebrand-hex.py").write_bytes((ROOT / "scripts" / "rebrand-hex.py").read_bytes())
    archive = git("archive", f"{commit}:ios").stdout
    subprocess.run(["tar", "-x", "-C", str(work / "ios")], input=archive, check=True)
    subprocess.run([sys.executable, str(work / "scripts" / "rebrand-hex.py")], check=True, capture_output=True)
    env = {**os.environ, "GIT_INDEX_FILE": str(work / "index")}
    repo = [f"--git-dir={out('rev-parse', '--absolute-git-dir')}", f"--work-tree={work / 'ios'}"]
    subprocess.run(["git", *repo, "add", "-A", "-f", "."], cwd=work / "ios", env=env, check=True)
    return subprocess.run(["git", *repo, "write-tree"], env=env, check=True, capture_output=True).stdout.decode().strip()


def merge(ref):
    if out("status", "--porcelain"):
        sys.exit("commit or set aside the current changes first")
    if git("remote", "get-url", "hex-upstream", check=False).returncode:
        git("remote", "add", "hex-upstream", UPSTREAM)
    old = base()
    fetch(old["ref"])
    commit = fetch(ref)
    with tempfile.TemporaryDirectory() as scratch:
        before, after = renamed_tree(old["commit"], scratch), renamed_tree(commit, scratch)
    kept_out = [f":(exclude){path}" for path in REMOVED]
    patch = git("diff-tree", "-r", "-p", "--binary", "--full-index", before, after, "--", ".", *kept_out).stdout
    applied = git("apply", "--3way", "--directory=ios", input=patch, check=False)
    conflicts = out("diff", "--name-only", "--diff-filter=U").splitlines()
    if conflicts:
        print(json.dumps({"status": "conflicts", "commit": commit, "files": conflicts}, indent=1))
        print(f"Resolve them, `git add` them, then run: hex-sync.py finish {ref} {commit}", file=sys.stderr)
        sys.exit(3)
    if applied.returncode:
        sys.exit(f"the release did not apply: {applied.stderr.decode()[-1500:]}")
    finish(ref, commit)


def finish(ref, commit):
    for theirs, ours in COPIES.items():
        for name in out("ls-tree", "-r", "--name-only", commit, "--", theirs).splitlines():
            target = ROOT / ours if name == theirs else ROOT / ours / name[len(theirs) + 1:]
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(git("show", f"{commit}:{name}").stdout)
    subprocess.run([sys.executable, str(ROOT / "scripts" / "rebrand-hex.py")], check=True)
    version = ref.removeprefix("ios-beta-appstore-") if ref.startswith("ios-beta-appstore-") else base()["version"]
    BASE_FILE.write_text(json.dumps({"version": version, "ref": ref, "commit": commit}, indent=1) + "\n")
    git("add", "-A", "ios")
    git("commit", "-q", "-m", f"Merge Hex {ref} into Jot")
    print(json.dumps({"status": "merged", "version": version, "ref": ref, "commit": commit}))


if __name__ == "__main__":
    commands = {"check": check, "merge": merge, "finish": finish}
    if len(sys.argv) < 2 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    commands[sys.argv[1]](*sys.argv[2:])
