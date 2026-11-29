#!/bin/bash
# Full iOS build: project → simulator build + demo screenshots → unsigned IPA.
# Used by GitHub Actions and Codemagic alike.
set -uo pipefail
brew install xcodegen >/dev/null 2>&1 || true
xcodegen generate || exit 1
xcodebuild -version

xcodebuild -project Tovibe.xcodeproj -scheme Tovibe -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/sim CODE_SIGNING_ALLOWED=NO build > sim.log 2>&1
grep -E "error:" sim.log | sort -u | head -60
test -d build/sim/Build/Products/Debug-iphonesimulator/Tovibe.app || { echo "SIMULATOR BUILD FAILED"; exit 1; }

UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
c=[x for k,v in d.items() if 'iOS' in k for x in v if 'Pro' in x['name'] and x['name'].startswith('iPhone')]
print(c[-1]['udid'])")
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$UDID" build/sim/Build/Products/Debug-iphonesimulator/Tovibe.app
mkdir -p shots
for s in pair home library playlist search now settings; do
  xcrun simctl launch --terminate-running-process "$UDID" app.tovibe.player -demo 1 -screen "$s"
  sleep 7
  xcrun simctl io "$UDID" screenshot "shots/$s.png"
done

xcodebuild -project Tovibe.xcodeproj -scheme Tovibe -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/dev \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > dev.log 2>&1
grep -E "error:" dev.log | sort -u | head -30
test -d build/dev/Build/Products/Release-iphoneos/Tovibe.app || { echo "DEVICE BUILD FAILED"; exit 1; }
rm -rf Payload && mkdir -p Payload
cp -R build/dev/Build/Products/Release-iphoneos/Tovibe.app Payload/
zip -qry Tovibe.ipa Payload
ls -la Tovibe.ipa

# does Apple's AudioToolbox read the Opus-in-CAF the PC sends?
swift ci/caf_test.swift ci/opus_sample.caf 2>&1 | tail -3 | tee caf_test.txt || true
