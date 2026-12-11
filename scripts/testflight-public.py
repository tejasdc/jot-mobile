#!/usr/bin/env python3
"""Put an uploaded public build on Gari's public TestFlight link. Run on the Mac.

Safe to repeat: makes the external group and its link if missing, fills what Apple's Beta App
Review asks for, adds the audited build and submits it. Supply its prepared manifest,
exported IPA and paired private release directory;
with no build number it only reports the link and the review state.
"""

import importlib.machinery
import importlib.util
import pathlib
import runpy
import sys

APP = "6763163205"
GROUP = "public"
DESCRIPTION = (
    "Gari is a keyboard for your iPhone that turns what you say into text, in any app. Speech "
    "is recognised on the iPhone itself. Say “hashtag” and then a change, like “hashtag make "
    "it shorter”, and Gari rewrites what you just said before it reaches the text box. Hold the "
    "Gari key to pick a writing style, or to rewrite text you have selected."
)
REVIEW_NOTES = (
    "No account or sign-in. To try it: open Gari, follow the setup to add the Gari keyboard in "
    "Settings and allow Full Access (needed for the microphone and to share settings between "
    "the app and the keyboard), then in any text field switch to Gari and tap the Gari key to "
    "dictate. Hold the Gari key for styles and Rewrite."
)


def apple():
    path = pathlib.Path.home() / "workspace/command-line-tools/bin/testflight-release"
    loader = importlib.machinery.SourceFileLoader("testflight_release", str(path))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(module)
    return module.AppStore()


def data(store, path, **params):
    return store.request("GET", path, params=params or None)["data"]


def from_another_app(store, relationship, wanted):
    """A value the account already gave Apple for another of its apps, never an invented one."""
    for app in data(store, "/v1/apps", limit=50):
        if app["id"] == APP:
            continue
        found = data(store, f"/v1/apps/{app['id']}/{relationship}")
        for item in found if isinstance(found, list) else [found]:
            values = {key: (item or {}).get("attributes", {}).get(key) for key in wanted}
            if all(values.values()):
                return values
    sys.exit(f"error: no other app has {wanted} to reuse; set them in App Store Connect once")


def group(store):
    found = [g for g in data(store, f"/v1/apps/{APP}/betaGroups", limit=200)
             if g["attributes"]["name"] == GROUP and not g["attributes"]["isInternalGroup"]]
    if not found:
        return store.request("POST", "/v1/betaGroups", data={"data": {
            "type": "betaGroups",
            "attributes": {"name": GROUP, "publicLinkEnabled": True, "feedbackEnabled": True},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
        }})["data"]
    if not found[0]["attributes"].get("publicLinkEnabled"):
        return store.request("PATCH", f"/v1/betaGroups/{found[0]['id']}", data={"data": {
            "type": "betaGroups", "id": found[0]["id"], "attributes": {"publicLinkEnabled": True},
        }})["data"]
    return found[0]


def describe(store):
    localizations = data(store, f"/v1/apps/{APP}/betaAppLocalizations")
    current = next((l for l in localizations if l["attributes"]["locale"] == "en-US"), None)
    attributes = {"description": DESCRIPTION}
    if not (current and current["attributes"].get("feedbackEmail")):
        attributes.update(from_another_app(store, "betaAppLocalizations", ["feedbackEmail"]))
    if current:
        store.request("PATCH", f"/v1/betaAppLocalizations/{current['id']}", data={"data": {
            "type": "betaAppLocalizations", "id": current["id"], "attributes": attributes}})
    else:
        store.request("POST", "/v1/betaAppLocalizations", data={"data": {
            "type": "betaAppLocalizations", "attributes": {"locale": "en-US", **attributes},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})

    detail = data(store, f"/v1/apps/{APP}/betaAppReviewDetail")
    contact = ["contactFirstName", "contactLastName", "contactPhone", "contactEmail"]
    review = {"notes": REVIEW_NOTES, "demoAccountRequired": False}
    if not all(detail["attributes"].get(key) for key in contact):
        review.update(from_another_app(store, "betaAppReviewDetail", contact))
    store.request("PATCH", f"/v1/betaAppReviewDetails/{detail['id']}", data={"data": {
        "type": "betaAppReviewDetails", "id": detail["id"], "attributes": review}})


def submit(store, group_id, number):
    builds = data(store, "/v1/builds", **{"filter[app]": APP, "filter[version]": number})
    if len(builds) != 1:
        sys.exit(f"error: Apple lists {len(builds)} builds numbered {number}")
    build = builds[0]["id"]
    store.request("POST", f"/v1/betaGroups/{group_id}/relationships/builds",
                  data={"data": [{"type": "builds", "id": build}]})
    if not data(store, "/v1/betaAppReviewSubmissions", **{"filter[build]": build}):
        store.request("POST", "/v1/betaAppReviewSubmissions", data={"data": {
            "type": "betaAppReviewSubmissions",
            "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    submission = data(store, "/v1/betaAppReviewSubmissions", **{"filter[build]": build})
    print("BETA REVIEW:", submission[0]["attributes"]["betaReviewState"] if submission else "unknown")


def main():
    if len(sys.argv) not in (1, 4):
        sys.exit("Supply the public manifest, its IPA, and the paired private release directory.")
    manifest = None
    if len(sys.argv) == 4:
        if not sys.argv[3].strip():
            sys.exit("External assignment requires the paired private release directory.")
        inspect = runpy.run_path(str(pathlib.Path(__file__).with_name("testflight-verify-ipa.py")))["inspect"]
        manifest = inspect(sys.argv[1], sys.argv[2], True, sys.argv[3])
        if manifest.get("app") != APP:
            sys.exit("The public IPA was not uploaded for Gari.")
    store = apple()
    public = group(store)
    if manifest:
        describe(store)
        submit(store, public["id"], manifest["build"])
    print("PUBLIC LINK:", public["attributes"].get("publicLink"))


if __name__ == "__main__":
    main()
