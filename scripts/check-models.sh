#!/usr/bin/env bash
# Run TLC on every model in docs/models and fail if any rule breaks (or any model deadlocks).
#   scripts/check-models.sh            all models
#   scripts/check-models.sh navigation one model (basename without .tla)
#   scripts/check-models.sh --mutants  prove each model can fail: apply every docs/models/mutants/MODEL.NAME.sed
#                                      (the old buggy behavior) to its model and require TLC to report a broken rule
# Needs Java 11+. TLA2TOOLS=/path/tla2tools.jar and JAVA=/path/java override the defaults.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
models="$root/docs/models"
version="1.7.4"
sha256="936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/hopes-voice-tla"
jar="${TLA2TOOLS:-$cache/tla2tools-$version.jar}"
java_bin="${JAVA:-java}"

if ! command -v "$java_bin" >/dev/null 2>&1; then
  echo "check-models: Java 11+ not found (set JAVA=/path/to/java)" >&2
  exit 2
fi

if [ ! -f "$jar" ]; then
  mkdir -p "$cache"
  curl -fsSL -o "$jar.part" "https://github.com/tlaplus/tlaplus/releases/download/v$version/tla2tools.jar"
  actual="$( (sha256sum "$jar.part" 2>/dev/null || shasum -a 256 "$jar.part") | cut -d' ' -f1)"
  if [ "$actual" != "$sha256" ]; then
    rm -f "$jar.part"
    echo "check-models: tla2tools.jar checksum mismatch" >&2
    exit 2
  fi
  mv "$jar.part" "$jar"
fi

# run_tlc DIR NAME OUTFILE -> TLC exit status (DIR holds NAME.tla and NAME.cfg)
run_tlc() {
  local dir="$1" name="$2" out="$3" work status
  work="$(mktemp -d)"
  set +e
  (cd "$dir" && "$java_bin" -XX:+UseParallelGC -Djava.io.tmpdir="$work" -cp "$jar" tlc2.TLC \
      -metadir "$work/states" -workers auto -config "$name.cfg" "$name.tla") >"$out" 2>&1
  status=$?
  set -e
  rm -rf "$work"
  return "$status"
}

if [ "${1:-}" = "--mutants" ]; then
  failed=0
  count=0
  bases=()
  for f in "$models"/mutants/*.sed; do
    [ -f "$f" ] || continue
    b="$(basename "$f" .sed)"
    bases+=("${b%.cfg}")
  done
  while IFS= read -r base; do
    [ -n "$base" ] || continue
    name="${base%%.*}"
    count=$((count + 1))
    tmp="$(mktemp -d)"
    cp "$models/$name.tla" "$tmp/$name.tla"
    cp "$models/$name.cfg" "$tmp/$name.cfg"
    [ -f "$models/mutants/$base.sed" ] && sed -i.bak -f "$models/mutants/$base.sed" "$tmp/$name.tla"
    [ -f "$models/mutants/$base.cfg.sed" ] && sed -i.bak -f "$models/mutants/$base.cfg.sed" "$tmp/$name.cfg"
    if cmp -s "$models/$name.tla" "$tmp/$name.tla" && cmp -s "$models/$name.cfg" "$tmp/$name.cfg"; then
      echo "FAIL  mutant $base changes nothing in $name" >&2
      failed=1
    else
      run_tlc "$tmp" "$name" "$tmp/tlc.out" && status=0 || status=$?
      # 11 deadlock, 12 invariant broken, 13 temporal property broken
      if [ "$status" -ge 11 ] && [ "$status" -le 13 ]; then
        echo "ok    mutant $base is caught: $(grep -m1 -E 'is violated|Deadlock|Temporal properties were violated' "$tmp/tlc.out")"
      else
        echo "FAIL  mutant $base was not caught (TLC exit $status)" >&2
        failed=1
      fi
    fi
    rm -rf "$tmp"
  done < <(printf '%s\n' "${bases[@]}" | sort -u)
  [ "$count" -gt 0 ] || { echo "check-models: no mutants found" >&2; exit 2; }
  exit "$failed"
fi

if [ "$#" -gt 0 ]; then
  names=("$@")
else
  names=()
  for f in "$models"/*.tla; do names+=("$(basename "$f" .tla)"); done
fi

failed=0
for name in "${names[@]}"; do
  spec="$models/$name.tla"
  cfg="$models/$name.cfg"
  if [ ! -f "$spec" ] || [ ! -f "$cfg" ]; then
    echo "check-models: $name has no .tla and .cfg in docs/models" >&2
    failed=1
    continue
  fi
  out="$(mktemp)"
  run_tlc "$models" "$name" "$out" && status=0 || status=$?
  if [ "$status" -eq 0 ]; then
    echo "ok    $name  ($(grep -E 'distinct states found' "$out" | tail -1 | sed -E 's/^ *//'))"
  else
    echo "FAIL  $name  (TLC exit $status)"
    grep -vE '^(TLC2 Version|Running|Parsing|Semantic|Starting|Computing|Finished|Implied|Progress|Checking|Linting|The depth|[0-9]+ states generated|Worker|Computed)' "$out" | head -80
    failed=1
  fi
  rm -f "$out"
done
exit "$failed"
