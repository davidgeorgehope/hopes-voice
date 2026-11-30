# Android parity checklist

Track iOS features as they land in the Kotlin/Compose app. Update this file in the same pull request as the feature. The iOS behavior in `docs/REQUIREMENTS.md` and the shipped SwiftUI app are the source of truth.

Legend: done, partial (v0 or a first cut), not started.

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
- [ ] Offline speech from cached recorded voices / MP3s
- [ ] Word forms on long-press
- [ ] Typing keyboard and speak-as-I-type options
- [ ] Per-message volume (softer / normal / loud)
- [x] Spoken-message history (save, replay, clear, per-profile toggle)

## Navigation and layout

- [x] Folders: open, Home back to the root board
- [x] Sticky core words (36-word home grid, six columns, same order as iOS)
- [x] Back (folder stack deeper than one level)
- [ ] 2 / 3 / 4 (and later per-board) grid size as a caregiver setting (v0 uses 6 on home and 3 or 4 in a folder)
- [ ] Fitzgerald color-by-word-type
- [ ] Page buttons and scroll-by-page on tall boards
- [ ] Picture-only / word-only / both display modes

## Caregiver tools

- [x] Kid vs caregiver mode
- [x] Caregiver PIN / lock
- [x] Edit, hide, and show buttons
- [x] Reorder and rename
- [x] Add a button (type a label; generating a picture is later — it needs owner approval because it spends on the server)
- [ ] Recents
- [ ] Caregiver search
- [ ] Voice-add
- [x] Button editor (label, spoken text, after-word; picture, color, and folder link later)
- [ ] Share and import a single folder
- [ ] Vocabulary backup and restore

## Profiles, settings, help

- [x] Multiple profiles on one device
- [x] Settings that persist for touch (hold to select, ignore repeated taps, after-word) and spoken-message history; grid / colors / voice later
- [ ] First-run checklist and in-app Help
- [ ] In-app switch scanning

## Later

- [ ] Import a full `bestwishes.board/v1` setup
- [ ] Remote board sync with the iOS app
- [ ] Kid-mode holds up on Android (screen pinning / kiosk guidance)
- [ ] Performance budget on a low-end / Fire-class tablet
- [ ] TalkBack and large-target accessibility pass
- [ ] Play signing and an internal testing track (paid Play fee needs owner approval)
