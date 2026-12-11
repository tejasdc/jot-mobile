# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The page has four screens: what Gari is, dictation, writing styles, and the name with the beta. Its words live in `landing/index.template.html`; every feature it names must exist in the app (the current iPhone app is the `jot-on-hex` branch). The hero is the dictating loop (`heroFilm`, with `heroPoster` as its first frame and its still for Reduce Motion), copied from `docs/design/gari/gpt-6.2-astra/motion/` on the `worktree-gari-buildout-astra` branch; it plays silently with no controls, fades into the paper at its edges, and a click pauses it. `shareImage` is only the link-preview picture. The one feature picture, `stylesShot`, is an iPhone Simulator capture shown from the text box down. Keep it to that one animation and one picture, with no design or process explanations and no hand-built footer: the publisher adds the “made by tejas.nyc” line. The name section is one sentence on the word’s three meanings; it carries no poem, poet or other citation.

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

## When a release changes the page

Every app release decides whether it is important enough for this page, and the release script refuses to start until it says so (`JOT_LANDING_DECISION`; the steps are in `docs/testflight.md` on `jot-on-hex`, under "Landing page"). Small fixes never change the page. When a release is important enough, its releasing agent reads the page as it is, adds the feature where it fits in the page's own voice (a main feature may get its own section or tab: a short narrative and bullets), publishes through the route above, checks it live at desktop and phone width, and then releases with the commit that did it. There is no automatic rebuild from a features list: small changes would reach the page.
