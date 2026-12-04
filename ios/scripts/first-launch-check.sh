#!/bin/zsh
# Fresh-install cold launch of a built Hope's Voice .app on a simulator, the way App Review
# opens it: uninstall (empty container), install, launch, and check the process is still
# alive after WAIT seconds. Saves a screenshot and the app's log under OUT.
#
# usage: ios/scripts/first-launch-check.sh SIM_UDID path/to/BestWishes.app OUT_DIR [WAIT]
set -u
SIM=$1; APP=$2; OUT=$3; WAIT=${4:-30}
BID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null; xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl terminate "$SIM" "$BID" 2>/dev/null; xcrun simctl uninstall "$SIM" "$BID"
xcrun simctl install "$SIM" "$APP" || exit 2
xcrun simctl spawn "$SIM" log stream --style compact --predicate 'process == "BestWishes"' > "$OUT/log.txt" 2>&1 &
LOGGER=$!
sleep 1
PID=$(xcrun simctl launch "$SIM" "$BID" | awk -F': ' '{print $2}')
STATUS="ALIVE after ${WAIT}s"
for i in $(seq 1 "$WAIT"); do
  sleep 1
  kill -0 "$PID" 2>/dev/null || { STATUS="DIED after ${i}s"; break; }
done
xcrun simctl io "$SIM" screenshot "$OUT/first-launch.png" >/dev/null 2>&1
kill "$LOGGER" 2>/dev/null
echo "$STATUS"
[[ $STATUS == ALIVE* ]]
