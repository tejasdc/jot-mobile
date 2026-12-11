# Gari landing page

The site's working identity (name, Kannada lettering, artwork, palette and type) and public TestFlight invite are in `landing/brand.json`. Artwork lives in `landing/assets/`; the selected files are copied into the release. The keyboard gallery uses iPhone Simulator captures with sample text. Swap the gallery files and their descriptions in the same brand settings.

- Preview with `python3 landing/build.py /tmp/gari-preview`, then serve that directory with `python3 -m http.server --bind 127.0.0.1 --directory /tmp/gari-preview 8080`.
- On the server, run `scripts/deploy-landing.sh` from the Jot repository after pushing the change to `main`. It reads pushed source, builds a fresh release in `/srv/gari`, then switches Caddy's site directory atomically. Previous releases are available there for rollback by switching the site symlink back.
- The Caddy route is in remote-box. The first time the route-only option is installed, fast-forward the clean server checkout to the pushed revision before invoking it, so the old installer cannot drop the option on restart. The route installer is `scripts/deploy.sh --caddy-only` in that repository. Cloudflare DNS points the exact hostname at the server, and Caddy terminates HTTPS.
- Set the public Apple join URL in `testFlight` to render a direct link. While Apple’s review is pending, keep the visible notice in `testFlightStatus`. Clear that notice after verifying Apple is accepting new testers. With no URL, the page renders a disabled button and a coming-soon message.
