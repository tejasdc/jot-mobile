#!/usr/bin/env python3
"""Render the public landing page and copy its explicitly selected assets."""

import html
import json
from pathlib import Path
import re
import shutil
from string import Template
import sys

source = Path(__file__).resolve().parent
output = Path(sys.argv[1]).resolve()
brand = json.loads((source / "brand.json").read_text())

testflight = brand.pop("testFlight")
testflight_status = brand.pop("testFlightStatus")
screenshots = brand.pop("screenshots")
if testflight is None:
    beta = (
        '<button class="beta-button" disabled aria-describedby="beta-status">'
        'Get it on TestFlight</button> <span class="beta-status" id="beta-status">'
        'Public beta coming soon</span>'
    )
else:
    if not re.fullmatch(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", testflight):
        raise SystemExit("Use the public Apple TestFlight join URL.")
    description = ' aria-describedby="beta-status"' if testflight_status else ""
    beta = f'<a class="beta-button" href="{testflight}"{description}>Get it on TestFlight</a>'
    if testflight_status:
        beta += f' <span class="beta-status" id="beta-status">{html.escape(testflight_status)}</span>'

keyboard_previews = "\n".join(
    f'<img src="assets/{html.escape(shot["file"])}" alt="{html.escape(shot["alt"])}" loading="lazy">'
    for shot in screenshots
)
page = Template((source / "index.template.html").read_text()).substitute(
    {
        **{key: html.escape(value) for key, value in brand.items()},
        "beta": beta,
        "keyboard_previews": keyboard_previews,
    }
)

files = {"style.css"}
assets = {brand["icon"], brand["hero"], "kannada.woff2", "OFL.txt"}
assets.update(shot["file"] for shot in screenshots)
for name in assets:
    if Path(name).name != name or not (source / "assets" / name).is_file():
        raise SystemExit(f"Missing landing page asset: {name}")
    files.add(f"assets/{name}")

output.mkdir(parents=True, exist_ok=True)
for name in sorted(files):
    destination = output / name
    destination.parent.mkdir(exist_ok=True)
    shutil.copyfile(source / name, destination)
(output / "index.html").write_text(page)
