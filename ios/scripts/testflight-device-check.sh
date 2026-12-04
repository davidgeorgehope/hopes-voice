#!/bin/zsh
# Exercise the Hope's Voice build already installed on a device (TestFlight / App Store)
# without replacing it. The UI test runner is built under separate ".launchcheck" bundle
# IDs; XCTest also installs its own ".launchcheck" copy as the nominal target app, but the test
# drives the real app by bundle ID, so nothing is installed over the real app.
# usage: ios/scripts/testflight-device-check.sh DEVICE_UDID EXPECTED_BUILD OUT_DIR [TEAM_ID]
set -u
export PATH=$PATH:/opt/homebrew/bin  # idevicecrashreport
UDID=$1; EXPECT=$2; OUT=$3; TEAM=${4:-4P2629648N}
BID=com.davidgeorgehope.hopesvoice
HERE=${0:A:h}; PROJ=$HERE/../BestWishes
DD=$OUT/dd; mkdir -p $OUT

app_state() {  # prints "version(build) dev=<builtByDeveloper>" for the real app
  xcrun devicectl device info apps --device $UDID --json-output $OUT/apps.json >/dev/null 2>&1
  python3 - "$OUT/apps.json" "$BID" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for a in d["result"]["apps"]:
    if a.get("bundleIdentifier") == sys.argv[2]:
        print(f'{a.get("version")}({a.get("bundleVersion")}) dev={a.get("builtByDeveloper")}')
PY
}
check_intact() {  # build number from devicectl; TestFlight origin from the home screen "Beta" badge
  # (devicectl's builtByDeveloper flag stays true after a TestFlight install, so it can't be used).
  local s; s=$(app_state); echo "[$1] installed $BID: $s"
  [[ $s == *"($EXPECT)"* ]] || { echo "STOP: installed app is not build $EXPECT"; exit 3; }
  $HERE/drive-device-app.sh $UDID com.apple.springboard "" $OUT beta-$1 >/dev/null 2>&1
  if grep -q "label: 'Hope's Voice', value: Beta" $OUT/shots-beta-$1/*.txt 2>/dev/null; then
    echo "[$1] home screen shows Hope's Voice as Beta (TestFlight)"
  else
    echo "STOP: home screen does not show Hope's Voice as a TestFlight Beta"; exit 3
  fi
}

cat > $OUT/runner.xcconfig <<CFG
BW_ID_BestWishes = $BID.launchcheck
BW_ID_BestWishesTests = $BID.launchcheck.tests
BW_ID_BestWishesUITests = $BID.launchcheck.uitests
PRODUCT_BUNDLE_IDENTIFIER = \$(BW_ID_\$(TARGET_NAME))
CFG
ls $DD/Build/Products/*.xctestrun >/dev/null 2>&1 || (cd $PROJ && xcodebuild build-for-testing -project BestWishes.xcodeproj -scheme BestWishes \
  -configuration Release ENABLE_TESTABILITY=YES DEVELOPMENT_TEAM=$TEAM -xcconfig $OUT/runner.xcconfig \
  -destination generic/platform=iOS -allowProvisioningUpdates -derivedDataPath $DD > $OUT/build.log 2>&1) \
  || { echo "BUILD FAILED (see $OUT/build.log)"; exit 2; }

check_intact before

RUN=$(ls $DD/Build/Products/BestWishes_*.xctestrun | head -1); TR=${RUN:h}/installed-only.xctestrun
python3 - "$RUN" "$TR" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
def strip(t):
    # XCTest insists on a target app; it must be the separate .launchcheck copy, never the real app.
    import os
    app = t["UITargetAppPath"].replace("__TESTROOT__", os.path.dirname(sys.argv[1]))
    bid = plistlib.load(open(app + "/Info.plist", "rb"))["CFBundleIdentifier"]
    assert bid.endswith(".launchcheck"), f"target app is {bid}, refusing"
    t.setdefault("EnvironmentVariables", {})["HV_INSTALLED_APP_CHECK"] = "1"
    t["OnlyTestIdentifiers"] = ["InstalledAppCheckUITests/testInstalledAppScenario"]
if "TestConfigurations" in p:  # format 2
    for cfg in p["TestConfigurations"]:
        cfg["TestTargets"] = [t for t in cfg["TestTargets"] if t.get("BlueprintName") == "BestWishesUITests"]
        for t in cfg["TestTargets"]: strip(t)
else:  # format 1: one top-level entry per test target
    for k in [k for k in p if not k.startswith("__") and k != "BestWishesUITests"]: del p[k]
    strip(p["BestWishesUITests"])
plistlib.dump(p, open(sys.argv[2], "wb"))
PY

rm -rf $OUT/ui.xcresult
xcodebuild test-without-building -xctestrun $TR -destination id=$UDID \
  -resultBundlePath $OUT/ui.xcresult > $OUT/ui.log 2>&1
echo "UI: $(grep -E '\*\* TEST' $OUT/ui.log | tail -1)"; grep -E "Test Case.*(passed|failed)|error:" $OUT/ui.log | cut -c1-240
check_intact after

xcrun xcresulttool export attachments --path $OUT/ui.xcresult --output-path $OUT/shots >/dev/null 2>&1
mkdir -p $OUT/crash; idevicecrashreport -k -u $UDID $OUT/crash >/dev/null 2>&1
echo "crash logs: $(ls $OUT/crash | grep -iE 'BestWishes|Hope' | tr '\n' ' ')"
for b in $BID.launchcheck.uitests.xctrunner $BID.launchcheck; do
  xcrun devicectl device uninstall app --device $UDID $b >/dev/null 2>&1 && echo "uninstalled $b"
done
echo "[cleanup] installed $BID: $(app_state)"
