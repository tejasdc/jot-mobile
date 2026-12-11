#!/bin/sh
# Chrome for the design gate and other headless checks. The server's agents run as root, and Chrome
# refuses to start there without --no-sandbox; point the checks at this file:
#   CHROME_PATH=$PWD/landing/chrome-for-checks.sh CHROME=$PWD/landing/chrome-for-checks.sh node <gate.mjs> index.html
if [ "$(id -u)" = 0 ]; then exec /usr/bin/google-chrome --no-sandbox "$@"; fi
exec /usr/bin/google-chrome "$@"
