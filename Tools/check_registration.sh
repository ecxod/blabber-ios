#!/bin/bash
set -euo pipefail

# Resolve once for both the application and this regression; test the exact
# library checkout that the signed archive will compile against.
xcodebuild -resolvePackageDependencies -project SiskinIM.xcodeproj -scheme 'Siskin IM' \
  -clonedSourcePackagesDirPath "$RUNNER_TEMP/siskin-packages"
MARTIN_SOURCE=$(python3 - <<'PY'
import os
from pathlib import Path
root = Path(os.environ['RUNNER_TEMP'], 'siskin-packages', 'checkouts')
paths = [p for p in root.iterdir() if p.name.lower() == 'martin' and (p / 'Package.swift').is_file()]
if len(paths) != 1:
    raise SystemExit('Expected exactly one app-resolved Martin checkout')
print(paths[0])
PY
)
export MARTIN_SOURCE
harness_dir="$RUNNER_TEMP/siskin-registration-regression"
mkdir -p "$harness_dir/Sources/RegistrationRegression"
cp Tests/RegistrationHarness/Package.swift "$harness_dir/Package.swift"
cp Tests/RegistrationHarness/main.swift Tests/RegistrationHarness/GroupCreationChecks.swift \
  Tests/RegistrationHarness/MucPrivateMessageChecks.swift SiskinIM/groupchat/MucPrivateMessageRouting.swift \
  SiskinIM/channel/GroupCreationConfiguration.swift \
  Shared/DeploymentPolicy.swift Shared/util/crypto/TLSServerTrust.swift \
  SiskinIM/settings/RegistrationXMPPClient.swift "$harness_dir/Sources/RegistrationRegression/"
swift run --package-path "$harness_dir" RegistrationRegression --live
