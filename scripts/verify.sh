#!/bin/bash
# Single feedback gate: regenerate the Xcode project, build, and run unit tests on the simulator.
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${VERIFY_DESTINATION:-platform=iOS Simulator,name=iPhone 18 Pro}"
DERIVED="${VERIFY_DERIVED_DATA:-build/DerivedData}"

if [ ! -f project.yml ]; then
  echo "error: project.yml missing (XcodeGen spec not created yet)" >&2
  exit 1
fi

xcodegen generate --quiet
set -o pipefail
xcodebuild test \
  -project EngineSound.xcodeproj \
  -scheme EngineSound \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  -quiet 2>&1 | grep -Ev '^\s*$' | tail -n 200
