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
if testflight is None:
    beta = (
        '<button class="beta-button" disabled aria-describedby="beta-status">'
        'Get it on TestFlight</button> <span class="beta-status" id="beta-status">'
        'Public beta coming soon</span>'
    )
else:
    if not re.fullmatch(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", testflight):
        raise SystemExit("Use the public Apple TestFlight join URL.")
    beta = f'<a class="beta-button" href="{testflight}">Get it on TestFlight</a>'

keys = "".join(
    '<div class="key-row">' + "".join(f"<span>{key}</span>" for key in row) + "</div>"
    for row in ("QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM")
)
keys += '<div class="key-row"><span class="space">space</span></div>'
page = Template((source / "index.template.html").read_text()).substitute(
    {**{key: html.escape(value) for key, value in brand.items()}, "beta": beta, "keys": keys}
)

files = {"style.css"}
for name in {brand["icon"], brand["hero"], "kannada.woff2", "OFL.txt"}:
    if Path(name).name != name or not (source / "assets" / name).is_file():
        raise SystemExit(f"Missing landing page asset: {name}")
    files.add(f"assets/{name}")

output.mkdir(parents=True, exist_ok=True)
for name in sorted(files):
    destination = output / name
    destination.parent.mkdir(exist_ok=True)
    shutil.copyfile(source / name, destination)
(output / "index.html").write_text(page)
