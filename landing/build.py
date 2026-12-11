#!/usr/bin/env python3
"""Render the public landing page and record its public files for ship-to-site."""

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


page = Template((source / "index.template.html").read_text()).substitute(
    {
        **{key: html.escape(value) for key, value in brand.items()},
        "beta_hero": beta("beta-status-hero"),
        "beta_close": beta("beta-status-close"),
    }
)

files = ["index.html", "landing/style.css"]
assets = {
    brand["icon"], brand["heroFilm"], brand["heroPoster"], brand["shareImage"], brand["stylesShot"],
    "kannada.woff2", "OFL.txt",
}
for name in sorted(assets):
    if Path(name).name != name or not (source / "assets" / name).is_file():
        raise SystemExit(f"Missing landing page asset: {name}")
    files.append(f"landing/assets/{name}")

descriptor_path = output / ".publish.json"
descriptor = json.loads(descriptor_path.read_text())
descriptor["files"] = files
descriptor_path.write_text(json.dumps(descriptor, ensure_ascii=False, indent=2) + "\n")
(output / "index.html").write_text(page)
