#!/bin/bash
# Exercise the exact Swift/C/Go API without network access or production keys.
set -euo pipefail
root_dir=$(cd "$(dirname "$0")/.." && pwd)
check_dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/blabber-otr-bridge-check"
mkdir -p "$check_dir/headers"
cat > "$check_dir/headers/BlabberOpenPGP.h" <<'HEADER'
#include <stdint.h>
char *BlabberPGPExecute(const char *request, int32_t length);
char *BlabberOTRExecute(const char *request, int32_t length);
void BlabberPGPFree(char *response);
HEADER
cat > "$check_dir/headers/module.modulemap" <<'MODULE'
module BlabberOpenPGP { header "BlabberOpenPGP.h" export * }
MODULE
cd "$root_dir/Native/OpenPGP"
CGO_ENABLED=1 go build -trimpath -buildvcs=false -buildmode=c-archive -o "$check_dir/BlabberCrypto.a" ./bridge
cd "$root_dir"
swiftc -swift-version 5 -I "$check_dir/headers" SiskinIM/otr/OTRCrypto.swift SiskinIM/otr/OTRWirePolicy.swift \
 Tests/OTRBridgeTests.swift "$check_dir/BlabberCrypto.a" -framework Security -framework CoreFoundation -lresolv -o "$check_dir/otr-bridge-tests"
"$check_dir/otr-bridge-tests"

swiftc -swift-version 5 -I "$check_dir/headers" SiskinIM/openpgp/OpenPGPCrypto.swift \
 SiskinIM/openpgp/OpenPGPLegacyPayload.swift SiskinIM/conversation/AttachmentMediaKind.swift \
 Tests/OpenPGPAttachmentBridgeTests.swift "$check_dir/BlabberCrypto.a" \
 -framework Security -framework CoreFoundation -lresolv -o "$check_dir/openpgp-attachment-tests"
"$check_dir/openpgp-attachment-tests"
