#!/usr/bin/env bash
set -euo pipefail
source scripts/ci/toolchain.env
uname -m
xcodebuild -version
xcodebuild -showsdks
xcrun simctl list devices available
work=$(mktemp -d)
curl -fsSL --retry 2 "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip" -o "$work/generator.zip"
echo "$XCODEGEN_SHA  $work/generator.zip" | shasum -a 256 -c -
unzip -q "$work/generator.zip" -d "$work"
(cd apps/tvos && "$work/xcodegen/bin/xcodegen" generate)
project=(-project apps/tvos/SportsDeck.xcodeproj -scheme SportsDeck)
build=$(( ( GITHUB_RUN_NUMBER % 9999 ) + 1 ))
xcodebuild "${project[@]}" -configuration Release -sdk appletvos \
  -destination 'generic/platform=tvOS' -derivedDataPath "$work/device" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION="$build" build | tee "$work/build.log"
scripts/ci/package-ipa.sh "$work/device/Build/Products/Release-appletvos/SportsDeck.app" "$build"
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for os in sorted(devices,reverse=True) if ".tvOS-" in os for d in devices[os] if "Apple TV" in d["name"]))')
# Wait until the simulator can install and register the remote test runner.
xcrun simctl bootstatus "$device" -b
# The loopback fixture is available to simulator tests only, after packaging.
python3 -u scripts/tests/local-hls.py "$work/HLSFixture.h" &
fixture=$!
trap 'kill "$fixture" 2>/dev/null || true' EXIT
for i in {1..50}; do
  if [[ -s "$work/HLSFixture.h" ]]; then break; fi
  sleep 0.1
done
test -s "$work/HLSFixture.h"
xcodebuild "${project[@]}" HEADER_SEARCH_PATHS='$(inherited) '"$work" -configuration Debug -sdk appletvsimulator \
  -destination "platform=tvOS Simulator,id=$device" -derivedDataPath "$work/simulator" \
  -parallel-testing-enabled NO -resultBundlePath "$PWD/Remote.xcresult" test
xcrun xcresulttool export attachments --path Remote.xcresult --output-path captures
