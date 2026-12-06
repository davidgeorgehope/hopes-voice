# Android parity checklist

Track iOS features as they land in the Kotlin/Compose app. Update this file in the same pull request as the feature. The iOS behavior in `docs/REQUIREMENTS.md` and the shipped SwiftUI app are the source of truth.

Legend: done, partial (v0 or a first cut), not started.

The two-way matrix (what each app has that the other lacks), the shared behavior spec both apps run, and side-by-side speed numbers are in [`PARITY.md`](PARITY.md), generated from `tests/shared/parity.json`.

## v0 scaffold

- [x] Native Kotlin / Jetpack Compose project in `android/` against [`CONTRACT.md`](CONTRACT.md)
- [x] Application id `com.davidgeorgehope.hopesvoice`
- [x] Board fetch (`GET /v1/board` and `GET /v1/board?folder_id=`)
- [x] Grid + message-bar shell (documented in [`ANDROID.md`](ANDROID.md))
- [x] Bundled fixture fallback when the API is unreachable
- [x] Persist the last API board and restore it offline on cold start (before the fixture)
- [x] Disk cache for button pictures, with a letter placeholder when none is saved
- [x] PECS-style card framing (white paper, ink rim, picture above a dark label, large hit targets)
- [x] Android CI: unit tests + debug APK (`.github/workflows/android.yml`)

## Communication

- [x] Message bar: Speak, Clear, Backspace
- [x] Speak on tap (default on) and speak the bar (default on)
- [x] Clear after Speak (default off; covered by tests)
- [x] Offline speech from on-device text-to-speech
- [x] Offline speech from a recorded voice saved on a button (local recording, play instead of TTS unless spoken text is set; recordings also travel with board sync)
- [x] Word forms on long-press (and long-press a chip on the message bar to change the form in place)
- [x] Typing keyboard and speak-as-I-type options (letters, words, sentences, punctuation, big keys)
- [x] Per-message volume (Soft / Normal / Loud) for the next spoken message, off until a caregiver turns it on
- [x] Spoken-message history (save, replay, clear, per-profile toggle)

## Navigation and layout

- [x] Folders: open, Home back to the root board
- [x] Sticky core words (36-word home grid, six columns, same order as iOS)
- [x] Back (folder stack deeper than one level)
- [x] 2–8 column and row grid size as a caregiver setting (Auto is 3×4 on a phone and 4×6 on a tablet; home core words stay six columns)
- [x] Fitzgerald color-by-word-type (PECS rim colors by default; fill or off in Settings)
- [x] Page buttons and scroll-by-page on tall boards (optional Next / Previous and “page N of M”)
- [x] Picture-only / word-only / both display modes, word above or below the picture, and small / medium / large labels

## Caregiver tools

- [x] Kid vs caregiver mode
- [x] Caregiver PIN / lock
- [x] Edit, hide, and show buttons
- [x] Reorder and rename
- [x] Add a button (type a label; generating a picture is later — it needs owner approval because it spends on the server)
- [x] Recents row of recently spoken words (most recent first, unique, never a core-row word, capped at six, per profile, can be hidden in Settings; search still remembers recent queries)
- [x] Guided folder search (path to a word, highlight the next button; child search is off until a caregiver turns it on)
- [x] Voice-add (caregiver mic → on-device speech-to-text → editable confirm field → add the word to the board; posts a card when online, otherwise saves locally)
- [x] Button editor (label, spoken text, after-word, recorded voice; picture, color, and folder link later)
- [x] Share and import a single folder (`hopesvoice.folder/v1`, additive, remapped ids, SHA-256 picture checks)
- [x] Vocabulary backup and restore via `bestwishes.board/v1` export / import (per profile; remove import to restore the live or saved board)

## Profiles, settings, help

- [x] Multiple profiles on one device
- [x] Settings that persist for touch, spoken-message history, Fitzgerald colors, button look, child search, word forms, typing speak, grid size, page buttons, and per-message volume
- [x] First-run checklist and in-app Help (caregiver only; kid mode never shows them)
- [x] In-app switch scanning (off until a caregiver turns it on; auto or step; item or row-then-item; Space/Enter or an external switch; optional spoken name)

## Later

- [x] Import a full `bestwishes.board/v1` setup (all-or-nothing validation, exact cell positions, sidecar pictures only — no paid picture generation)
- [x] Remote board sync with the iOS app (`bestwishes.sync/v1`, optional token, ETag / If-Match, three-way merge, pictures and recorded voices as blobs, offline-first; GET `/v1/board` remains the unauthenticated fallback)
- [x] Kid-mode screen-pinning caregiver guidance and a Start pinning control (uses Android Screen pinning; a full kiosk/device-owner setup is later if a family needs one)
- [x] Cheap-tablet performance pass (remembered keys in a lazy grid, bounded downsampled bitmap cache). Still worth timing on a real Fire-class tablet.
- [x] TalkBack and large-target accessibility pass (spoken names on board, message bar, Recents, Settings, and scan highlight; buttons stay at least 48 dp)
- [ ] Play signing and an internal testing track (paid Play fee needs owner approval)
