#!/bin/sh
# Compose the page exactly as it is published (the personal site's credit line and analytics added)
# into tmp/composed/, so the design gate and other checks judge what visitors get.
#   landing/compose-for-checks.sh && node <gate.mjs> --start tmp/composed/index.html --new ... && node <gate.mjs> tmp/composed/index.html
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
site=${SITE:-$HOME/workspace/chann-app}
stage=$(mktemp -d)
mkdir "$stage/scripts"
cp "$site/scripts/site-chrome.html" "$stage/scripts/"
jq --arg source "$root" '{artifacts: [(. + {state: "live", source: $source})]}' "$root/.publish.json" > "$stage/scripts/artifacts-registry.json"
# The composer wants a home-relative source; give it one through a link.
link="$HOME/workspace/.gari-compose-source"; ln -sfn "$root" "$link"
jq '.artifacts[0].source = "~/workspace/.gari-compose-source"' "$stage/scripts/artifacts-registry.json" > "$stage/registry.json" && mv "$stage/registry.json" "$stage/scripts/artifacts-registry.json"
(cd "$stage" && node "$site/scripts/compose-projects.mjs" >/dev/null && node "$site/scripts/inject-beacon.mjs" >/dev/null)
rm -f "$link"
mkdir -p "$root/tmp" && rm -rf "$root/tmp/composed" && cp -R "$stage/dist/jot" "$root/tmp/composed"
echo "composed page: $root/tmp/composed/index.html"
