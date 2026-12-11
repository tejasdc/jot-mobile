# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The keyboard gallery uses iPhone Simulator captures with sample text. Swap the gallery files and their descriptions in the same brand settings.

- Run `python3 landing/build.py` from the checkout to render the tracked HTML and refresh the publisher’s public file list. Preview from the repository root with `python3 -m http.server --bind 127.0.0.1 8080`.
- Commit and push the source and generated files together, then fast-forward the canonical Jot checkout on remote-box. Publish it with `node /root/workspace/chann-app/scripts/ship-to-site.mjs --source /root/workspace/jot-mobile`. The personal site’s publisher adds the sovereign attribution and verification.
- The existing project entry is published at `https://tejas.nyc/jot/`. Keep its slug so the Projects listing has one entry and old links can redirect. The former subdomain is a permanent redirect to that page.
- Set the public Apple join URL in `testFlight` to render a direct link. While Apple’s review is pending, keep the visible notice in `testFlightStatus`. Clear that notice after verifying Apple is accepting new testers. With no URL, the page renders a disabled button and a coming-soon message.
