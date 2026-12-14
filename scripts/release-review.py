#!/usr/bin/env python3
"""The security review every Gari release must pass, and the record that proves it.

Gari's keyboard sees everything Tejas types, so no build reaches TestFlight until a reviewer
has read every change since the last release (docs/release-review.md). This script is the
software half of that review; the reviewer agent supplies the judgment.

    status   (server) what is waiting since the last release, read from the Mac's upload receipt,
             and whether a release is due (exit 0 due, 10 nothing new, 11 too soon, 12 Mac asleep)
    scan     the risk scan of a range: changes that touch what the keyboard can reach
    record   write the review record for a reviewed commit (docs/release-reviews/)
    check    (Mac, run by scripts/testflight.sh) refuse a release without a passing review of
             exactly this code, covering everything since the last upload, on the cadence;
             write the review's changelog as the What to Test notes
"""
import argparse
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
RECORDS = REPO / "docs" / "release-reviews"
BUNDLE = "com.jot.mobile.Jot"
BRANCH = "jot-on-hex"
# Everything that goes into the app or decides how it is built. A change anywhere here needs review.
RELEASED_PATHS = ["ios", "build.sh", "scripts"]
# Source compiled into the keyboard extension (ios/project.yml, target HEXKeyboard).
KEYBOARD_PATHS = ("ios/HEXKeyboard/", "ios/HEXShared/")
CADENCE_HOURS = 44  # every other day, from a daily firing; a few hours' slack for when it ran
APPLE_NOTES_LIMIT = 4000
MAC = os.environ.get("GARI_MAC", "tejasdc@100.90.183.122")
MAC_KEY = os.environ.get("GARI_MAC_KEY", "/root/.ssh/mac_ed25519")
RECEIPT = f".local/state/testflight-release/{BUNDLE}.json"

RISKS = [
    # (what it means for the keyboard, path test, added-line pattern or None for any change)
    ("Entitlements changed: what the app or an extension may reach (keychain groups, App Group, push)",
     lambda p: p.endswith(".entitlements"), None),
    ("Project settings touching access: keychain, App Group, open access, entitlements, packages",
     lambda p: p == "ios/project.yml",
     r"keychain|application-groups|RequestsOpenAccess|entitlements|packages:|url:|NSAppTransport|aps-environment"),
    ("Info.plist or privacy manifest changed", lambda p: p.endswith(("Info.plist", ".xcprivacy")), None),
    ("Third-party packages changed", lambda p: p.endswith("Package.resolved"), None),
    ("Network code in the keyboard (it may reach only thnkr.ing's vocabulary endpoint)",
     lambda p: p.startswith(KEYBOARD_PATHS),
     r"URLSession|URLRequest|NWConnection|NWPathMonitor|WKWebView|SFSafari|CFStream|Socket|https?://"),
    ("Pairing keys named in keyboard code (the keyboard must never hold the codekeys group)",
     lambda p: p.startswith(KEYBOARD_PATHS), r"codekeys"),
    ("Logging added (must never log typed text, dictated text or codes)",
     lambda p: p.startswith("ios/") and p.endswith(".swift"),
     r"\bprint\(|NSLog\(|os_log\(|Logger\(|\.(log|debug|info|notice|error|fault)\(\"?"),
    ("Clipboard writes added", lambda p: p.startswith("ios/") and p.endswith(".swift"),
     r"UIPasteboard\.general\.(set|string\s*=|items\s*=|addItems)"),
    ("Dictation records or their upload changed (what leaves the phone)",
     lambda p: re.search(r"DictationRecord|DictationUpload", p) is not None, None),
    ("Verification codes changed", lambda p: re.search(r"JotCode|JotPush|HEXNotifications/", p) is not None, None),
    ("Hex upstream merged: new Hex code to read as a whole", lambda p: p == "ios/HEX_BASE", None),
    ("His personal files changed (they must never reach the public build)",
     lambda p: p.startswith("ios/personal/"), None),
    ("Release or signing scripts changed", lambda p: p in (
        "scripts/testflight.sh", "scripts/mac-build.sh", "scripts/personal-build.sh",
        "scripts/testflight-public.py", "scripts/testflight-verify-ipa.py", "scripts/release-review.py",
        "build.sh"), None),
]


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], check=True, capture_output=True, text=True).stdout.strip()


def fingerprint(revision):
    """One hash of every released file at that revision; review records do not change it."""
    listing = git("ls-tree", "-r", revision, "--", *RELEASED_PATHS)
    return hashlib.sha256(listing.encode()).hexdigest()


def scan(base, head):
    found = []
    diff = git("diff", "--unified=0", "--no-color", f"{base}..{head}", "--", *RELEASED_PATHS)
    files = {}
    path = None
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
            if path:
                files.setdefault(path, [])
        elif line.startswith("--- a/") and path is None:
            pass
        elif path and line.startswith("+") and not line.startswith("+++"):
            files[path].append(line[1:])
    deleted = git("diff", "--name-only", "--diff-filter=D", f"{base}..{head}", "--", *RELEASED_PATHS).splitlines()
    for name in deleted:
        files.setdefault(name, [])
    for meaning, applies, pattern in RISKS:
        hits = []
        for name, added in sorted(files.items()):
            if not applies(name):
                continue
            if pattern is None:
                hits.append({"file": name})
                continue
            for text in added:
                if re.search(pattern, text):
                    hits.append({"file": name, "line": text.strip()[:200]})
        if hits:
            found.append({"risk": meaning, "where": hits[:40], "count": len(hits)})
    return found


def update_notes(base, head):
    notes = []
    for commit in git("rev-list", "--reverse", "--no-merges", f"{base}..{head}", "--", *RELEASED_PATHS).splitlines():
        message = git("show", "-s", "--format=%B", commit)
        lines = re.findall(r"^Update-note:[ \t]*(\S[^\r\n]*)", message, re.MULTILINE)
        note_file = REPO / "docs" / "release-notes" / f"{commit[:9]}.txt"
        if not lines and note_file.exists():
            lines = [note_file.read_text().strip()]
        notes.append({"commit": commit[:9], "subject": git("show", "-s", "--format=%s", commit),
                      "update_notes": [l for l in lines if not l.lower().startswith("none:")]})
    return notes


def read_mac_receipt():
    result = subprocess.run(
        ["ssh", "-i", MAC_KEY, "-o", "IdentitiesOnly=yes", "-o", "ConnectTimeout=15", "-o", "BatchMode=yes",
         MAC, f"cat ~/{RECEIPT}"], capture_output=True, text=True)
    if result.returncode != 0:
        return None
    return json.loads(result.stdout)


def local_receipt():
    state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    path = state / "testflight-release" / f"{BUNDLE}.json"
    return json.loads(path.read_text()) if path.exists() else None


def hours_since(iso):
    return (dt.datetime.now(dt.timezone.utc) - dt.datetime.fromisoformat(iso)).total_seconds() / 3600


def records():
    for path in sorted(RECORDS.glob("*.json")):
        yield path, json.loads(path.read_text())


def cmd_status(args):
    git("fetch", "-q", "origin", BRANCH)
    head = git("rev-parse", f"origin/{BRANCH}")
    receipt = read_mac_receipt()
    if receipt is None:
        print(json.dumps({"due": False, "reason": "The Mac did not answer (asleep or offline); try at the next firing."}))
        return 12
    base = receipt["revision"]
    waiting = update_notes(base, head)
    hours = hours_since(receipt["uploadedDate"])
    state = {
        "base": base, "head": head, "last_build": receipt["build"], "last_upload": receipt["uploadedDate"],
        "hours_since_last_upload": round(hours, 1), "changes": waiting, "scan": scan(base, head) if waiting else [],
    }
    if not waiting:
        state.update(due=False, reason="Nothing released has changed since the last build.")
        code = 10
    elif hours < CADENCE_HOURS and not args.now:
        state.update(due=False, reason=f"Last build went out {hours:.0f} h ago; releases go every other day.")
        code = 11
    else:
        state.update(due=True, reason=f"{len(waiting)} change(s) since build {receipt['build']}.")
        code = 0
    print(json.dumps(state, indent=2, ensure_ascii=False))
    return code


def cmd_scan(args):
    print(json.dumps(scan(args.base, args.head), indent=2, ensure_ascii=False))
    return 0


def cmd_record(args):
    head = git("rev-parse", "--verify", f"{args.head}^{{commit}}")
    base = git("rev-parse", "--verify", f"{args.base}^{{commit}}")
    git("merge-base", "--is-ancestor", base, head)
    changelog = Path(args.changelog_file).read_text().strip()
    findings = Path(args.findings_file).read_text().strip()
    if not any(c.isalnum() for c in changelog):
        raise SystemExit("Write the changelog: what changed for him, in plain words.")
    if len(changelog) > APPLE_NOTES_LIMIT:
        raise SystemExit(f"The changelog is {len(changelog)} characters; TestFlight takes {APPLE_NOTES_LIMIT}.")
    risks = scan(base, head)
    if risks and len(findings) < 40:
        raise SystemExit("The scan found risks; the findings must say what each one does and why it is safe or not.")
    flags = list(args.flag or [])
    if args.out_of_cycle:
        flags.append(f"Released out of cycle: {args.out_of_cycle}")
    record = {
        "fingerprint": fingerprint(head), "base": base, "head": head,
        "reviewed_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "reviewer": args.reviewer, "verdict": args.verdict, "out_of_cycle": args.out_of_cycle,
        "changelog": changelog, "findings": findings, "flags": flags, "scan": risks,
    }
    RECORDS.mkdir(parents=True, exist_ok=True)
    path = RECORDS / f"{record['reviewed_at'][:10]}-{head[:12]}.json"
    path.write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n")
    print(path.relative_to(REPO))
    return 0


def cmd_check(args):
    head = git("rev-parse", "HEAD")
    mine = fingerprint(head)
    passing = [(p, r) for p, r in records() if r["fingerprint"] == mine and r["verdict"] == "pass"]
    if not passing:
        print("No passing security review covers this exact code. Gari releases go out through the "
              "every-other-day review (docs/release-review.md); push your change with its Update-note "
              "and it ships at the next review.", file=sys.stderr)
        return 1
    path, record = passing[-1]
    receipt = local_receipt()
    if receipt:
        if record["base"] != receipt["revision"]:
            print(f"{path.name} reviewed changes since {record['base'][:9]}, but the last upload was "
                  f"{receipt['revision'][:9]}. Review again from the last upload.", file=sys.stderr)
            return 1
        hours = hours_since(receipt["uploadedDate"])
        if hours < CADENCE_HOURS and not record.get("out_of_cycle"):
            print(f"The last build went out {hours:.0f} h ago; releases go every other day. An urgent fix "
                  "needs a review recorded with --out-of-cycle, which tells Tejas.", file=sys.stderr)
            return 1
    if args.notes_out:
        Path(args.notes_out).write_text(record["changelog"] + "\n")
    print(f"security review: {path.name} passed ({record['reviewer']})")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    status = commands.add_parser("status")
    status.add_argument("--now", action="store_true", help="Ignore the cadence (an out-of-cycle review).")
    scan_parser = commands.add_parser("scan")
    scan_parser.add_argument("base")
    scan_parser.add_argument("head")
    record = commands.add_parser("record")
    record.add_argument("--base", required=True, help="Revision of the last upload (status prints it).")
    record.add_argument("--head", required=True, help="The reviewed commit.")
    record.add_argument("--verdict", required=True, choices=["pass", "hold"])
    record.add_argument("--changelog-file", required=True)
    record.add_argument("--findings-file", required=True)
    record.add_argument("--reviewer", required=True, help="Model and session address of the reviewer.")
    record.add_argument("--flag", action="append", help="Something Tejas should hear about.")
    record.add_argument("--out-of-cycle", help="Why this cannot wait for the next review.")
    check = commands.add_parser("check")
    check.add_argument("--notes-out")
    args = parser.parse_args()
    return {"status": cmd_status, "scan": cmd_scan, "record": cmd_record, "check": cmd_check}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
