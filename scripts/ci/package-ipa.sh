#!/usr/bin/env bash
set -euo pipefail
source scripts/ci/toolchain.env
app=$1
build=$2
[[ $app = */Release-appletvos/SportsDeck.app && -x $app/SportsDeck ]]
stage=$(mktemp -d)
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/SportsDeck.app"
mkdir out
ipa="$PWD/out/SportsDeck-$VERSION-$(git rev-parse HEAD | cut -c1-12)-tvos-unsigned.ipa"
(cd "$stage" && zip -qry "$ipa" Payload)
python3 scripts/ci/validate-ipa.py "$ipa" "$build" >out/inspection.json
cat out/inspection.json
uname -m >out/architecture
xcodebuild -version >out/xcode
