# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The page has four screens: what Gari is, dictation, writing styles, and the name with the beta. Its words live in `landing/index.template.html`; every feature it names must exist in the app (the current iPhone app is the `jot-on-hex` branch). The wordmark is the Kannada ಗರಿ with the Latin `wordmark` and `pronunciation` beside it as the reading aid; page and share titles use `titleName`, and running sentences use `name`. The hero is the dictating loop (`heroFilm`, with `heroPoster` as its first frame and its still for Reduce Motion): the clip from `docs/design/gari/gpt-6.2-astra/motion/` on the `worktree-gari-buildout-astra` branch, re-timed 2.5 times slower with ffmpeg so the writing is unhurried. It plays silently with no controls, fades into the paper at its edges, and a click pauses it. `shareImage` is only the link-preview picture. The one feature picture, `stylesShot`, is an iPhone Simulator capture shown from the text box down. Keep it to that one animation and one picture, with no design or process explanations and no hand-built footer: the publisher adds the “made by tejas.nyc” line. The name section is a dictionary entry: the headword, its reading, and three numbered senses, each with its note. It carries no poem, poet or other citation.

- Run `python3 landing/build.py` from the checkout to render the tracked HTML, the fingerprinted files in `landing/built/`, the `_headers` cache rules and the publisher’s public file list. Preview from the repository root with `python3 -m http.server --bind 127.0.0.1 8080`.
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

## Caching: why a returning visitor always gets the whole new page

On 2026-12-11 a browser that had the page open paired the new HTML with the previous `style.css`, which Cloudflare had told it to keep for four hours, and the page came out broken. Two rules in the build now make that pairing impossible:

- **Every file the page loads has a hash of its contents in its name** (`landing/built/style.<hash>.css`, and the same for pictures, the video and the font). `landing/build.py` writes them and refuses to finish if the HTML loads anything of its own under an unhashed name. Edit the sources in `landing/` and `landing/assets/`; never edit `landing/built/`.
- **Only the HTML is asked about again.** `_headers` (written by the build, published with the page) tells Cloudflare Pages to serve the page as `no-cache` and the hashed files as immutable for a year.

Nothing on the page may wait for a scroll or a script before it shows: sections are at most 1000 px tall however tall the window is, pictures load eagerly, and the hero's entrance is a CSS animation that ends on the normal state.

**Every publish runs the returning-visitor check**, around the deploy:

```bash
node landing/returning-visitor-check.mjs before tmp/returning   # before the deploy: visit the live page as a desktop and a phone visitor
# ... assemble and deploy as above ...
node landing/returning-visitor-check.mjs after tmp/returning    # after: reload normally in the same profiles; exits 1 on a fault
```

It keeps two Chrome profiles (a 2350 px wide Retina window and a phone), so their caches hold what a real visitor’s would. After the deploy it reloads without a hard refresh, screenshots both, and fails if any file is loaded under an unhashed name or without the immutable header, the stylesheet did not apply, a column of words is squeezed, anything is hidden, a picture is missing, the page scrolls sideways, the footer overlaps, or the hero animation is not playing. Look at the two `after-*.png` screenshots before reporting the publish done. `--pin landing/style.css=<old file>` replays the 2026-12-11 failure by answering that address from an old stylesheet, as a browser cache would.
