#!/bin/sh
# Builds the Numbat bridge as a static library and wraps it for SwiftPM.
set -eu
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=26.0
cargo build --release --locked --manifest-path numbat-ffi/Cargo.toml --target aarch64-apple-darwin
rm -rf build/AshNumbat.xcframework build/numbat-headers
mkdir -p build/numbat-headers
cp numbat-ffi/include/ash_numbat.h numbat-ffi/include/module.modulemap build/numbat-headers/
xcodebuild -create-xcframework \
  -library numbat-ffi/target/aarch64-apple-darwin/release/libash_numbat.a \
  -headers build/numbat-headers \
  -output build/AshNumbat.xcframework >/dev/null
echo "built build/AshNumbat.xcframework"
