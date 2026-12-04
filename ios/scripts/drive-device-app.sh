#!/bin/zsh
# Step another app on a device (e.g. TestFlight) with SystemAppDriverUITests, using the
# runner built by testflight-device-check.sh (separate .launchcheck IDs, so the real Hope's Voice
# is never replaced). testflight-device-check.sh removes the runner and .launchcheck copy. Screenshots and element trees land in OUT_DIR/shots-<tag>.
# usage: ios/scripts/drive-device-app.sh UDID BUNDLE_ID "tap:Redeem|type:CODE|tap:Next" RUN_DIR TAG [relaunch]
set -u
UDID=$1; BUNDLE=$2; STEPS=$3; OUT=$4; TAG=$5; RELAUNCH=${6:-}
RUN=$(ls $OUT/dd/Build/Products/BestWishes_*.xctestrun | head -1) || { echo "build the runner first"; exit 2; }
TR=${RUN:h}/drive.xctestrun
python3 - "$RUN" "$TR" "$BUNDLE" "$STEPS" "$RELAUNCH" <<'PY'
import plistlib, sys
src, dst, bundle, steps, relaunch = sys.argv[1:6]
p = plistlib.load(open(src, "rb"))
for k in [k for k in p if not k.startswith("__") and k != "BestWishesUITests"]: del p[k]
t = p["BestWishesUITests"]
# XCTest insists on a target app; it must be the separate .launchcheck copy, never the real app.
import os
app = t["UITargetAppPath"].replace("__TESTROOT__", os.path.dirname(src))
bid = plistlib.load(open(app + "/Info.plist", "rb"))["CFBundleIdentifier"]
assert bid.endswith(".launchcheck"), f"target app is {bid}, refusing"
t.setdefault("EnvironmentVariables", {}).update(
    {"HV_DRIVE_BUNDLE": bundle, "HV_DRIVE_STEPS": steps, "HV_DRIVE_RELAUNCH": "1" if relaunch else "0"})
t["OnlyTestIdentifiers"] = ["SystemAppDriverUITests/testDriveSystemApp"]
plistlib.dump(p, open(dst, "wb"))
PY
rm -rf $OUT/drive-$TAG.xcresult $OUT/shots-$TAG
xcodebuild test-without-building -xctestrun $TR -destination id=$UDID \
  -resultBundlePath $OUT/drive-$TAG.xcresult > $OUT/drive-$TAG.log 2>&1
grep -E "Test Case.*(passed|failed)|error:" $OUT/drive-$TAG.log | cut -c1-240
xcrun xcresulttool export attachments --path $OUT/drive-$TAG.xcresult --output-path $OUT/shots-$TAG >/dev/null 2>&1
ls $OUT/shots-$TAG | head -40
