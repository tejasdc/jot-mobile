#!/usr/bin/env python3
"""Check or register Gari's text AutoFill signing capability using the release API key."""

import argparse
from pathlib import Path
import plistlib
import runpy
import sys

APP = "com.jot.mobile.Jot"
PROVIDER = f"{APP}.AutoFill"
CAPABILITY = "AUTOFILL_CREDENTIAL_PROVIDER"


def require_entitlements():
    ios = Path(__file__).resolve().parents[1] / "ios"
    everyday = f"$(AppIdentifierPrefix){APP}.autofill.everyday"
    sensitive = f"$(AppIdentifierPrefix){APP}.autofill.sensitive"
    for target in ("HEXMobile", "HEXKeyboard", "HEXAutoFill"):
        with (ios / target / f"{target}.entitlements").open("rb") as source:
            entitlements = plistlib.load(source)
        groups = entitlements.get("keychain-access-groups", [])
        is_provider_host = target != "HEXKeyboard"
        has_capability = entitlements.get("com.apple.developer.authentication-services.autofill-credential-provider", False)
        if everyday not in groups or (sensitive in groups) != is_provider_host or has_capability != is_provider_host:
            raise ValueError(f"{target} has unexpected AutoFill Keychain groups or provider capability.")
    print("AutoFill Keychain entitlement boundary verified for app, keyboard and provider")


def bundle_id(apple, identifier, register):
    bundles = apple.request("GET", "/v1/bundleIds", params={"filter[identifier]": identifier})["data"]
    match = next((item for item in bundles if item["attributes"]["identifier"] == identifier), None)
    if match:
        return match["id"]
    if not register or identifier != PROVIDER:
        raise ValueError(f"Missing App ID: {identifier}. Register Gari AutoFill per docs/testflight.md.")
    created = apple.request("POST", "/v1/bundleIds", data={"data": {
        "type": "bundleIds",
        "attributes": {"identifier": identifier, "name": "Gari AutoFill", "platform": "IOS"},
    }})["data"]
    print(f"Registered App ID {identifier}")
    return created["id"]


def require_capability(apple, identifier, register):
    bundle = bundle_id(apple, identifier, register)
    path = f"/v1/bundleIds/{bundle}/bundleIdCapabilities"
    capabilities = apple.request("GET", path)["data"]
    if not any(item["attributes"]["capabilityType"] == CAPABILITY for item in capabilities):
        if not register:
            raise ValueError(f"Enable the AutoFill Credential Provider capability for {identifier}.")
        apple.request("POST", "/v1/bundleIdCapabilities", data={"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": CAPABILITY},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle}}},
        }})
        print(f"Enabled AutoFill Credential Provider for {identifier}")
        capabilities = apple.request("GET", path)["data"]
        if not any(item["attributes"]["capabilityType"] == CAPABILITY for item in capabilities):
            raise ValueError(f"App Store Connect did not confirm AutoFill for {identifier}.")
    print(f"AutoFill Credential Provider verified for {identifier}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--register", action="store_true", help="Create the provider App ID and enable AutoFill.")
    mode.add_argument("--entitlements-only", action="store_true", help="Verify checked-in entitlements without contacting Apple.")
    args = parser.parse_args()
    require_entitlements()
    if args.entitlements_only:
        return
    apple = runpy.run_path(Path(__file__).with_name("testflight-public.py"))["apple"]()
    for identifier in (PROVIDER, APP):
        require_capability(apple, identifier, args.register)


if __name__ == "__main__":
    try:
        main()
    except ValueError as exc:
        sys.exit(str(exc))
