#!/bin/zsh
# Behavior gate for speed work (zero functional change). Runs BehaviorGateUITests plus the existing
# UI and unit tests that protect behavior, on a simulator, from a fresh install, and collects:
#   OUT/shots/*.png   one screenshot per scripted step
#   OUT/spoken.txt    every spoken string and route, from the app's speak.log, timings removed
#   OUT/results.txt   pass/fail of each test
# usage: ios/scripts/behavior-gate.sh SIM_UDID PROJECT_DIR OUT_DIR [gate|full]
#   gate = BehaviorGateUITests only (about 4 min); full = every unit test and every UI test that works offline.
set -u
SIM=$1; PROJ=$2; OUT=$3; MODE=${4:-gate}
BID=com.davidgeorgehope.hopesvoice
HERE=${0:A:h}; DD=${GATE_DD:-$OUT/dd}; mkdir -p $OUT; rm -rf $OUT/shots $OUT/gate.xcresult
BOARD=~/workspace/aac-tools/perfboard-gate/perf.bestwishes.json
[[ -f $BOARD ]] || PERF_HOME_WORDS=0 swift $HERE/make-perf-board.swift ~/workspace/aac-tools/perfboard-gate >/dev/null
xcrun simctl boot $SIM 2>/dev/null; xcrun simctl bootstatus $SIM -b >/dev/null
xcrun simctl uninstall $SIM $BID 2>/dev/null
# freeze the status bar so screenshots are comparable run to run
xcrun simctl status_bar $SIM override --time 9:41 --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 --dataNetwork wifi 2>/dev/null
ONLY=(-only-testing:BestWishesUITests/BehaviorGateUITests)
if [[ $MODE == full ]]; then ONLY=(-skip-testing:BestWishesUITests/PerfDriveUITests -skip-testing:BestWishesUITests/InstalledAppCheckUITests -skip-testing:BestWishesUITests/SystemAppDriverUITests -skip-testing:BestWishesUITests/PhotoSyncE2EUITests -skip-testing:BestWishesUITests/RealPhotoUITests); fi
TEST_RUNNER_HV_BEHAVIOR_GATE=1 TEST_RUNNER_HV_GATE_BOARD=$BOARD TEST_RUNNER_HV_GATE_OUT=$OUT/shots \
  xcodebuild test -parallel-testing-enabled NO -project $PROJ/BestWishes.xcodeproj -scheme BestWishes \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath $DD -resultBundlePath $OUT/gate.xcresult "${ONLY[@]}" > $OUT/gate.log 2>&1
echo "xcodebuild: $(grep -E '\*\* TEST' $OUT/gate.log | tail -1)"
xcrun xcresulttool get test-results tests --path $OUT/gate.xcresult 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin); rows=[]
def walk(n):
    if n.get('nodeType')=='Test Case': rows.append(n.get('result','?')+' '+n['name'])
    for c in n.get('children',[]): walk(c)
for t in d['testNodes']: walk(t)
print('\n'.join(sorted(rows)))" > $OUT/results.txt
echo "$(grep -c '^Passed' $OUT/results.txt) passed, $(grep -c '^Failed' $OUT/results.txt) failed, $(grep -c '^Skipped' $OUT/results.txt) skipped"
echo "screenshots: $(ls $OUT/shots 2>/dev/null | wc -l)"
C=$(xcrun simctl get_app_container $SIM $BID data 2>/dev/null)
[[ -n $C && -f $C/Documents/speak.log ]] && sed -E 's/^Hope.s Voice: //; s/ audio=[^ ]*//; /^perf /d; s#/[^ ]*/(Application Support|assets)/#…/#g' $C/Documents/speak.log > $OUT/spoken.txt
echo "shots: $(ls $OUT/shots 2>/dev/null | wc -l), spoken lines: $(wc -l < $OUT/spoken.txt 2>/dev/null)"
