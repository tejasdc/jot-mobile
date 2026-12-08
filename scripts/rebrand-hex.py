#!/usr/bin/env python3
"""Rename Hex to Jot in ios/: the names people see and the identifiers Apple signs.

Run it again after merging a newer Hex release; it is idempotent. Internal names
(HEXMobile folders, HexTheme and other types) stay as Hex has them so that later
Hex fixes keep merging cleanly.
"""
import pathlib
import re
import sys

ios = pathlib.Path(__file__).resolve().parent.parent / "ios"

# Order matters: the longer identifiers first.
IDENTIFIERS = [
    ("group.anomaly.hex.mobile", "group.com.jot.mobile.shared"),
    ("anomaly.hex.mobile.widgets", "com.jot.mobile.Jot.Widget"),
    ("anomaly.hex.mobile.keyboard", "com.jot.mobile.Jot.Keyboard"),
    ("anomaly.hex.mobile.tests", "com.jot.mobile.Jot.Tests"),
    ("anomaly.hex.mobile", "com.jot.mobile.Jot"),
    # The URL scheme, so Jot and Hex can be installed side by side.
    ("hex-dictation://", "jot-dictation://"),
    ('"hex-dictation"', '"jot-dictation"'),
    ("<string>hex-dictation</string>", "<string>jot-dictation</string>"),
    ("- hex-dictation\n", "- jot-dictation\n"),
]

# The product name as a word: not HexTheme, hexwords or HexTypingLM.
NAME = re.compile(r"(?:(?<![A-Za-z])|(?<=\\n))Hex(?![A-Za-z])")

# Hex keeps its own name here: the licence notices credit it, and the keyboard's
# capture page stays exactly as App Review approved it.
KEEP_NAME = {"AcknowledgementsView.swift", "KeyboardWebCapture.swift",
             # "Hex" there is the word being spelled, not the app.
             "CustomVocabularyTests.swift"}

CODE_FOLDERS = ["HEXMobile", "HEXShared", "HEXKeyboard", "HEXWidgets", "HEXActivity", "HEXMobileTests"]
SUFFIXES = {".swift", ".xcstrings", ".strings", ".plist", ".entitlements"}


def rebrand(path):
    text = original = path.read_text(encoding="utf-8")
    for old, new in IDENTIFIERS:
        text = text.replace(old, new)
    if path.suffix in {".swift", ".xcstrings", ".strings", ".plist"} and path.name not in KEEP_NAME:
        lines = text.split("\n")
        for index, line in enumerate(lines):
            # Comments are left alone so upstream changes to them don't conflict.
            if path.suffix == ".swift" and line.lstrip().startswith("//"):
                continue
            lines[index] = NAME.sub("Jot", line)
        text = "\n".join(lines)
    if text != original:
        path.write_text(text, encoding="utf-8")
        return True
    return False


def main():
    files = [ios / "project.yml"]
    for folder in CODE_FOLDERS:
        files += [p for p in (ios / folder).rglob("*") if p.suffix in SUFFIXES]
    changed = 0
    for path in files:
        if path.name == "project.yml":
            text = original = path.read_text(encoding="utf-8")
            for old, new in IDENTIFIERS:
                text = text.replace(old, new)
            if text != original:
                path.write_text(text, encoding="utf-8")
                changed += 1
        else:
            changed += rebrand(path)
    print(f"rebranded {changed} files", file=sys.stderr)


if __name__ == "__main__":
    main()
