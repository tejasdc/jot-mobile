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
testflight_status = brand.pop("testFlightStatus")
if testflight is not None and not re.fullmatch(
    r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", testflight
):
    raise SystemExit("Use the public Apple TestFlight join URL.")


def beta(status_id: str) -> str:
    """The TestFlight button and its notice; the page shows it in the hero and the close."""
    if testflight is None:
        return (
            f'<button class="button" disabled aria-describedby="{status_id}">Get it on TestFlight</button>'
            f'<p class="beta-status" id="{status_id}">Free public beta for iOS 18 or later, coming soon.</p>'
        )
    if not testflight_status:
        return (
            f'<a class="button" href="{testflight}" aria-describedby="{status_id}">Get it on TestFlight</a>'
            f'<p class="beta-status" id="{status_id}">Free on iOS 18 or later while it is in beta.</p>'
        )
    return (
        f'<a class="button" href="{testflight}" aria-describedby="{status_id}">Get it on TestFlight</a>'
        f'<p class="beta-status" id="{status_id}">Free on iOS 18 or later. {html.escape(testflight_status)}</p>'
    )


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
