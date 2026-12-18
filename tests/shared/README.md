# Shared tests

One behavior script, run by both apps. Results, the feature matrix and speed numbers: [`docs/PARITY.md`](../../docs/PARITY.md).

| File | What |
| --- | --- |
| `behavior-spec.json` | Scenarios: taps, expected sentence strip, tiles on screen, exact spoken words. Taken from the locked iOS behavior gate. |
| `cases/` | Data-driven cases both apps check in unit tests (`word-type-colors.json`, `editor-pictures.json`, `board-look.json`, `voice-settings.json`, `phone-tiles.json`, `file-safe-names.json`, `kiosk-guidance.json`, `editor-folder-link.json`, `starter-presets.json`, `relaunch-restore.json`, `settings-persistence.json`). |
| `cases/pronoun-i.json` | Lone pronoun I speaks as 'eye' on every speech path while displaying I; sentences containing I stay unchanged (#136). |
| | iOS reads them in `testSharedWordTypeColorCases`, `testSharedBoardLookCases` (SettingsPersistenceTests), `testSharedEditorPictureCases` (PictureSearchTests), `testSharedFileSafeNameCases` (BoardImportTests), `testGuidedAccessGuidanceMatchesSharedCases` (CaregiverHelpTests), `testSharedFolderLinkCases` (EditBoardTests), `testSharedStarterPresetCases` (StarterVocabTests), `testSharedRelaunchRestoreCases` (FolderNavigationTests), `testSharedSettingsPersistenceCases` (SettingsPersistenceTests); Android in the tests named in parity.json. |
| `fixtures/` | Synthetic boards (`make-fixture.py` writes them; made-up words only). |
| `known-gaps.json` | Checks a platform is known to fail, each with its issue. |
| `parity.json` | Feature matrix as data, with the tests that prove each row. |
| `run.sh` | Runs the spec on an iOS simulator (`SharedSpecUITests`) or an Android emulator (`SharedSpecTest`). |
| `check.py` | Judges a run; `--validate` and `--parity` check the data files. |
| `parity-doc.py` | Renders `docs/PARITY.md`. |

To add a scenario: add it to `behavior-spec.json` using the existing actions, run `run.sh` on both platforms, and file an issue (plus a `known-gaps.json` entry) for any platform that fails.
