#!/usr/bin/env bash
set -euo pipefail

# Generates the Xcode project from ios/project.yml via XcodeGen.
# Usage:
#   ./build.sh          — generate project
#   ./build.sh --open   — generate project and open it in Xcode

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$REPO_ROOT/ios"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen not found on PATH." >&2
  echo "install it with: brew install xcodegen (2.46.0 or later)" >&2
  exit 1
fi

pushd "$IOS_DIR" >/dev/null
echo "→ Running xcodegen in $IOS_DIR"
xcodegen generate
popd >/dev/null

if [[ "${1:-}" == "--open" ]]; then
  open "$IOS_DIR/HEXMobile.xcodeproj"
fi

echo "✓ Done."
