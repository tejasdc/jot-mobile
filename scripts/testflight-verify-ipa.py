"""Check the distribution and owner-only resources of an exported Jot IPA."""

import json
import sys
import zipfile
from pathlib import Path

manifest_path, ipa_path, public = sys.argv[1:]
manifest = json.loads(Path(manifest_path).read_text())
if manifest["group"] != (None if public else "internal"):
    sys.exit("The prepared release has the wrong distribution group.")

app = "Payload/Jot.app"
keyboard = f"{app}/PlugIns/HEXKeyboard.appex"
required = {f"{app}/jot-dictation.token", f"{keyboard}/jot-vocabulary.token"}
required.update(
    f"{bundle}/my-style-{kind}.txt"
    for bundle in (app, keyboard)
    for kind in ("guide", "samples")
)
with zipfile.ZipFile(ipa_path) as archive:
    resources = {
        item.filename for item in archive.infolist()
        if Path(item.filename).name.lower().endswith(".token")
        or Path(item.filename).name.lower().startswith("my-style-")
        or "personal" in Path(item.filename).parts
    }
    if public and resources:
        sys.exit("The public IPA contains an owner-only resource.")
    if not public and any(name not in resources or not archive.getinfo(name).file_size for name in required):
        sys.exit("The internal IPA is missing a credential, writing guide, or sample.")
print(f"IPA resources verified for {'public' if public else 'internal'} distribution.")
