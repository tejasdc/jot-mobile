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
screenshots = brand.pop("screenshots")
motion = brand.pop("motion")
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
    f'<img src="landing/assets/{html.escape(shot["file"])}" alt="{html.escape(shot["alt"])}" loading="lazy">'
    for shot in screenshots
)
motion_previews = "\n".join(
    '<figure class="motion-preview">'
    f'<video controls playsinline preload="none" width="512" height="512" '
    f'aria-label="{html.escape(clip["label"])}" poster="landing/assets/{html.escape(clip["poster"])}" '
    f'src="landing/assets/{html.escape(clip["file"])}"></video>'
    f'<figcaption><strong>{html.escape(clip["label"])}</strong> {html.escape(clip["description"])}</figcaption>'
    '</figure>'
    for clip in motion
)
page = Template((source / "index.template.html").read_text()).substitute(
    {
        **{key: html.escape(value) for key, value in brand.items()},
        "beta": beta,
        "keyboard_previews": keyboard_previews,
        "motion_previews": motion_previews,
    }
)

files = ["index.html", "landing/style.css"]
assets = {brand["icon"], brand["hero"], brand["keyboardKey"], "kannada.woff2", "OFL.txt"}
assets.update(shot["file"] for shot in screenshots)
assets.update(clip[asset] for clip in motion for asset in ("file", "poster"))
for name in sorted(assets):
    if Path(name).name != name or not (source / "assets" / name).is_file():
        raise SystemExit(f"Missing landing page asset: {name}")
    files.append(f"landing/assets/{name}")

descriptor_path = output / ".publish.json"
descriptor = json.loads(descriptor_path.read_text())
descriptor["files"] = files
descriptor_path.write_text(json.dumps(descriptor, ensure_ascii=False, indent=2) + "\n")
(output / "index.html").write_text(page)
