#!/bin/zsh
# Instruments trace of the rapid-burst repro (issue #148) on a device, using the .launchcheck copy only.
# Needs a Release build from perf-device.sh (its OUT_DIR/dd). No UI test is involved: the app drives the burst
# itself (-PerfBurst), so xctrace can launch it directly and record from the first frame.
# usage: profile-burst-device.sh DEVICE_UDID PERF_DEVICE_OUT_DIR TRACE_OUT [ROUNDS] [TEMPLATE] [SECONDS]
set -u
UDID=$1; BUILD=$2; OUT=$3; ROUNDS=${4:-6}; TEMPLATE=${5:-Time Profiler}; SECS=${6:-24}
BID=com.davidgeorgehope.hopesvoice.launchcheck
HERE=${0:A:h}; APP=$BUILD/dd/Build/Products/Release-iphoneos/BestWishes.app
BOARD=${PERF_BOARD_DIR:-~/workspace/aac-tools/perfboard}
[[ -d $APP ]] || { echo "no build at $APP"; exit 2; }
plutil -extract CFBundleIdentifier raw $APP/Info.plist | grep -q launchcheck$ || { echo "refusing: not the launchcheck copy"; exit 2; }
xcrun devicectl device install app --device $UDID $APP >/dev/null 2>&1 || { echo "install failed"; exit 2; }
xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID --source $BOARD/perf.bestwishes.json --destination Documents/perfboard/perf.bestwishes.json >/dev/null 2>&1
xcrun devicectl device copy to --device $UDID --domain-type appDataContainer --domain-identifier $BID --source $BOARD/generated --destination Documents/perfboard/generated >/dev/null 2>&1
xcrun devicectl device process launch --device $UDID --terminate-existing $BID -- -KidMode -ImportBoard perfboard/perf.bestwishes.json >/dev/null 2>&1
sleep 25
xcrun devicectl device process launch --device $UDID --terminate-existing $BID -- -KidMode >/dev/null 2>&1; sleep 3
mkdir -p $OUT; rm -rf $OUT/burst.trace
xcrun xctrace record --template "$TEMPLATE" --device $UDID --time-limit ${SECS}s --output $OUT/burst.trace \
  --launch -- $BID -KidMode -PerfHangWatch -PerfBurst $ROUNDS > $OUT/xctrace.out 2>&1
tail -3 $OUT/xctrace.out
rm -f $OUT/speak.log
xcrun devicectl device copy from --device $UDID --domain-type appDataContainer --domain-identifier $BID --source Documents/speak.log --destination $OUT/speak.log >/dev/null 2>&1
python3 $HERE/perf-report.py --burst $OUT/speak.log
xcrun devicectl device uninstall app --device $UDID $BID >/dev/null 2>&1 && echo "uninstalled $BID"
