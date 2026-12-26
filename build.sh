#!/usr/bin/env bash
# Builds the app for the browser: the Rust core as WebAssembly, and then everything that is Flutter.
#
#   ./build.sh                    for the server in this repository
#   ./build.sh /demos/mergeboard/ for a folder of another website
set -euo pipefail
cd "$(dirname "$0")"

cargo build --release --locked --package mergeboard-core --target wasm32-unknown-unknown
cp "${CARGO_TARGET_DIR:-target}/wasm32-unknown-unknown/release/mergeboard_core.wasm" app/web/

cd app
flutter build web --release --no-web-resources-cdn --base-href "${1:-/}"

# Flutter also ships renderers that this app never asks for.
cd build/web
rm -rf canvaskit/skwasm* canvaskit/wimp* canvaskit/webparagraph canvaskit/*.symbols canvaskit/chromium/*.symbols
