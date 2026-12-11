# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The page is written from `docs/product-story.md` (who Gari is for, the problem, what is different, the voice: one maker speaking as “I”) and `docs/FEATURES.md`. Its argument is `docs/plans/2026-12-11-write-with-your-voice.md`: Gari is for writing with your voice, not just dictating, and the feather (an instrument of flight that becomes an instrument of inscription) runs through the whole page. It runs: the hero (the feather writing, “Write with your voice.” with “Not just dictate.” under it, the TestFlight and “Read the code” buttons, and the status line, which never says “free”); why dictation only goes forward and writing can go back, beside two examples; the invisible margin, with three more examples; second thoughts after a dictation (Rewrite, Undo) and learning from your corrections, shown the first time, the second time and in a later dictation; the keyboard and its writing styles beside the one keyboard picture, with sign-in codes labelled as not yet in the public beta; and the name, with its Kannada context and a dictionary entry, ending in “We are not building a machine that writes for you” and the button.

The spoken command word is one value, `commandWord` in `landing/brand.json`; every place the page says it comes from there, and so does the build’s feature check. Change that one line and rebuild to rename it.

Each example is a card: what you say, with the spoken instruction set apart in margin ink, then what Gari writes. The page shows only kinds of change the shipped app passed on the Mac bench (scratch that, warmer, shorter, translate, add an emoji, more formal). When another kind passes (replacing one word, a checklist, keeping the original), add a card to the margin section’s row in the template; the row makes room for it. Do not advertise a kind before it passes. Its words live in `landing/index.template.html`; every feature it names must exist in the app (the current iPhone app is the `jot-on-hex` branch). The wordmark is the Kannada ಗರಿ with the Latin `wordmark` and `pronunciation` beside it at every width; page and share titles use `titleName`, and running sentences use `name`. `sourceUrl`, `licenceUrl`, `noticesUrl` and `hexUrl` are the open-source links. Example results that come from Apple’s writing model are the app’s own reference results (its tests and prompt examples), and the page says the wording can differ.

The hero film (`heroFilm`, with `heroPoster` as its first frame) is the dictating clip from `docs/design/gari/gpt-6.2-astra/motion/` on the `worktree-gari-buildout-astra` branch, cropped closer, re-timed 2.5 times slower and exported on pure white with ffmpeg. The page multiplies it onto the paper, so its ground is the page’s own colour in every browser. The still first frame is an ordinary picture that is always there; the script lays the film over it only once a frame is playing, and only then shows the Play/Pause button. With Reduce Motion the film is not fetched until Play is pressed; with scripts off or a failed video there is the still and no button. `shareImage` is the 1200 by 630 link-preview card (the mark, the headline and the feather). The one feature picture, `stylesShot`, is a crop of an iPhone Simulator capture, from the text box down; recapture it when the app’s space bar shows ಗರಿ. The two examples (what you say and what is typed; a code above a drawn keyboard) are HTML, not pictures. No design or process explanations, no hand-built footer: the publisher adds the “made by tejas.nyc” line. The name section is a dictionary entry with three numbered senses and their notes; no poem, poet or other citation.

Layout rules that keep it from breaking: one centred column at most 1200 px wide with gutters that grow smoothly; the bar is in the page’s flow and wraps at large text, and the hero starts under whatever height it takes (the page is a grid and the hero a subgrid of it); feature sections are at least one screen but never more than 900 px, so a tall window shows the next section; the closing section ends where its words end; two columns only from 1100 px; nothing is hidden on load. Check 640 to 750 px wide at doubled text whenever the bar changes.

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

- `testFlight` is the public Apple join URL and `testFlightOpen` says whether Apple is accepting new testers on it. While it is `false` the page shows the button switched off with the notice in `testFlightStatus`, and no link. Open the invite as a stranger; when Apple accepts testers, set `testFlightOpen` to `true` and rewrite the notice. The returning-visitor check compares the page with Apple’s invite page on every publish and fails when they disagree.

## When a release changes the page

Every app release first updates `docs/FEATURES.md` (the ranked list of what Gari does, with each feature’s state and evidence), then decides whether it is important enough for this page, and the release script refuses to start until it says so (`JOT_LANDING_DECISION`; the steps are in `docs/testflight.md` on `jot-on-hex`, under "Landing page"). Small fixes never change the page. When a release is important enough, its releasing agent reads the page as it is, adds the feature where it fits in the page's own voice (a main feature may get its own section or tab: a short narrative and bullets), publishes through the route above, checks it live at desktop and phone width, and then releases with the commit that did it. There is no automatic rebuild from a features list: small changes would reach the page.

## Caching: why a returning visitor always gets the whole new page

On 2026-12-11 a browser that had the page open paired the new HTML with the previous `style.css`, which Cloudflare had told it to keep for four hours, and the page came out broken. Two rules in the build now make that pairing impossible:

- **Every file the page loads has a hash of its contents in its name** (`landing/built/style.<hash>.css`, and the same for pictures, the video and the font). `landing/build.py` writes them and refuses to finish if the HTML loads anything of its own under an unhashed name. Edit the sources in `landing/` and `landing/assets/`; never edit `landing/built/`.
- **Only the HTML is asked about again.** `_headers` (written by the build, published with the page) tells Cloudflare Pages to serve the page as `no-cache` and the hashed files as immutable for a year.
- **Earlier publishes stay published.** `landing/published.json` lists the files of the last six publishes (run `python3 landing/build.py --record-publish` right after each deploy and commit the result), and the build keeps them in `landing/built/` and in the public file list, so a tab opened before a deploy still gets the stylesheet and pictures its HTML named. A `404.html` makes any other missing address answer “not found” instead of the page itself.

Nothing on the page may wait for a scroll or a script before it shows: sections are never taller than 900 px unless their words need it, the picture loads eagerly, the headline and button are painted at once, and the only script starts the hero film and its Play/Pause button.

**Every publish runs the returning-visitor check**, around the deploy:

```bash
node landing/returning-visitor-check.mjs before tmp/returning   # before the deploy: visit the live page as a desktop and a phone visitor
# ... assemble and deploy as above ...
node landing/purge-published.mjs                                 # clear Cloudflare's copy of every published file's address
node landing/returning-visitor-check.mjs after tmp/returning    # after: reload normally in the same profiles; exits 1 on a fault
python3 landing/build.py --record-publish                        # remember this publish's files, then commit and push
```

The purge matters: if anything asks for a new file’s address before the deploy, Cloudflare answers with the page itself and keeps that answer under the file’s name for a year (this broke the film on 2026-12-11). Never request a not-yet-published file on the live address. The check asks for every published file, old and new, through a cold edge and fails if any comes back as HTML, or if a missing file is not a 404.

It keeps two Chrome profiles (a 2350 px wide Retina window and a phone), so their caches hold what a real visitor’s would. After the deploy it reloads without a hard refresh, screenshots both, and fails if any file is loaded under an unhashed name or without the immutable header, the stylesheet did not apply, a column of words is squeezed, anything is hidden, a picture is missing, the page scrolls sideways, the footer overlaps, the hero animation is not playing or its Play/Pause button does not say so, or the TestFlight button disagrees with what Apple’s invite page says. Look at the two `after-*.png` screenshots before reporting the publish done. `--pin landing/style.css=<old file>` replays the 2026-12-11 failure by answering that address from an old stylesheet, as a browser cache would.

The design gate (the `design-taste-frontend` skill’s `gate.mjs`) judges the page as it is published, credit line included: run `landing/compose-for-checks.sh`, then the gate on `tmp/composed/index.html`. The page’s script sets the publisher’s credit inside the closing section, so the gate reads it as the page’s last line and not as a section of its own. The gate needs a Chrome it can start; on the server, where agents run as root, give it `CHROME_PATH=$PWD/landing/chrome-for-checks.sh CHROME=$PWD/landing/chrome-for-checks.sh`. Its waivers, each with the reason from Tejas’s reviews, are in `.taste-skill/waivers.json` (not committed; the reasons are also in the commit that set them).

`docs/FEATURES.md` is the page’s source of truth. The build fails if a feature ranked 1 or 2 there is not on the page (it looks for the feature’s page text), so a top feature cannot silently drop off.
