#!/bin/bash
# Full iOS build: project → simulator build + demo screenshots → unsigned IPA.
# Used by GitHub Actions and Codemagic alike.
set -uo pipefail
brew install xcodegen >/dev/null 2>&1 || true
# newest Xcode on the runner (Xcode 26 = iOS 26 SDK = Liquid Glass)
ls -d /Applications/Xcode*.app
X=$(ls -d /Applications/Xcode_26*.app 2>/dev/null | sort -V | tail -1)
[ -n "$X" ] && sudo xcode-select -s "$X"
xcodegen generate || exit 1
xcodebuild -version

xcodebuild -project Tovibe.xcodeproj -scheme Tovibe -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/sim CODE_SIGNING_ALLOWED=NO build > sim.log 2>&1
grep -E "error:" sim.log | sort -u | head -60
test -d build/sim/Build/Products/Debug-iphonesimulator/Tovibe.app || { echo "SIMULATOR BUILD FAILED"; exit 1; }

# simulator + screenshots only when asked ("[shots]" in the commit message): saves ~6 min
if [ "${SHOTS:-1}" = "1" ]; then
UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
import re
def ver(k):
    m=re.search(r'iOS-(\d+)-(\d+)', k); return (int(m.group(1)), int(m.group(2))) if m else (0,0)
keys=sorted([k for k in d if 'iOS' in k and d[k]], key=ver)
c=[x for x in d[keys[-1]] if x['name'].startswith('iPhone') and 'Pro' in x['name']] or d[keys[-1]]
print(c[0]['udid'])")
echo "simulator runtime: $(xcrun simctl list runtimes | grep iOS | tail -1)"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$UDID" build/sim/Build/Products/Debug-iphonesimulator/Tovibe.app
mkdir -p shots
for s in pair home library search now lyrics eq; do
  xcrun simctl launch --terminate-running-process "$UDID" app.tovibe.player -demo 1 -screen "$s"
  sleep 7
  xcrun simctl io "$UDID" screenshot "shots/$s.png"
done
fi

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
