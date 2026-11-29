# Android app (v0)

Hope's Voice on Android is a **separate native** app in Kotlin and Jetpack Compose. It talks to the same backend API in [`CONTRACT.md`](CONTRACT.md). There is no React Native or Expo rewrite.

The product name, home-screen label, and user-facing copy are **Hope's Voice**. The application id is `com.davidgeorgehope.hopesvoice`, the same as the iOS bundle id. The code lives in `android/`.

## What v0 does

- Loads `GET /v1/board` (and `GET /v1/board?folder_id=`) from `https://hopesvoice.davidgeorgehope.com`.
- If the server does not answer, opens a bundled public starter fixture (`android/app/src/main/assets/fixtures/`) so the board still works offline.
- Shows a message bar at the top with **Speak**, **Backspace**, and **Clear**. Tapping a word adds it to the bar and speaks it with the on-device voice. Tapping the bar speaks the sentence. Speak does not clear the bar by default, matching the iOS defaults.
- Home is the 36 core words in rows of six (same words and order as iOS `CoreWords`), then the family's folders. A core word that already has a board button reuses that button.
- Opening a folder shows its children. **Home** returns to the core-word grid. The sentence on the bar is kept.
- Speech in v0 is on-device text-to-speech. Cached recorded voices and pictures come in a later pass.

The apps never call an AI provider and never hold a key.

## Layout

Keep this shell stable so later parity work has a predictable place to land:

1. Title (Hope's Voice on home, the folder name inside a folder).
2. A quiet status line when the bundled fixture is in use.
3. Message bar, then Speak / Backspace / Clear. These stay large enough for a finger.
4. A Home control when a folder is open.
5. The grid. Home is always six columns. Inside a folder the grid is four columns on a tablet-width screen and three on a phone, as a stand-in for the later per-board column setting.
6. Folder tiles use a tab-like mark at the top and a cream-yellow fill so they are distinct from word tiles.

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

Unit tests cover board JSON, core words, message-bar behavior, folder navigation, and the API-or-fixture fallback. They run on the JVM and do not need an emulator. A debug build is also assembled in CI (`.github/workflows/android.yml`).

An emulator image is not required to merge v0. When one is installed, a Pixel Tablet or similar API 34+ AVD is a good first target; cheap-tablet checks come later.

## Minimum device

`minSdk` is 24 (Android 7.0) so older and low-cost tablets can run the app. `targetSdk` / `compileSdk` is 35.
