#!/bin/bash
# Builds this checkout and installs it in /Applications.
set -euo pipefail
cd "$(dirname "$0")"
log="$PWD/dist/build-ventura.log"
mkdir -p dist
trap 'grep -E "error:|Error |failed" "$log" | head -40 | pbcopy; echo "BUILD FAILED. Error lines are on your clipboard. Full log: $log"' ERR
echo "Building. This takes a while on an older Mac."
./tailrtc/scripts/build_mbedtls_min.sh 2>&1 | tee "$log"
./macos/build.sh --release 2>&1 | tee -a "$log"
app=macos/.build/TailRemote.app
test -x "$app/Contents/MacOS/TailRemote"
pkill -x TailRemote || true
if [ -d /Applications/TailRemote.app ]; then
  rm -rf dist/TailRemote-previous.app
  mv /Applications/TailRemote.app dist/TailRemote-previous.app
fi
ditto "$app" /Applications/TailRemote.app
tccutil reset ScreenCapture com.reddawn.tailremote || true
open /Applications/TailRemote.app
echo "Done. Allow Screen Recording, then quit TailRemote and open it again."
