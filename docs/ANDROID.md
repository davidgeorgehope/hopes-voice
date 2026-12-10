# Android app

Hope's Voice on Android is a **separate native** app in Kotlin and Jetpack Compose. It talks to the same backend API in [`CONTRACT.md`](CONTRACT.md). There is no React Native or Expo rewrite.

The product name, home-screen label, and user-facing copy are **Hope's Voice**. The application id is `com.davidgeorgehope.hopesvoice`, the same as the iOS bundle id. The code lives in `android/`.

## What it does

- Loads `GET /v1/board` (and `GET /v1/board?folder_id=`) from `https://hopesvoice.davidgeorgehope.com`.
- If the server does not answer, restores the last board saved on this device. If that snapshot is missing too, opens a bundled public starter fixture (`android/app/src/main/assets/fixtures/`).
- Shows a message bar at the top with **Speak**, **Backspace**, and **Clear**. Tapping a word adds it to the bar and speaks it: with the button's recorded voice clip when it has one (as on iOS), otherwise with the on-device voice. Tapping the bar speaks the sentence. Speak does not clear the bar by default, matching the iOS defaults.
- Home is the 36 core words in rows of six (same words and order as iOS `CoreWords`), then the family's folders. A core word that already has a board button reuses that button.
- Settings › Start with picks how full Home starts, as on iOS: A few words (the first 12), Core words (all 36) or Core words and folders. Words not ready yet are empty spots or dimmed "coming soon" buttons that do nothing when tapped. **Show a few more words** (in Settings, and on the board in caregiver mode) reveals the next 12, then the folders.
- Opening a folder shows its children. **Home** returns to the core-word grid. The sentence on the bar is kept.
- Buttons play their recorded voice clip: the 36 starter words ship with theirs (`assets/starter/*.mp3`, the same files as iOS), and other words keep the server's clip (`audio_url`) once downloaded, so they play offline. Typed words, phrases, renamed buttons, a lone "I" and words with no clip use on-device text-to-speech; Settings › Voice › Buttons speak with can switch every button to the device voice. A caregiver can record a voice for a button (up to 30 seconds); that recording plays instead unless the button has custom spoken text. Button pictures are fetched from `image_url`, stored on disk, and reused offline. A letter placeholder is shown when no picture is cached yet.
- Long-press the title to open caregiver tools. Kid mode stays a simple board. An optional 4-digit PIN can gate the unlock (hashed on device, locked after five wrong tries). Caregivers can switch, add, duplicate, rename, or remove profiles. Child 1 and Child 2 are the built-in identities; each profile keeps its own saved board and pictures.
- In caregiver Edit, add, rename, hide, reorder, or remove buttons and folders. Edits stay on this device, per profile, and are applied on top of the live or cached board, including offline. New words can be typed, or a caregiver can use Mic: the device listens, shows an editable confirm field, and Add puts the word on the board. If the tablet is online, Add may `POST /v1/cards` (that can generate a picture); if it is offline, the word is still saved locally.
- Spoken sentences can be saved per profile, replayed from History, and cleared. A caregiver setting turns history off.
- Touch settings, per profile: hold to select, ignore repeated taps, and after-word navigation (stay, back one folder, or return Home, with a per-button override).
- Long-press a word (when hold-to-select is off) or a chip on the message bar to pick a word form such as goes, going, went, or gone.
- A Keyboard view types into the message bar. Caregivers can turn on speak-as-you-type for letters, finished words, finished sentences, and punctuation names, and can use bigger keys.
- Folder grids use a per-profile column and row setting (2 to 8, or Auto). Optional Next / Previous page buttons step through a tall board a page at a time. Soft / Normal / Loud on the message bar can be turned on in Settings for the next spoken message.
- A Recents row shows up to six recently spoken words (never a core-row word). Caregivers can hide it. Tapping a recent word adds it to the message bar again.
- The first time a caregiver unlocks tools, a short getting-started checklist appears. Help with short pictured steps stays in Settings. Kid mode never shows Help or the list.
- Optional switch scanning moves a highlight across the board. A switch or the Space bar chooses the highlighted button. A second switch, or Enter, can move the highlight, or it can move by itself. Scanning can go one item at a time or a row first, then the items in that row.
- Settings explain how to pin Hope's Voice on screen (Android Screen pinning) and include a Start pinning control. Buttons have spoken names for TalkBack and stay large enough for a finger.

- A caregiver can paste a family sync token in Settings to share this profile's board, pictures, and recorded voices with another Hope's Voice device. Sync is off until a token is saved. The token is stored in an app-private file and is never logged. The board still opens from the on-device cache when the tablet is offline; a failed sync says so and keeps the saved board. `GET /v1/board` remains the unauthenticated fallback when no token is set.

The apps never call an AI provider and never hold a key.


## Layout

Keep this shell stable so later parity work has a predictable place to land:

1. Title (Hope's Voice on home, the folder name inside a folder). Long-press it for caregiver mode.
2. In caregiver mode, a toolbar with the active profile, Profiles, Set/Clear PIN, Mic (voice-add), and Lock. Kid mode hides this.
3. A quiet status line when the last saved board or the bundled fixture is in use.
4. Message bar, then Speak / Backspace / Clear. These stay large enough for a finger.
5. A Home control when a folder is open, and Back when the folder stack is deeper than the root.
6. The grid. Home is always six columns. Inside a folder the grid uses the profile's column and row setting, or four by six on a tablet and three by four on a phone when the setting is Auto. Optional page buttons sit under the grid.
7. Each button is a PECS-style card: white paper, a dark ink rim, the picture (or a letter placeholder) above a heavy dark label, and a large hit target. Folder tiles also have a tab mark at the top.

See [`ANDROID_PARITY.md`](ANDROID_PARITY.md) for the feature checklist.

## How to build

You need JDK 17 or 19, and an Android SDK with platform 35 and Build-Tools 34 or newer.

On the Mac mini the command-line tools already live at `/opt/homebrew/share/android-commandlinetools`. Point Gradle at that SDK (do not commit `local.properties`):

```bash
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
export JAVA_HOME=$(/usr/libexec/java_home -v 19)

cd android
./gradlew testDebugUnitTest assembleDebug
```

Install the debug APK on a device or emulator with `adb install -r app/build/outputs/apk/debug/app-debug.apk`. To point at a local backend:

```bash
adb shell am start -n com.davidgeorgehope.hopesvoice/.MainActivity --es API_BASE_URL http://10.0.2.2:8080
```

Unit tests cover board JSON, core words, message-bar behavior, folder navigation, the picture disk cache, offline board persistence, caregiver PIN / lock, per-profile caches, caregiver editing, spoken-message history, touch settings, `bestwishes.board/v1` import/export, `hopesvoice.folder/v1` share/import, Fitzgerald colors, guided folder search, the bounded picture cache, word forms, typing speak, grid size and page buttons, per-message volume, recorded voices, recents, first-run Help, switch scanning, screen-pinning guidance, voice-add (parse and confirm, including the offline local fallback), and remote board sync (merge, ETag / unchanged push, concurrent edits, recordings, and offline errors). They run on the JVM with in-memory fakes and do not call production `POST /v1/cards` or server `DELETE`. A debug build is also assembled in CI (`.github/workflows/android.yml`).

An emulator image is not required to merge v0. When one is installed, a Pixel Tablet or similar API 34+ AVD is a good first target; cheap-tablet checks come later.

## Minimum device

`minSdk` is 24 (Android 7.0) so older and low-cost tablets can run the app. `targetSdk` / `compileSdk` is 35.
