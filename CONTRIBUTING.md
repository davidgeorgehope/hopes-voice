# Contributing to Hope's Voice

Thank you for helping make a free AAC app that families can actually use.

## Start with an issue

Pick an open issue, especially `good first issue`, `help wanted`, or `milestone-1`. If you want to do something that is not filed yet, open an issue first so the work stays visible.

The product brief is [`docs/REQUIREMENTS.md`](docs/REQUIREMENTS.md). The API contract is [`docs/CONTRACT.md`](docs/CONTRACT.md).

## How we merge

- Work in a branch, then open a pull request into `main`.
- Merge only when tests are green. GitHub Actions (`backend.yml`, `ios.yml`, `android.yml`, and `lint.yml`) is the merge gate on pushes to `main` and on pull requests.
- Do not leave hanging pull requests. If work is blocked, say so on the issue and close or convert the PR rather than parking it.
- Keep commits focused. Prefer small vertical slices over large mixed diffs.

## Tests

- **iOS:** `xcodebuild test -project ios/BestWishes/BestWishes.xcodeproj -scheme BestWishes -destination 'platform=iOS Simulator,name=iPad (A16)'` (adjust the simulator name if needed).
- **Backend:** `cd backend && pip install -r requirements.txt pytest && pytest`. xAI is mocked; do not set `XAI_API_KEY`.
- **Android:** `cd android && ./gradlew testDebugUnitTest assembleDebug` (JDK 17+ and an Android SDK with platform 35). Unit tests run on the JVM; they do not need an emulator. See [`docs/ANDROID.md`](docs/ANDROID.md).
- **Lint (all platforms):** `scripts/lint.sh [swift|kotlin|python]` runs what the `lint` workflow runs: SwiftLint (`ios/.swiftlint.yml`), ktlint (`android/.editorconfig`) and detekt (`android/config/detekt.yml`, with `detekt-baseline.xml` freezing 16 older findings), and ruff + mypy (`backend/pyproject.toml`). Swift and Kotlin tools download at pinned, checksummed versions; for Python run `pip install -r backend/requirements.txt -r backend/requirements-lint.txt` first. Fix new findings instead of loosening a rule; if a rule is pure style churn, turn it off in its config with a comment saying why.
- For UI changes on iOS, attach a Simulator screenshot in the PR (no real child names or family photos).

- **Speed gate (iOS):** `ios/scripts/perf-gate.sh` builds Release and times the cold first tap, word-tap settle, folder open, dropped frames and the rapid-burst budget on fixed iPhone and iPad simulators, against `ios/perf/baseline.json` (baseline median plus a margin sized from measured run-to-run noise). A metric only fails when it is over budget in two runs in a row. On the maintainer's Mac it runs on every new `main` commit (launchd), blocks device installs on a failure, and a failure is reported in a "Speed regression" issue. The baseline and gate files are hash-locked; the baseline only moves with `perf-gate.sh --rebaseline`, which accepts strictly faster results only. GitHub's hosted runners are too noisy for timing, so CI's `PerformanceTests` stay warnings.
- **Landscape layout gate (iOS):** before a landscape layout fix counts as done, run `python3 ios/scripts/landscape-layout-gate.py --board <board.json>` on the Mac. It opens every folder of the board in landscape on the iPhone 17, iPhone 16 Pro Max, iPad, and iPhone Duo (folded and unfolded) simulators and fails (exit 3) if any folder shows an empty black board or buttons off screen (#213). The board is private and lives outside the repo: pass it with `--board` or `HV_LANDSCAPE_GATE_BOARD`, and never commit it or the gate's screenshots. `ios/scripts/landscape-layout-mutations.py <passing capture> --board <board.json>` checks that the checker still catches broken layouts.

## Privacy and secrets

- Never commit `/etc/bestwishes/env`, `.env` files, API keys, credentials, `data/`, `DerivedData`, build output, or screenshots that show a child's name.
- Never commit a family's board, photos, or recordings. Private import files stay under `private/`, `imports/`, or `*.private.json`, all of which are gitignored. The format itself (`docs/IMPORT_FORMAT.md`) is public.
- Default profile names in the app are Child 1 and Child 2. Do not add real children's names to code, docs, tests, or issues.
- AI features use the xAI API (Grok models only) from `backend/`. Apps never hold `XAI_API_KEY`. Self-hosters bring their own key.

## Tone and product

This is a communication tool for kids. Keep the caregiver UI calm and the kid board uncluttered. We copy familiar AAC *interaction*, not anyone else's symbols, voices, or branding. Do not name or claim affiliation with any commercial AAC app or vendor.

## License

By contributing, you agree that your work is licensed under the MIT License, with copyright held by David Hope.
