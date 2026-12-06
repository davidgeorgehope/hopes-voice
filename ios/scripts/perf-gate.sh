#!/bin/zsh
# Speed-regression gate (Mac mini simulators). Usage and rules: ios/scripts/perf-gate.py; docs/RELEASE_CHECKLIST.md.
# Exit 0 PASS, 1 FAIL (slower beyond noise in two runs), 2 could not run, 3 gate files or baseline moved.
set -u
HERE=${0:A:h}
LK=${HV_PERFGATE_HOME:-~/workspace/aac-tools/perfgate}/.running
mkdir -p ${LK:h}
if ! mkdir $LK 2>/dev/null; then
  P=$(cat $LK/pid 2>/dev/null); if [[ -n $P ]] && kill -0 $P 2>/dev/null; then echo "another speed-gate run is in progress (pid $P)"; exit 2; fi
  rm -rf $LK; mkdir $LK
fi
echo $$ > $LK/pid; trap 'rm -rf $LK' EXIT
python3 $HERE/perf-gate.py "$@"
