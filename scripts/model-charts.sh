#!/usr/bin/env bash
# Redraw docs/models/NAME.chart.mmd from each model's small chart config (NAME-chart.cfg) and view (NAME.view.mjs).
# Needs pstack's statechart skill: STATECHART=/path/to/skills/statechart/scripts/statechart (Node 22+, Java 11+; TLA2TOOLS/JAVA as in check-models.sh).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
models="$root/docs/models"
: "${STATECHART:?set STATECHART to the path of the statechart skill script scripts/statechart}"
for view in "$models"/*.view.mjs; do
  name="$(basename "$view" .view.mjs)"
  out="$(mktemp -d)/chart"
  (cd "$models" && "$STATECHART" "$name.tla" --config "$name-chart.cfg" --view "$name.view.mjs" --out "$out")
  [ -f "$out/chart.mmd" ] || { echo "model-charts: $name drew no chart (see $out/report.md)" >&2; exit 1; }
  cp "$out/chart.mmd" "$models/$name.chart.mmd"
  echo "drew $name.chart.mmd"
done
