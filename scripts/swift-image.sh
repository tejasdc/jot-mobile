#!/usr/bin/env bash
# Every Swift container Gari runs on Linux (scripts/linux-check.sh, scripts/writer-bench.py)
# goes through here first, and then runs with --pull=never. A missing swift:6.1 image is a
# 4.5 GB download onto the disk Docker keeps images on; on 2026-12-31 07:32 one check's plain
# `docker run` fetched it with 6.8 GB free on the server's root disk. So:
#
#   warm (image cached)              -> exit 0, nothing downloaded
#   cold, room above the disk floor  -> one serialised pull, then exit 0
#   cold, no room                    -> exit 75: the check is DEFERRED, not passed or failed
#
# The floor is the server's own: the AX41DiskFillingEarly alert in remote-box's alerts.json, the
# same number its disk cleanup reads (a second copy of it drifted before, 2026-10-11). A machine
# without that file has no known floor, so a cold image is deferred there too unless
# JOT_SWIFT_PULL=1 says this machine may download it.
set -euo pipefail

image=swift:6.1
# Measured on the server: swift:6.1 is 4.48 GB once unpacked. Budgeted at 5 GB.
image_bytes=$((5 * 1000 * 1000 * 1000))
deferred=75

cached() { docker image inspect "$image" >/dev/null 2>&1; }

cached && exit 0

# Cold path. Concurrent cold callers queue here; each decides only after taking the lock, from the
# image state and free space at that moment, so a waiter never acts on a reading taken before an
# earlier holder's download (or its failure, which can leave partial layers behind).
exec 9>/tmp/jot-swift-image.lock
flock 9
cached && exit 0
docker_root=$(docker info -f '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)
alerts=/root/workspace/remote-box/observability/alerts.json
free=$(df --output=avail -B1 "$docker_root" | tail -1)
floor=""
if [[ -r "$alerts" ]]; then
  floor=$(python3 -I -c '
import json, re, sys
rules = [r for g in json.load(open(sys.argv[1]))["groups"] for r in g["rules"]]
expr = next(r["expr"] for r in rules if r.get("alert") == "AX41DiskFillingEarly")
print(re.fullmatch(r"node_filesystem_avail_bytes\{[^}]*\} < (\d+)", expr).group(1))
' "$alerts" 2>/dev/null || true)
fi

gb() { python3 -c "print(f'{$1/1e9:.1f}')"; }
if [[ -z "$floor" && "${JOT_SWIFT_PULL:-0}" != 1 ]]; then
  echo "DEFERRED: $image is not cached here and this machine has no known disk floor; nothing was downloaded. Set JOT_SWIFT_PULL=1 to allow the $(gb "$image_bytes") GB download." >&2
  exit "$deferred"
fi
need=$(( ${floor:-0} + image_bytes ))
if (( free < need )); then
  echo "DEFERRED: $image is not cached and $docker_root has $(gb "$free") GB free; the $(gb "$image_bytes") GB download would leave less than the $(gb "${floor:-0}") GB floor. Nothing was downloaded. Rerun when the disk has room; the check has not passed." >&2
  exit "$deferred"
fi

echo "$image is not cached; downloading it ($(gb "$free") GB free, floor $(gb "${floor:-0}") GB)." >&2
docker pull --quiet "$image" >&2
