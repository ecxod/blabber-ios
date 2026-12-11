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
SQLITE_SOURCE="$RUNNER_TEMP/siskin-packages/checkouts/tigase-sqlite3.swift"
export SQLITE_SOURCE
[ -f "$SQLITE_SOURCE/Package.swift" ]
harness_dir="$RUNNER_TEMP/siskin-registration-regression"
mkdir -p "$harness_dir/Sources/RegistrationRegression"
cp Tests/RegistrationHarness/Package.swift "$harness_dir/Package.swift"
cp Tests/RegistrationHarness/main.swift Tests/RegistrationHarness/GroupCreationChecks.swift \
  Tests/RegistrationHarness/MucPrivateMessageChecks.swift SiskinIM/groupchat/MucPrivateMessageRouting.swift \
  Tests/RegistrationHarness/MucManagementChecks.swift SiskinIM/groupchat/MucManagementPolicy.swift SiskinIM/groupchat/MucManagementRequest.swift \
  Tests/RegistrationHarness/MessageReactionChecks.swift Tests/RegistrationHarness/ReactionStoreEnvironment.swift \
  Tests/RegistrationHarness/AccountPresenceChecks.swift SiskinIM/settings/AccountPresencePreferences.swift \
  Tests/RegistrationHarness/RosterNotesChecks.swift SiskinIM/roster/RosterNotes.swift \
  Tests/RegistrationHarness/OMEMOTrustChecks.swift SiskinIM/omemo/OMEMOTrustPolicy.swift \
  SiskinIM/reactions/MessageReaction.swift SiskinIM/reactions/MessageReactionStore.swift SiskinIM/reactions/EmojiCatalog.swift \
  SiskinIM/channel/GroupCreationConfiguration.swift \
  Tests/RegistrationHarness/SecureRegistrationFlowChecks.swift \
  Tests/RegistrationHarness/CallHistorySyncChecks.swift SiskinIM/voip/CallHistoryStore.swift SiskinIM/voip/CallHistorySync.swift \
  Tests/RegistrationHarness/ServerAnalysisChecks.swift SiskinIM/settings/ServerAnalysisReport.swift \
  SiskinIM/settings/ServerAnalysisProbe.swift \
  Shared/TLSRequiredAuthModule.swift Shared/DeploymentPolicy.swift Shared/util/crypto/TLSServerTrust.swift \
  SiskinIM/settings/RegistrationXMPPClient.swift "$harness_dir/Sources/RegistrationRegression/"
if [[ "${1:-}" == "--offline" ]]; then
    swift run --package-path "$harness_dir" RegistrationRegression
else
    swift run --package-path "$harness_dir" RegistrationRegression --live
fi
