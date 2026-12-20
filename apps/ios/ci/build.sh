#!/usr/bin/env bash
set -euo pipefail
source scripts/ci/toolchain.env
work=$(mktemp -d)
xcodebuild -version
xcrun simctl list devices available
curl -fsSL --retry 3 "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip" -o "$work/generator.zip"
echo "$XCODEGEN_SHA  $work/generator.zip" | shasum -a 256 -c -
unzip -q "$work/generator.zip" -d "$work"
(cd apps/ios && "$work/xcodegen/bin/xcodegen" generate)
project=(-project apps/ios/SportsDeckPhone.xcodeproj -scheme SportsDeckPhone)
if [[ ${1:-} == device ]]; then
  build=$(( ((GITHUB_RUN_NUMBER - 1) % 9999) + 1 ))
  xcodebuild "${project[@]}" -configuration Release -sdk iphoneos \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/device" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION="$build" build
  app="$work/device/Build/Products/Release-iphoneos/SportsDeck.app"
  test -x "$app/SportsDeck"
  mkdir "$work/Payload" out
  ditto "$app" "$work/Payload/SportsDeck.app"
  ipa="$PWD/out/SportsDeck-$VERSION-$(git rev-parse HEAD | cut -c1-12)-ios-unsigned.ipa"
  (cd "$work" && zip -qry "$ipa" Payload)
  plutil -p "$app/Info.plist"
  python3 apps/ios/ci/validate.py "$ipa" "$build" | tee out/inspection.json
  xcodebuild -version >out/xcode
  uname -m >out/architecture
  exit 0
fi
[[ ${1:-} == simulator ]]
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    if ".iOS-" not in runtime: continue
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone")]
    if phones:
        selected = next((d for d in phones if d["name"] in ("iPhone 17", "iPhone 16")),phones[0])
        print(selected["udid"])
        print(runtime, selected["name"], file=sys.stderr)
        break
else:
    raise RuntimeError("No iPhone simulator installed")')
# Start the server before simulator boot, when the runner still has spare CPU.
echo "Starting the loopback video server"
python3 -u apps/ios/ci/test-video.py "$work/TestVideo.h" &
video_server=$!
trap 'kill "$video_server" 2>/dev/null || true; if [[ -d "$work/Touch.xcresult" ]]; then xcrun xcresulttool export attachments --path "$work/Touch.xcresult" --output-path captures; fi' EXIT
xcrun simctl bootstatus "$device" -b
for i in {1..90}; do
  if [[ -s "$work/TestVideo.h" ]]; then break; fi
  kill -0 "$video_server" || { echo "Video server exited during startup" >&2; exit 1; }
  sleep 1
done
test -s "$work/TestVideo.h" || { echo "Video server never became ready" >&2; exit 1; }
echo "Running iPhone tests with the loopback video server"
xcodebuild "${project[@]}" HEADER_SEARCH_PATHS='$(inherited) '"$work" -configuration Debug -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$work/simulator" \
  -parallel-testing-enabled NO -resultBundlePath "$work/Touch.xcresult" test
