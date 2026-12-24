#!/bin/bash
# Run on the Mac: score the current and a proposed rewritePrompt on Apple's on-device model
# against his own corrections, and print counts only.
#
#   scripts/rewrite-prompt-compare.sh CURRENT_PROMPT_FILE CANDIDATE_PROMPT_FILE
#
# The evaluation set is his dictated words. It is made on the server (scripts/jot-eval-set.py,
# run by the nightly review first), pulled over ssh into a root-only temporary file and deleted
# when this ends; it is never committed. Exit 1 means the candidate is worse. See
# docs/nightly-correction-review.md.
set -euo pipefail
[ "$#" -eq 2 ] || { echo "usage: $0 CURRENT_PROMPT_FILE CANDIDATE_PROMPT_FILE" >&2; exit 2; }
repo="$(cd "$(dirname "$0")/.." && pwd)"
umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ssh remote-box cat /var/lib/jot-dictation/review/rewrite-eval.jsonl > "$work/eval.jsonl"
[ -s "$work/eval.jsonl" ] || { echo "The server's evaluation set is empty or missing." >&2; exit 2; }
# The per-case report holds his words: keep it out of the repository and delete it too.
python3 "$repo/scripts/writer-bench.py" compare --eval "$work/eval.jsonl" \
  --current "$1" --candidate "$2" --report "$work/report.json" | grep -v '^per-case report'
