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

## Trace conformance

TLC also drives the real apps. `traces/NAME_trace.tla` is a slice of a model that records each step's action in `act`;
`scripts/model-traces.py` runs TLC over its whole state graph and writes `traces/NAME.json`, one trace per transition
(the shortest way to it, then that step). The iOS unit tests (`BestWishesTests/ModelTraceConformanceTests.swift`) and
the Android unit tests (`ModelTraceConformanceTest.kt`) replay every trace against `CardStore` and `BoardSession` and
check the real state against the model after every step.

| Trace | Replayed actions | Checked after every step |
| --- | --- | --- |
| `navigation` | OpenFolder (tap the folder cell), AfterWordOpen / GoHome / GoBack (after-word jumps), ButtonBack, ButtonHome, Relaunch | folder path, saved folder path, open board, Back enabled |
| `speech` | TapWord, Backspace, Clear, Speak, under each Speak on tap / Clear after speak setting | strip words and chip identities, what speech was asked to say |

```sh
scripts/model-traces.py          # regenerate traces/*.json after changing a model or a *_trace.tla
scripts/model-traces.py --check  # CI: the committed traces are what TLC generates
```

Known gap, encoded in `ModelTraceConformanceTest.kt` (`androidRestoredPath`): on relaunch Android reopens a saved stop only
when it is a folder cell on the board before it (or a stop it already reopened), so a path an after-word jump made is cut
short. iOS keeps every stop that still exists, as the model does.

When a rule breaks: replay the counterexample against the real app as a failing test, file an issue, fix the Swift, then
update the model to the fixed behavior and add the old behavior to `mutants/` so it stays caught.

`speech-window.cfg` models a timing window that is not confirmed (#154). It is expected to fail and is not run by CI.
