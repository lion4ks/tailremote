#!/bin/bash
# Run on the Ventura Mac: builds a Monterey (Intel) copy of TailRemote into a zip.
# Nothing in /Applications on this Mac is changed.
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=12.3 ARCH=x86_64
mkdir -p dist
log="$PWD/dist/build-monterey.log"
trap 'grep -E "error:|Error |failed" "$log" | sort -u | head -60 | pbcopy; echo "BUILD FAILED. Error lines are on your clipboard: paste them into the chat. Full log: $log"' ERR
echo "Building. This takes a while on an older Mac."
./tailrtc/scripts/build_mbedtls_min.sh 2>&1 | tee "$log"
./macos/build.sh --release 2>&1 | tee -a "$log"
ditto -c -k --keepParent macos/.build/TailRemote.app dist/TailRemote-monterey.zip
open -R dist/TailRemote-monterey.zip
echo "Done. Copy dist/TailRemote-monterey.zip to the Mac mini."
