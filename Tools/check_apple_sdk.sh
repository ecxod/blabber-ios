#!/bin/bash
set -euo pipefail
xcodebuild -version
SISKIN_SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version)"
if [ "${SISKIN_SDK_VERSION%%.*}" -lt 26 ]; then
    echo "::error::Apple uploads require iOS SDK 26 or newer; select Xcode 26 explicitly."
    exit 1
fi
