#!/usr/bin/env python3
"""Render the public landing page and record its public files for ship-to-site."""

import hashlib
import html
import json
from pathlib import Path
import re
from string import Template
import sys

source = Path(__file__).resolve().parent
output = source.parent
brand = json.loads((source / "brand.json").read_text())

testflight = brand.pop("testFlight")
testflight_open = brand.pop("testFlightOpen")
testflight_status = brand.pop("testFlightStatus")
if not re.fullmatch(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", testflight):
    raise SystemExit("Use the public Apple TestFlight join URL.")
if not isinstance(testflight_open, bool):
    raise SystemExit("testFlightOpen must be true or false: is Apple accepting new testers on the public link?")
if not testflight_open and not testflight_status:
    raise SystemExit("While the beta is closed, testFlightStatus must say so.")


def beta(status_id: str) -> str:
    """The TestFlight action and its notice, shown in the hero and the close.

    The button is a link only while Apple is accepting testers on the public invite
    (`testFlightOpen`); the returning-visitor check compares that with Apple's own page.
    """
    status = html.escape(testflight_status or "Public beta on TestFlight. Open source under MIT.")
    if testflight_open:
        action = f'<a class="button" href="{testflight}" data-testflight="open" aria-describedby="{status_id}">Get it on TestFlight</a>'
    else:
        action = f'<button class="button" type="button" disabled data-testflight="closed" data-invite="{testflight}" aria-describedby="{status_id}">Get it on TestFlight</button>'
    return action, f'<p class="beta-status" id="{status_id}">{status}</p>'


# Every file the page loads is published under a name that carries a hash of its contents.
# The HTML is the only file a browser asks about again, so new HTML can never be paired with an
# older stylesheet, picture or video that the browser or Cloudflare still holds.
built = source / "built"
built.mkdir(exist_ok=True)
# Earlier publishes stay published. A tab opened before a deploy still asks for the files its
# HTML named, so `published.json` remembers the last few publishes and their files are kept.
KEPT_PUBLISHES = 6
history_path = source / "published.json"
history = json.loads(history_path.read_text()) if history_path.exists() else []


def publish(name: str, data: bytes) -> str:
    """Write `data` into built/ under a content-hashed name and return its path from the site root."""
    path = Path(name)
    hashed = f"{path.stem}.{hashlib.sha256(data).hexdigest()[:12]}{path.suffix}"
    (built / hashed).write_bytes(data)
    return f"landing/built/{hashed}"


def asset(name: str) -> str:
    file = source / "assets" / name
    if Path(name).name != name or not file.is_file():
        raise SystemExit(f"Missing landing page asset: {name}")
    return publish(name, file.read_bytes())


ASSET_KEYS = ("icon", "heroFilm", "heroPoster", "shareImage", "stylesShot")
paths = {key: asset(brand[key]) for key in ASSET_KEYS}

css = (source / "style.css").read_text()
for reference in sorted(set(re.findall(r'url\("assets/([^"]+)"\)', css))):
    css = css.replace(f'url("assets/{reference}")', f'url("{Path(asset(reference)).name}")')
if "url(\"assets/" in css or re.search(r"url\((?!\")", css):
    raise SystemExit("style.css: write every url() as url(\"assets/<file>\") so the build can fingerprint it.")
paths["stylesheet"] = publish("style.css", css.encode())
paths["kannadaFont"] = asset("kannada.woff2")
licence = publish("OFL.txt", (source / "assets" / "OFL.txt").read_bytes())

page = Template((source / "index.template.html").read_text()).substitute(
    {
        **{key: html.escape(value) for key, value in brand.items() if key not in ASSET_KEYS},
        **paths,
        "beta_button": beta("beta-status-hero")[0],
        "beta_status": beta("beta-status-hero")[1],
        # The close repeats the button and points at the same note, which the page states once.
        "beta_close_button": beta("beta-status-hero")[0],
    }
)

# Refuse a page that loads anything of its own under a name without a hash.
fingerprinted = re.compile(r"^landing/built/[^/]+\.[0-9a-f]{12}\.[a-z0-9]+$")
local = [
    ref
    for ref in re.findall(r'(?:src|href|poster)="([^"#][^"]*)"', page)
    if not re.match(r"[a-z]+:", ref)
]
unhashed = [ref for ref in local if not fingerprinted.match(ref)]
if unhashed:
    raise SystemExit(f"These files are loaded without a content hash: {', '.join(unhashed)}")

# docs/FEATURES.md ranks what Gari does. Every feature ranked 1 or 2 there must be on the page,
# found by the words in its "Page text" column, so a top feature cannot silently drop off.
features = (output / "docs" / "FEATURES.md").read_text()
seen = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", page))).lower()
missing_features = []
for row in features.splitlines():
    cells = [cell.strip() for cell in row.strip().strip("|").split("|")]
    if len(cells) == 6 and cells[0] in ("1", "2"):
        if not cells[5]:
            raise SystemExit(f"docs/FEATURES.md: the rank {cells[0]} feature “{cells[1]}” has no page text to look for.")
        # The page text may name the spoken command word; it follows brand.json.
        cells[5] = cells[5].replace("hashtag", brand["commandWord"])
        if cells[5].lower() not in seen:
            missing_features.append(f"{cells[1]} (looked for “{cells[5]}”)")
if missing_features:
    raise SystemExit("The page is missing top features from docs/FEATURES.md: " + "; ".join(missing_features))

# Cloudflare Pages reads this: the page is checked with the server on every visit, and the
# hashed files, whose names change whenever their contents do, are kept for a year.
headers = """/
  Cache-Control: no-cache
/index.html
  Cache-Control: no-cache
/landing/built/*
  Cache-Control: public, max-age=31536000, immutable
"""
(output / "_headers").write_text(headers)

# A missing file must answer "not found", never the page itself dressed up as a stylesheet.
(output / "404.html").write_text(
    '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
    f'<title>Not found</title><body style="margin:0;padding:48px 24px;background:{brand["paper"]};color:{brand["ink"]};font:17px/1.6 system-ui,sans-serif">'
    f'<p>That address is not part of this site. <a href="/" style="color:inherit">Go to {html.escape(brand["name"])}</a>.</p></body></html>\n'
)

current = sorted({*paths.values(), licence})
# Only a real publish is remembered: run `landing/build.py --record-publish` after the deploy.
if "--record-publish" in sys.argv and (not history or history[0] != current):
    history.insert(0, current)
history = history[:KEPT_PUBLISHES]
kept = sorted({*current, *(path for publish_files in history for path in publish_files)})
missing = [path for path in kept if not (output / path).is_file()]
if missing:
    raise SystemExit(f"published.json names files that are gone; restore them from git: {', '.join(missing)}")
for file in built.iterdir():
    if f"landing/built/{file.name}" not in kept:
        file.unlink()
history_path.write_text(json.dumps(history, indent=2) + "\n")

files = ["index.html", "404.html", "_headers", *kept]

descriptor_path = output / ".publish.json"
descriptor = json.loads(descriptor_path.read_text())
descriptor["files"] = files
descriptor_path.write_text(json.dumps(descriptor, ensure_ascii=False, indent=2) + "\n")
(output / "index.html").write_text(page)
