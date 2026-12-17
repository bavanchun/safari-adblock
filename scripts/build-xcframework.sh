#!/usr/bin/env bash
# Builds build/SafariAdblockCore.xcframework (macOS arm64 + x86_64 static library) and the
# Swift bindings in apple/Generated/. Run from anywhere; paths are relative to the repo root.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Matches the minimum macOS of the app, so the linker does not warn about mismatched targets.
export MACOSX_DEPLOYMENT_TARGET=14.0

lib=libsafari_adblock_ffi
module=SafariAdblockCoreFFI
targets=(aarch64-apple-darwin x86_64-apple-darwin)

for target in "${targets[@]}"; do
  cargo build -p safari-adblock-ffi --release --target "$target"
done

# Remove only this script's own outputs; build/evidence and xcodebuild products must survive.
rm -rf build/universal build/headers build/SafariAdblockCore.xcframework apple/Generated
mkdir -p build/universal build/headers apple/Generated

# The metadata that UniFFI reads is identical in both slices; the arm64 dylib is enough.
cargo run -q -p uniffi-bindgen -- generate \
  --config crates/ffi/uniffi.toml \
  --library "target/aarch64-apple-darwin/release/$lib.dylib" \
  --language swift --out-dir apple/Generated

cp "apple/Generated/$module.h" build/headers/
cp "apple/Generated/$module.modulemap" build/headers/module.modulemap

lipo -create \
  "target/aarch64-apple-darwin/release/$lib.a" \
  "target/x86_64-apple-darwin/release/$lib.a" \
  -output "build/universal/$lib.a"
archs="$(lipo -archs "build/universal/$lib.a")"
for arch in x86_64 arm64; do
  [[ " $archs " == *" $arch "* ]] || { echo "error: universal library lacks $arch (has: $archs)" >&2; exit 1; }
done

xcodebuild -create-xcframework \
  -library "build/universal/$lib.a" -headers build/headers \
  -output build/SafariAdblockCore.xcframework

echo "built build/SafariAdblockCore.xcframework ($archs); Swift bindings in apple/Generated/"
