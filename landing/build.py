#!/usr/bin/env python3
"""Render the public landing page and record its public files for ship-to-site."""

import hashlib
import html
import json
from pathlib import Path
import re
from string import Template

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
    status = html.escape(testflight_status or "Free while it is in beta.")
    if testflight_open:
        action = f'<a class="button" href="{testflight}" data-testflight="open" aria-describedby="{status_id}">Get it on TestFlight</a>'
    else:
        action = f'<button class="button" type="button" disabled data-testflight="closed" data-invite="{testflight}" aria-describedby="{status_id}">Get it on TestFlight</button>'
    return f'{action}<p class="beta-status" id="{status_id}">{status}</p>'


# Every file the page loads is published under a name that carries a hash of its contents.
# The HTML is the only file a browser asks about again, so new HTML can never be paired with an
# older stylesheet, picture or video that the browser or Cloudflare still holds.
built = source / "built"
built.mkdir(exist_ok=True)
for stale in built.iterdir():
    stale.unlink()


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
licence = publish("OFL.txt", (source / "assets" / "OFL.txt").read_bytes())

page = Template((source / "index.template.html").read_text()).substitute(
    {
        **{key: html.escape(value) for key, value in brand.items() if key not in ASSET_KEYS},
        **paths,
        "beta_hero": beta("beta-status-hero"),
        "beta_close": beta("beta-status-close"),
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

files = ["index.html", "_headers", *sorted({*paths.values(), licence, *(f"landing/built/{f.name}" for f in built.iterdir())})]

descriptor_path = output / ".publish.json"
descriptor = json.loads(descriptor_path.read_text())
descriptor["files"] = files
descriptor_path.write_text(json.dumps(descriptor, ensure_ascii=False, indent=2) + "\n")
(output / "index.html").write_text(page)
