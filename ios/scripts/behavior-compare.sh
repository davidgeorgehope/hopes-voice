#!/bin/zsh
# usage: behavior-compare.sh BEFORE_DIR AFTER_DIR  -> exit 0 only if spoken strings match and every screenshot is pixel-identical
B=$1; A=$2; bad=0
if diff -q $B/spoken.txt $A/spoken.txt >/dev/null; then echo "spoken output: identical ($(wc -l < $A/spoken.txt) lines)"; else echo "spoken output DIFFERS:"; diff $B/spoken.txt $A/spoken.txt | head -20; bad=1; fi
for f in $B/shots/*.png; do
  n=${f:t}
  if [[ ! -f $A/shots/$n ]]; then echo "missing screenshot $n"; bad=1
  elif ! cmp -s $f $A/shots/$n; then
    python3 - "$f" "$A/shots/$n" <<'PY'
import subprocess, sys
r = subprocess.run(["cmp", "-l", sys.argv[1], sys.argv[2]], capture_output=True, text=True).stdout.count("\n")
print(f"screenshot differs: {sys.argv[1].split('/')[-1]} ({r} bytes differ)")
PY
    bad=1
  fi
done
echo "screenshots compared: $(ls $B/shots | wc -l)"
exit $bad
