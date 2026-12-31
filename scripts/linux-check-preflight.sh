#!/usr/bin/env bash
# Run before scripts/linux-check.sh from the daily Hex sync (any worktree, old or new).
# The check's Swift image is 4.5 GB. When it is gone and the disk is short, running the check
# would pull it onto a nearly full disk (2026-12-31, AX41 root at 99%), so this says "defer".
# Exit 0: safe to run the check (image cached, or enough room to pull). Exit 75: defer.
# It never pulls, starts a container or changes any setting.
set -euo pipefail

need_gb="${JOT_LINUX_CHECK_MIN_FREE_GB:-15}"
if docker image inspect swift:6.1 >/dev/null 2>&1; then
  exit 0
fi
free_gb="$(df --output=avail -BG / | tail -1 | tr -dc 0-9)"
if [[ "$free_gb" -ge "$need_gb" ]]; then
  exit 0
fi
echo "deferred: swift:6.1 is not cached and only ${free_gb} GB is free (needs ${need_gb} GB to pull it)" >&2
exit 75
