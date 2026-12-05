#!/bin/zsh
# Measure how fast Hope's Voice answers touches on a physical device, using a separate
# ".launchcheck" copy (Release build) so a TestFlight / App Store install is never replaced.
# Drives PerfDriveUITests, pulls the app's speak.log, and prints ios/scripts/perf-report.py output.
# usage: ios/scripts/perf-device.sh DEVICE_UDID OUT_DIR [ROUNDS] [TEAM_ID] [starter|large]
#   large = also push a synthetic 663-button board (folders) into the .launchcheck copy and drive folder open/back/home
set -u
UDID=$1; OUT=$2; ROUNDS=${3:-3}; TEAM=${4:-4P2629648N}; SCEN=${5:-starter}
BID=com.davidgeorgehope.hopesvoice
HERE=${0:A:h}; PROJ=$HERE/../BestWishes
DD=$OUT/dd; mkdir -p $OUT

cat > $OUT/runner.xcconfig <<CFG
BW_ID_BestWishes = $BID.launchcheck
BW_ID_BestWishesTests = $BID.launchcheck.tests
BW_ID_BestWishesUITests = $BID.launchcheck.uitests
PRODUCT_BUNDLE_IDENTIFIER = \$(BW_ID_\$(TARGET_NAME))
INFOPLIST_KEY_CFBundleDisplayName = HV FAST
CFG
(cd $PROJ && xcodebuild build-for-testing -project BestWishes.xcodeproj -scheme BestWishes \
  -configuration Release ENABLE_TESTABILITY=YES DEVELOPMENT_TEAM=$TEAM -xcconfig $OUT/runner.xcconfig \
  -destination generic/platform=iOS -allowProvisioningUpdates -derivedDataPath $DD > $OUT/build.log 2>&1) \
  || { echo "BUILD FAILED (see $OUT/build.log)"; exit 2; }

RUN=$(ls $DD/Build/Products/BestWishes_*.xctestrun | head -1); TR=${RUN:h}/perf.xctestrun
python3 - "$RUN" "$TR" "$ROUNDS" "$SCEN" <<'PY'
import plistlib, sys, os
p = plistlib.load(open(sys.argv[1], "rb"))
def strip(t):
    app = t["UITargetAppPath"].replace("__TESTROOT__", os.path.dirname(sys.argv[1]))
    bid = plistlib.load(open(app + "/Info.plist", "rb"))["CFBundleIdentifier"]
    assert bid.endswith(".launchcheck"), f"target app is {bid}, refusing"
    nm = plistlib.load(open(app + "/Info.plist", "rb")).get("CFBundleDisplayName")
    assert nm == "HV FAST", f"test copy display name is {nm!r}, must be HV FAST (rebuild without the stale DerivedData)"
    env = t.setdefault("EnvironmentVariables", {})
    env["HV_PERF_DRIVE"] = "1"; env["HV_PERF_ROUNDS"] = sys.argv[3]; env["HV_PERF_SCENARIO"] = sys.argv[4]
    t["OnlyTestIdentifiers"] = [os.environ.get("PERF_TESTID", "PerfDriveUITests/testFirstTapsAndNavigation")]
    for kv in filter(None, os.environ.get("PERF_ENV", "").split(",")):
        k, v = kv.split("=", 1); env[k] = v
if "TestConfigurations" in p:
    for cfg in p["TestConfigurations"]:
        cfg["TestTargets"] = [t for t in cfg["TestTargets"] if t.get("BlueprintName") == "BestWishesUITests"]
        for t in cfg["TestTargets"]: strip(t)
else:
    for k in [k for k in p if not k.startswith("__") and k != "BestWishesUITests"]: del p[k]
    strip(p["BestWishesUITests"])
plistlib.dump(p, open(sys.argv[2], "wb"))
PY
rm -rf $OUT/ui.xcresult
if [[ $SCEN == large ]]; then
  BOARDDIR=${PERF_BOARD_DIR:-~/workspace/aac-tools/perfboard}; BOARD=$BOARDDIR/perf.bestwishes.json
  [[ -f $BOARD ]] || swift $HERE/make-perf-board.swift $BOARDDIR >/dev/null
  xcrun devicectl device install app --device $UDID $DD/Build/Products/Release-iphoneos/BestWishes.app >/dev/null 2>&1
  xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID.launchcheck \
    --source $BOARD --destination Documents/perfboard/perf.bestwishes.json >/dev/null 2>&1 || echo "board copy failed"
  xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID.launchcheck \
    --source ${BOARD:h}/generated --destination Documents/perfboard/generated >/dev/null 2>&1 || echo "picture copy failed"
fi
xcodebuild test-without-building -xctestrun $TR -destination id=$UDID -resultBundlePath $OUT/ui.xcresult > $OUT/ui.log 2>&1
echo "UI: $(grep -E '\*\* TEST' $OUT/ui.log | tail -1)"
rm -f $OUT/speak.log
xcrun devicectl device copy from --device $UDID --domain-type appDataContainer \
  --domain-identifier $BID.launchcheck --source Documents/speak.log --destination $OUT/speak.log >/dev/null 2>&1
python3 $HERE/perf-report.py ${=REPORT_ARGS:-} $OUT/speak.log
for b in $BID.launchcheck.uitests.xctrunner $BID.launchcheck; do
  xcrun devicectl device uninstall app --device $UDID $b >/dev/null 2>&1 && echo "uninstalled $b"
done
