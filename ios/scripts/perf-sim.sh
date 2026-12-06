#!/bin/zsh
# Measure how fast Hope's Voice answers touches on a simulator (Release build), the same drive
# and log as perf-device.sh. Scenario "starter" is the default board; "large" imports a
# 663-button synthetic board first (ios/scripts/make-perf-board.swift).
# env: PERF_TEST=BurstTapUITests REPORT_ARGS=--burst runs the rapid-burst repro (issue #148).
# env: PERF_DD=dir PERF_PREBUILT=1 reuses an existing build-for-testing (perf-gate.sh builds once per simulator).
# usage: ios/scripts/perf-sim.sh SIM_UDID PROJECT_DIR OUT_DIR [ROUNDS] [starter|large]
set -u
SIM=$1; PROJ=$2; OUT=$3; ROUNDS=${4:-5}; SCEN=${5:-starter}
BID=com.davidgeorgehope.hopesvoice
HERE=${0:A:h}; DD=${PERF_DD:-$OUT/dd}; mkdir -p $OUT
xcrun simctl boot $SIM 2>/dev/null; xcrun simctl bootstatus $SIM -b >/dev/null
[[ ${PERF_PREBUILT:-0} == 1 ]] || (cd $PROJ && xcodebuild build-for-testing -project BestWishes.xcodeproj -scheme BestWishes -configuration Release \
  ENABLE_TESTABILITY=YES -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath $DD > $OUT/build.log 2>&1) \
  || { echo "BUILD FAILED (see $OUT/build.log)"; exit 2; }
APP=$DD/Build/Products/Release-iphonesimulator/BestWishes.app
xcrun simctl uninstall $SIM $BID 2>/dev/null; xcrun simctl install $SIM $APP
if [[ $SCEN == large ]]; then
  BOARDDIR=${PERF_BOARD_DIR:-~/workspace/aac-tools/perfboard}
  [[ -d $BOARDDIR ]] || swift $HERE/make-perf-board.swift $BOARDDIR >/dev/null
  C=$(xcrun simctl get_app_container $SIM $BID data); rm -rf $C/Documents/perfboard; cp -R $BOARDDIR $C/Documents/perfboard
fi
TEST_RUNNER_HV_PERF_DRIVE=1 TEST_RUNNER_HV_PERF_ROUNDS=$ROUNDS TEST_RUNNER_HV_PERF_SCENARIO=$SCEN \
  xcodebuild test-without-building -parallel-testing-enabled NO -project $PROJ/BestWishes.xcodeproj -scheme BestWishes -configuration Release \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath $DD -only-testing:BestWishesUITests/${PERF_TEST:-PerfDriveUITests} > $OUT/ui.log 2>&1
echo "UI: $(grep -E '\*\* TEST' $OUT/ui.log | tail -1)"
C=$(xcrun simctl get_app_container $SIM $BID data); cp $C/Documents/speak.log $OUT/speak.log
python3 $HERE/perf-report.py ${=REPORT_ARGS:-} $OUT/speak.log
