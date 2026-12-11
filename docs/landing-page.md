# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The page has four screens: what Gari is, dictation, writing styles, and the beta with the name's meaning. Its words live in `landing/index.template.html`; every feature it names must exist in the app (the current iPhone app is the `jot-on-hex` branch). The two feature pictures are iPhone Simulator captures with sample text, shown from the text box down; swap `dictationShot` and `stylesShot` and their descriptions in the same brand settings. The page carries no animation clips and no hand-built footer: the publisher adds the “made by tejas.nyc” line.

- Run `python3 landing/build.py` from the checkout to render the tracked HTML and refresh the publisher’s public file list. Preview from the repository root with `python3 -m http.server --bind 127.0.0.1 8080`.
- Commit and push the source and generated files together, then fast-forward the canonical Jot checkout on remote-box.
- Gari follows the personal site’s [subdomain runbook](https://github.com/tejasdc/chann.app/blob/main/docs/runbooks/publish-subdomain.md). The project is `gari` on Cloudflare Pages. The personal site lists Jot once and redirects `tejas.nyc/jot/` to `gari.tejas.nyc`.

To assemble the sovereign tenant, use the personal site’s composer and beacon injection with Jot’s descriptor:

```bash
stage=$(mktemp -d)
site=~/workspace/chann-app
jot=~/workspace/jot-mobile
mkdir "$stage/scripts"
cp "$site/scripts/site-chrome.html" "$stage/scripts/"
jq "{artifacts: [(. + {state: \"live\", source: \"~/workspace/jot-mobile\"})]}" "$jot/.publish.json" > "$stage/scripts/artifacts-registry.json"
(cd "$stage" && node "$site/scripts/compose-projects.mjs" && node "$site/scripts/inject-beacon.mjs")
wrangler pages deploy "$stage/dist/jot" --project-name gari --branch main
```

- Set the public Apple join URL in `testFlight` to render a direct link. While Apple’s review is pending, keep the visible notice in `testFlightStatus`. Clear that notice after verifying Apple is accepting new testers. With no URL, the page renders a disabled button and a coming-soon message.
