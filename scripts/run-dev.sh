#!/usr/bin/env bash
#
# Quick local loop: builds for this Mac's architecture only, then relaunches ClipCap.
#
set -euo pipefail
cd "$(dirname "$0")/.."
pkill -x ClipCap 2>/dev/null || true
ARCHS="$(uname -m)" ./scripts/build-app.sh
open build/ClipCap.app
