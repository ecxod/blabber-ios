#!/bin/bash
# Invoked only by a user-authorized Apple build. No downloaded binary crypto SDK.
set -euo pipefail
root_dir=$(cd "$(dirname "$0")/.." && pwd)
command -v go >/dev/null || { echo 'Go 1.27.5 is required for the local OpenPGP library'; exit 1; }
build_dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/blabber-openpgp-native"
mkdir -p "$build_dir/headers"
cat > "$build_dir/headers/BlabberOpenPGP.h" <<'HEADER'
#include <stdint.h>
char *BlabberPGPExecute(const char *request, int32_t length);
char *BlabberOTRExecute(const char *request, int32_t length);
void BlabberPGPFree(char *response);
HEADER
cat > "$build_dir/headers/module.modulemap" <<'MODULE'
module BlabberOpenPGP { header "BlabberOpenPGP.h" export * }
MODULE
cd "$root_dir/Native/OpenPGP"
go mod verify
for target in device simulator-arm64 simulator-amd64; do
  case "$target" in
    device) sdk=iphoneos; arch=arm64; triple=arm64-apple-ios13.0 ;;
    simulator-arm64) sdk=iphonesimulator; arch=arm64; triple=arm64-apple-ios13.0-simulator ;;
    simulator-amd64) sdk=iphonesimulator; arch=amd64; triple=x86_64-apple-ios13.0-simulator ;;
  esac
  sdk_path=$(xcrun --sdk "$sdk" --show-sdk-path)
  compiler=$(xcrun --sdk "$sdk" --find clang)
  CGO_ENABLED=1 GOOS=ios GOARCH="$arch" CC="$compiler" \
    CGO_CFLAGS="-isysroot $sdk_path -target $triple" \
    CGO_LDFLAGS="-isysroot $sdk_path -target $triple" \
    go build -trimpath -buildvcs=false -buildmode=c-archive \
    -o "$build_dir/$target.a" ./bridge
done
xcrun lipo -create "$build_dir/simulator-arm64.a" "$build_dir/simulator-amd64.a" -output "$build_dir/simulator.a"
rm -rf "$root_dir/Frameworks/BlabberOpenPGP.xcframework"
xcodebuild -create-xcframework \
  -library "$build_dir/device.a" -headers "$build_dir/headers" \
  -library "$build_dir/simulator.a" -headers "$build_dir/headers" \
  -output "$root_dir/Frameworks/BlabberOpenPGP.xcframework"
