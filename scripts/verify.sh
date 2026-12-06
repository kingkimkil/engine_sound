#!/bin/bash
# Single feedback gate: regenerate the Xcode project, build, and run unit tests on the simulator.
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${VERIFY_DESTINATION:-platform=iOS Simulator,name=iPhone 18 Pro}"
# Build products live outside the project folder: cloud-synced folders (Dropbox, iCloud) attach
# extended attributes that make codesign reject the test bundle.
DERIVED="${VERIFY_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/EngineSound-verify}"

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
  -quiet 2>&1 | grep -Ev '^\s*$' | tail -n 200
