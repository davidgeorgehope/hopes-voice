#!/bin/bash
# Runs the shared behavior spec (tests/shared/behavior-spec.json) on one platform, then judges it with check.py.
#   tests/shared/run.sh ios [OUT]       iOS simulator (HV_SHARED_SIM_UDID, or a "HV-shared iPhone" sim it creates)
#   tests/shared/run.sh android [OUT]   the attached emulator/device (ANDROID_SERIAL picks one); needs ANDROID_HOME
# Exit: check.py's (0 pass, 1 spec failures), 2 when the run itself could not happen.
set -u
P=${1:?ios or android}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${2:-${TMPDIR:-/tmp}/hv-shared-spec}/$P
SPEC=$ROOT/tests/shared/behavior-spec.json
BID=com.davidgeorgehope.hopesvoice
rm -rf "$OUT"; mkdir -p "$OUT"
SCENARIOS=$(python3 -c "import json,sys;print(' '.join(s['id'] for s in json.load(open(sys.argv[1]))['scenarios']))" "$SPEC")

case $P in
ios)
  UDID=${HV_SHARED_SIM_UDID:-$(python3 "$ROOT/tests/shared/pick-sim.py")}
  [[ -n $UDID ]] || { echo "no simulator"; exit 2; }
  xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b >/dev/null
  sh "$ROOT/ios/scripts/fetch-onnxruntime.sh" >/dev/null || { echo "fetch-onnxruntime failed"; exit 2; }
  DD=${HV_SHARED_DD:-$OUT/dd}
  PROJ=$ROOT/ios/BestWishes/BestWishes.xcodeproj
  xcodebuild build-for-testing -project "$PROJ" -scheme BestWishes -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$DD" > "$OUT/build.log" 2>&1 || { tail -30 "$OUT/build.log"; exit 2; }
  for S in $SCENARIOS; do
    xcrun simctl uninstall "$UDID" $BID 2>/dev/null
    TEST_RUNNER_HV_SHARED_SPEC=$SPEC TEST_RUNNER_HV_SHARED_SCENARIO=$S TEST_RUNNER_HV_SHARED_OUT=$OUT/$S.json \
      xcodebuild test-without-building -project "$PROJ" -scheme BestWishes -destination "platform=iOS Simulator,id=$UDID" \
      -derivedDataPath "$DD" -only-testing:BestWishesUITests/SharedSpecUITests > "$OUT/$S.log" 2>&1
    echo "ios $S: $(grep -E '\*\* TEST' "$OUT/$S.log" | tail -1)"
    C=$(xcrun simctl get_app_container "$UDID" $BID data 2>/dev/null)
    [[ -n $C && -f $C/Documents/speak.log ]] && cp "$C/Documents/speak.log" "$OUT/$S.speak.log"
  done
  ;;
android)
  : "${ANDROID_HOME:?set ANDROID_HOME}"
  ADB=$ANDROID_HOME/platform-tools/adb; [[ -x $ADB ]] || ADB=adb
  [[ $($ADB get-state 2>/dev/null) == device ]] || { echo "no Android device or emulator attached"; exit 2; }
  (cd "$ROOT/android" && ./gradlew --console=plain -q installDebug installDebugAndroidTest) > "$OUT/build.log" 2>&1 || { tail -30 "$OUT/build.log"; exit 2; }
  $ADB shell am instrument -w -e class $BID.SharedSpecTest $BID.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument.log" 2>&1
  echo "android: $(grep -E '^OK|FAILURES|Process crashed' "$OUT/instrument.log" | head -1)"
  FILES=/sdcard/Android/data/$BID/files
  for S in $SCENARIOS; do $ADB pull "$FILES/shared-spec/$S.json" "$OUT/$S.json" >/dev/null 2>&1; done
  $ADB pull "$FILES/speak.log" "$OUT/speak.log" >/dev/null 2>&1
  ;;
*) echo "usage: $0 ios|android [OUT]"; exit 2 ;;
esac
python3 "$ROOT/tests/shared/check.py" "$P" "$OUT"
