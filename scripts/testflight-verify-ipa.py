"""Check the distribution and owner-only resources of an exported Jot IPA."""

import json
import plistlib
import sys
import zipfile
from pathlib import Path

app = "Payload/Jot.app"
keyboard = f"{app}/PlugIns/HEXKeyboard.appex"
required = {f"{app}/jot-dictation.token", f"{keyboard}/jot-vocabulary.token"}
required.update(
    f"{bundle}/my-style-{kind}.txt"
    for bundle in (app, keyboard)
    for kind in ("guide", "samples")
)

def inspect(manifest_path, ipa_path, public, private_release=""):
    manifest_path = Path(manifest_path)
    manifest = json.loads(manifest_path.read_text())
    if manifest["group"] != (None if public else "internal"):
        sys.exit("The prepared release has the wrong distribution group.")
    options = plistlib.loads((manifest_path.parent.parent / "ExportOptions.plist").read_bytes())
    if options.get("testFlightInternalTestingOnly") is not (not public):
        sys.exit("The export does not have the expected TestFlight distribution restriction.")
    with zipfile.ZipFile(ipa_path) as archive:
        info = plistlib.loads(archive.read(f"{app}/Info.plist"))
        if (info["CFBundleIdentifier"], info["CFBundleVersion"]) != (manifest["bundle"], manifest["build"]):
            sys.exit("The IPA does not belong to the prepared release.")
        resources = {
            item.filename for item in archive.infolist()
            if Path(item.filename).name.lower().endswith(".token")
            or Path(item.filename).name.lower().startswith("my-style-")
            or "personal" in (part.lower() for part in Path(item.filename).parts)
        }
        if public and resources:
            sys.exit("The public IPA contains an owner-only resource.")
        if not public and any(name not in resources or not archive.getinfo(name).file_size for name in required):
            sys.exit("The internal IPA is missing a credential, writing guide, or sample.")
        if public and private_release:
            private_dir = Path(private_release)
            private_manifests = list((private_dir / "testflight").glob("*.json"))
            private_ipas = list((private_dir / "export").glob("*.ipa"))
            if len(private_manifests) != 1 or len(private_ipas) != 1:
                sys.exit("Supply one prepared private IPA and its manifest.")
            private = inspect(private_manifests[0], private_ipas[0], False)
            if private["revision"] != manifest["revision"] or int(private["build"]) <= int(manifest["build"]):
                sys.exit("The paired private build needs the same revision and a higher build number.")
            with zipfile.ZipFile(private_ipas[0]) as private_archive:
                private_bytes = {private_archive.read(name) for name in required}
            private_bytes |= {value.strip() for value in private_bytes if value.strip()}
            for entry in archive.infolist():
                if entry.is_dir():
                    continue
                content = archive.read(entry)
                if any(value in content for value in private_bytes):
                    sys.exit("The public IPA contains bytes from an owner-only resource.")
    print(f"IPA resources verified for {'public' if public else 'internal'} distribution.")
    return manifest


if __name__ == "__main__":
    manifest, ipa, public, private_release = sys.argv[1:]
    inspect(manifest, ipa, bool(public), private_release)
