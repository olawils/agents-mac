#!/bin/bash
# Build Agents and install it to /Applications.
# Signing team: set DEVELOPMENT_TEAM in the environment or put it in a local `.team` file (git-ignored).
set -euo pipefail
cd "$(dirname "$0")"
TEAM="${DEVELOPMENT_TEAM:-$(cat .team 2>/dev/null || true)}"
[ -n "$TEAM" ] || { echo "Set DEVELOPMENT_TEAM or create .team with your Apple team ID"; exit 1; }
xcodegen generate -q
mkdir -p .build
xcodebuild -project Agents.xcodeproj -scheme Agents -configuration Release \
  -derivedDataPath .build/dd -clonedSourcePackagesDirPath .build/spm \
  DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates build > .build/log.txt 2>&1 \
  || { grep -E "^/.*error:" .build/log.txt | sort -u; echo "BUILD FAILED"; exit 1; }
echo "BUILD SUCCEEDED"
APP=".build/dd/Build/Products/Release/Agents.app"
[ -d "$APP" ] || exit 1
if [ "${1:-}" = "--install" ]; then
  pkill -x Agents || true; sleep 1
  rm -rf /Applications/Agents.app
  ditto "$APP" /Applications/Agents.app
  codesign --verify --deep --strict /Applications/Agents.app && echo "installed /Applications/Agents.app"
fi
