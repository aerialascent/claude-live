#!/bin/bash
# Builds Claude Live.app into build/Release
set -eo pipefail
cd "$(dirname "$0")"
assets=Shared/Assets.xcassets
mkdir -p "$assets"
echo '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
xcrun swift scripts/get-logo.swift "$assets/Logo.imageset"
# One scratch folder per copy of the project, so two builds never trip over each other
obj="${TMPDIR:-/tmp}/claude-live-obj-$(pwd | cksum | cut -d' ' -f1)"
# A new version number each time, or macOS keeps showing the old widget
xcodebuild -project "Claude Live.xcodeproj" -target "Claude Live" -configuration Release \
  SYMROOT="$PWD/build" OBJROOT="$obj" CURRENT_PROJECT_VERSION="$(date +%s)" build > build.log 2>&1 || {
  # Not every failure has an "error:" line, so fall back to the end of the log
  grep -m 30 error: build.log || tail -n 30 build.log
  echo "The build failed, the full log is in $PWD/build.log"
  exit 1
}
rm -rf build.log build/obj build/Release/*.swiftmodule build/Release/PillWidget.appex
# The app must not carry this Mac's home folder path
if LC_ALL=C /usr/bin/grep -rlaF "$HOME" "build/Release/Claude Live.app"; then echo "Found the home folder path in the app, in the files listed above."; exit 1; fi
echo "Built build/Release/Claude Live.app"
