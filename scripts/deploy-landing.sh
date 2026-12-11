#!/usr/bin/env bash
# Publish only rendered landing-page files from the pushed Jot main branch.
set -euo pipefail

repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
root=/srv/gari
install -d -m 0755 "$root"
exec 9>"$root/deploy.lock"
flock 9

git -C "$repo" fetch origin main
revision=$(git -C "$repo" rev-parse refs/remotes/origin/main)
source=$(mktemp -d)
release=$(mktemp -d "$root/release.${revision:0:12}.XXXXXX")
next="$root/.site-next-$$"
cleanup() {
  rm -f "$next"
  rm -r "$source"
  if [[ "$(readlink "$root/site" || true)" != "${release##*/}" ]]; then
    rm -r "$release"
  fi
}
trap cleanup EXIT

git -C "$repo" archive "$revision" landing | tar -xf - -C "$source"
python3 "$source/landing/build.py" "$release"
chmod 0755 "$release"
ln -s "${release##*/}" "$next"
mv -Tf "$next" "$root/site"
printf 'Published %s from %s\n' "$release" "$revision"
