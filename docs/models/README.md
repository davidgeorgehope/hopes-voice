# Models

Small TLA+ models of the app's core state machines, checked with TLC, so stability bugs show up as counterexamples
instead of crashes on a device. Each model's header says which Swift it maps to and what it leaves out.

| Model | What it checks |
| --- | --- |
| `navigation` | Home, folder path and Back, paged and flat boards, refresh, relaunch (`navigation.chart.mmd`) |
| `speech` | Sentence strip and speech queue: no stale, dropped or duplicated words; the queue never sticks |
| `edit` | Edit mode and use mode: caregiver-only screens never show in kid mode |
| `board` | First launch, unreadable saved copies, interrupted imports, backgrounding |

```sh
scripts/check-models.sh             # every model keeps its rules (CI: .github/workflows/models.yml)
scripts/check-models.sh navigation  # one model
scripts/check-models.sh --mutants   # every model can still fail: each file in mutants/ puts an old bug back
STATECHART=/path/to/statechart scripts/model-charts.sh   # redraw the *.chart.mmd files (pstack statechart skill)
```

Needs Java 11+; the script downloads and checks `tla2tools.jar` on first run.

When a rule breaks: replay the counterexample against the real app as a failing test, file an issue, fix the Swift, then
update the model to the fixed behavior and add the old behavior to `mutants/` so it stays caught.

`speech-window.cfg` models a timing window that is not confirmed (#154). It is expected to fail and is not run by CI.
