#!/bin/zsh
# Behavior gate on a physical device, using a separate ".launchcheck" copy (Release build) so a TestFlight / App Store
# install and its data are never touched. Same BehaviorGateUITests script as the simulator gate; the board and its
# pictures are pushed into the copy's Documents folder, speak.log is pulled for spoken.txt, and the screenshots are
# exported from the result bundle. Output layout matches behavior-gate.sh so behavior-compare.sh works on it.
# usage: ios/scripts/behavior-gate-device.sh DEVICE_UDID OUT_DIR [PROJECT_DIR] [TEAM_ID]
set -u
UDID=$1; OUT=$2; HERE=${0:A:h}; PROJ=${3:-$HERE/../BestWishes}; TEAM=${4:-4P2629648N}
BID=com.davidgeorgehope.hopesvoice.launchcheck
DD=$OUT/dd; mkdir -p $OUT; rm -rf $OUT/shots $OUT/gate.xcresult $OUT/attachments
BOARDDIR=~/workspace/aac-tools/perfboard-gate
[[ -f $BOARDDIR/perf.bestwishes.json ]] || PERF_HOME_WORDS=0 swift $HERE/make-perf-board.swift $BOARDDIR >/dev/null
cat > $OUT/runner.xcconfig <<CFG
BW_ID_BestWishes = $BID
BW_ID_BestWishesTests = $BID.tests
BW_ID_BestWishesUITests = $BID.uitests
PRODUCT_BUNDLE_IDENTIFIER = \$(BW_ID_\$(TARGET_NAME))
INFOPLIST_KEY_CFBundleDisplayName = HV FAST
CFG
if [[ "$(plutil -extract CFBundleDisplayName raw $DD/Build/Products/Release-iphoneos/BestWishes.app/Info.plist 2>/dev/null)" != "HV FAST" ]]; then
  (cd $PROJ && xcodebuild build-for-testing -project BestWishes.xcodeproj -scheme BestWishes -configuration Release \
    ENABLE_TESTABILITY=YES DEVELOPMENT_TEAM=$TEAM -xcconfig $OUT/runner.xcconfig -destination generic/platform=iOS \
    -allowProvisioningUpdates -derivedDataPath $DD > $OUT/build.log 2>&1) || { echo "BUILD FAILED (see $OUT/build.log)"; exit 2; }
fi
RUN=$(ls $DD/Build/Products/BestWishes_*.xctestrun | head -1); TR=${RUN:h}/gate.xctestrun
GATE_ONLY=${GATE_ONLY:-BehaviorGateUITests} python3 - "$RUN" "$TR" <<'PY'
import plistlib, sys, os
p = plistlib.load(open(sys.argv[1], "rb"))
def strip(t):
    app = t["UITargetAppPath"].replace("__TESTROOT__", os.path.dirname(sys.argv[1]))
    bid = plistlib.load(open(app + "/Info.plist", "rb"))["CFBundleIdentifier"]
    assert bid.endswith(".launchcheck"), f"target app is {bid}, refusing"
    nm = plistlib.load(open(app + "/Info.plist", "rb")).get("CFBundleDisplayName")
    assert nm == "HV FAST", f"test copy display name is {nm!r}, must be HV FAST (rebuild without the stale DerivedData)"
    env = t.setdefault("EnvironmentVariables", {})
    env["HV_BEHAVIOR_GATE"] = "1"; env["HV_GATE_BOARD"] = "perfboard-gate/perf.bestwishes.json"; env["HV_GATE_IMPORT_WAIT"] = "8"
    t["OnlyTestIdentifiers"] = [os.environ["GATE_ONLY"]]
if "TestConfigurations" in p:
    for cfg in p["TestConfigurations"]:
        cfg["TestTargets"] = [t for t in cfg["TestTargets"] if t.get("BlueprintName") == "BestWishesUITests"]
        for t in cfg["TestTargets"]: strip(t)
else:
    for k in [k for k in p if not k.startswith("__") and k != "BestWishesUITests"]: del p[k]
    strip(p["BestWishesUITests"])
plistlib.dump(p, open(sys.argv[2], "wb"))
PY
for b in $BID.uitests.xctrunner $BID; do xcrun devicectl device uninstall app --device $UDID $b >/dev/null 2>&1; done
xcrun devicectl device install app --device $UDID $DD/Build/Products/Release-iphoneos/BestWishes.app >/dev/null 2>&1 || { echo "install failed"; exit 2; }
xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID \
  --source $BOARDDIR/perf.bestwishes.json --destination Documents/perfboard-gate/perf.bestwishes.json >/dev/null 2>&1 || echo "board copy failed"
xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID \
  --source $BOARDDIR/generated --destination Documents/perfboard-gate/generated >/dev/null 2>&1 || echo "picture copy failed"
xcodebuild test-without-building -xctestrun $TR -destination id=$UDID -resultBundlePath $OUT/gate.xcresult > $OUT/gate.log 2>&1
echo "xcodebuild: $(grep -E '\*\* TEST' $OUT/gate.log | tail -1)"
rm -f $OUT/speak.log
xcrun devicectl device copy from --device $UDID --domain-type appDataContainer --domain-identifier $BID \
  --source Documents/speak.log --destination $OUT/speak.log >/dev/null 2>&1
sed -E 's/^Hope.s Voice: //; s/ audio=[^ ]*//; /^perf /d; s#/[^ ]*/(Application Support|assets)/#…/#g' $OUT/speak.log > $OUT/spoken.txt
xcrun xcresulttool export attachments --path $OUT/gate.xcresult --output-path $OUT/attachments >/dev/null 2>&1
mkdir -p $OUT/shots
python3 - "$OUT" <<'PY'
import json, os, shutil, sys
out = sys.argv[1]; m = json.load(open(f"{out}/attachments/manifest.json"))
n = 0
for test in m:
    tname = test["testIdentifier"].split("/")[-1].replace("()", "")
    for a in test.get("attachments", []):
        if a["exportedFileName"].endswith(".mp4") or a["suggestedHumanReadableName"].startswith("Screen Recording"): continue
        human = a["suggestedHumanReadableName"]
        step, _, rest = human.partition("-"); rest = rest.rsplit("_", 2)[0] if rest.count("_") >= 2 else rest
        dst = f"{out}/shots/{tname}-{step}-{rest}.png"
        shutil.copy(f"{out}/attachments/{a['exportedFileName']}", dst); n += 1
print(f"exported {n} screenshots")
PY
xcrun xcresulttool get test-results tests --path $OUT/gate.xcresult 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin); rows=[]
def walk(n):
    if n.get('nodeType')=='Test Case': rows.append(n.get('result','?')+' '+n['name'])
    for c in n.get('children',[]): walk(c)
for t in d['testNodes']: walk(t)
print('\n'.join(sorted(rows)))" > $OUT/results.txt
echo "$(grep -c '^Passed' $OUT/results.txt) passed, $(grep -c '^Failed' $OUT/results.txt) failed"
echo "shots: $(ls $OUT/shots | wc -l), spoken lines: $(wc -l < $OUT/spoken.txt)"
[[ -n ${KEEP:-} ]] || for b in $BID.uitests.xctrunner $BID; do xcrun devicectl device uninstall app --device $UDID $b >/dev/null 2>&1 && echo "uninstalled $b"; done
