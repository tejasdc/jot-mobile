#!/usr/bin/env python3
"""Rename Hex to Gari in ios/: the names people see and the identifiers Apple signs.

Run it again after merging a newer Hex release; it is idempotent. Internal names
(HEXMobile folders, HexTheme and other types) stay as Hex has them so that later
Hex fixes keep merging cleanly.

The product was called Jot until Dec 2026. Its identifiers (com.jot.mobile, the App
Group, the URL scheme, Jot.app, Jot* types) stay, so updates install over it and its data
survives; only the name people read changed.
"""
import argparse
import pathlib
import re
import sys

sys.dont_write_bytecode = True

from rebrand_hex_ledger import transform as apply_ledger
from rebrand_hex_project import transform as apply_project
from rebrand_hex_surfaces import transform as apply_surfaces

ROOT = pathlib.Path(__file__).resolve().parent.parent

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

# Gari keeps keyboard recordings and sends them to his server, so Hex's privacy lines would be untrue.
WORDING = [
    ("Audio never leaves it and is deleted once it's transcribed.",
     "Gari keeps your recent keyboard recordings, and a build set up with your own server sends them there."),
    ("音频绝不会离开这台 iPhone，转录完成后即被删除。",
     "Gari 会保留键盘最近的录音；连接了你自己服务器的版本还会把它们发送过去。"),
    (" Nothing you say is sent to a server.", ""),
    ("你说的任何内容都不会发送到服务器。", ""),
    ("Your voice never leaves this iPhone.", "Your voice is turned into text on this iPhone."),
    ("Everything stays on this iPhone", "Typing stays on this iPhone"),
]

PRODUCT = "Gari"
# Spelled with a middle dot where the name stands as a name, so it is read "guh-ri", not
# "Gary". Sentences, permission strings and paths keep the plain word.
SPELLED = "Ga\u00b7ri"
# The product name as a word: not HexTheme, hexwords or HexTypingLM.
WORD_START = r"(?:(?<![A-Za-z])|(?<=\\n))"
HEX_NAME = r"Hex(?![A-Za-z])"
# The product's former name, but not inside an identifier or path (com.jot.mobile.Jot, Jot.app).
FORMER_NAME = r"(?<!\.)Jot(?![A-Za-z/]|\.app)"
NAME = re.compile(rf"{WORD_START}(?:{HEX_NAME}|{FORMER_NAME})")
FORMER = re.compile(WORD_START + FORMER_NAME)

# Hex keeps its own name here: the licence notices credit it, and the keyboard's
# capture page stays exactly as App Review approved it.
KEEP_NAME = {"AcknowledgementsView.swift", "KeyboardWebCapture.swift",
             # "Hex" there is the word being spelled, not the app.
             "CustomVocabularyTests.swift"}

# Where Hex's files show the name as a name: file -> the exact text around it.
WORDMARKS = {
    "HEXMobile/ContentView.swift": ('.navigationTitle("{}")',),
    "HEXWidgets/HexDictationControl.swift": ('Text("{}")',),
    "HEXMobile/Info.plist": ("<key>CFBundleDisplayName</key>\n\t<string>{}</string>",),
    "HEXWidgets/Info.plist": ("<key>CFBundleDisplayName</key>\n\t<string>{}</string>",),
}

# The bundle's short name, which iOS shows in its own dialogs ("Ga·ri" Wants to Use "thnkr.ing"
# to Sign In); Hex leaves it as the product name, which for us is Jot.app (Dec 11 walkthrough).
SHORT_NAMES = {
    "HEXMobile/Info.plist": ("<key>CFBundleName</key>\n\t<string>$(PRODUCT_NAME)</string>",
                             "<key>CFBundleName</key>\n\t<string>{}</string>"),
}

CODE_FOLDERS = ["HEXMobile", "HEXShared", "HEXKeyboard", "HEXWidgets", "HEXActivity", "HEXMobileTests"]
SUFFIXES = {".swift", ".xcstrings", ".strings", ".plist", ".entitlements"}


def rebrand(path):
    text = original = path.read_text(encoding="utf-8")
    for old, new in IDENTIFIERS + WORDING:
        text = text.replace(old, new)
    if path.suffix in {".swift", ".xcstrings", ".strings", ".plist"}:
        name = FORMER if path.name in KEEP_NAME else NAME
        lines = text.split("\n")
        for index, line in enumerate(lines):
            # Comments are left alone so upstream changes to them don't conflict.
            if path.suffix == ".swift" and line.lstrip().startswith("//"):
                continue
            lines[index] = name.sub(PRODUCT, line)
        text = "\n".join(lines)
    if text != original:
        path.write_text(text, encoding="utf-8")
        return True
    return False


def spell_wordmarks(ios):
    for name, anchors in WORDMARKS.items():
        path = ios / name
        text = original = path.read_text(encoding="utf-8")
        for anchor in anchors:
            text = text.replace(anchor.format(PRODUCT), anchor.format(SPELLED))
            if anchor.format(SPELLED) not in text:
                raise ValueError(f"{name}: wordmark {anchor.format(PRODUCT)} not found")
        if text != original:
            path.write_text(text, encoding="utf-8")
    # XcodeGen rewrites Info.plist from project.yml on every build, putting the short name back
    # to $(PRODUCT_NAME) (Jot) unless project.yml names it too (Dec 13 release refusal).
    project = ios / "project.yml"
    text = project.read_text(encoding="utf-8")
    anchor = "      path: HEXMobile/Info.plist\n      properties:\n"
    short = f"        CFBundleName: {SPELLED}\n"
    if anchor + short not in text:
        if anchor not in text:
            raise ValueError("project.yml: HEXMobile info properties not found")
        project.write_text(text.replace(anchor, anchor + short), encoding="utf-8")
    for name, (hex_text, ours) in SHORT_NAMES.items():
        path = ios / name
        text = path.read_text(encoding="utf-8")
        if hex_text in text:
            path.write_text(text.replace(hex_text, ours.format(SPELLED)), encoding="utf-8")
        elif ours.format(SPELLED) not in text:
            raise ValueError(f"{name}: short name {hex_text!r} not found")


def main(ios):
    files = [ios / "project.yml"]
    for folder in CODE_FOLDERS:
        files += [p for p in (ios / folder).rglob("*") if p.suffix in SUFFIXES]
    changed = 0
    for path in files:
        if "Jot" in path.relative_to(ios).parts[:-1] or path.name == "KeyboardWebCapture.swift":
            continue
        if path.name == "project.yml":
            text = original = path.read_text(encoding="utf-8")
            for old, new in IDENTIFIERS + WORDING:
                text = text.replace(old, new)
            if text != original:
                path.write_text(text, encoding="utf-8")
                changed += 1
        else:
            changed += rebrand(path)
    spell_wordmarks(ios)
    apply_ledger(ios)
    apply_surfaces(ios)
    apply_project(ios)
    print(f"rebranded {changed} files", file=sys.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios", type=pathlib.Path, default=ROOT / "ios")
    try:
        main(parser.parse_args().ios.resolve())
    except (OSError, ValueError) as error:
        sys.exit(f"Hex rebrand: {error}")
