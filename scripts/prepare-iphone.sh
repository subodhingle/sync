#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Build the iOS device target without needing any distribution credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Preparing the iPhone app requires a Mac with Xcode.' >&2
  exit 1
fi
for tool in xcodebuild flutter dart; do
  command -v "$tool" >/dev/null || { echo "Missing $tool. See docs/IPHONE.md." >&2; exit 1; }
done
export PERMISSION_HANDLER_INFO_PLIST="$PWD/ios/Runner/Info.plist"
export FLUTTER_SUPPRESS_ANALYTICS=true
xcodebuild -version
flutter --version
flutter pub get --enforce-lockfile
dart ios/tool/icons.dart
flutter build ios --release --no-codesign
test -f build/ios/iphoneos/Runner.app/Runner
if [[ "${1:-}" != --build-only ]]; then
  echo 'Select Runner in Xcode, choose a Personal Team, set your unique bundle ID and run on your iPhone.'
  # Give this Xcode process the same permission declarations as the CLI build.
  open -n -a Xcode --env "PERMISSION_HANDLER_INFO_PLIST=$PERMISSION_HANDLER_INFO_PLIST" "$PWD/ios/Runner.xcworkspace"
fi
