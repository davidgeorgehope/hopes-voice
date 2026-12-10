# Voices

Hope's Voice speaks with three kinds of voice. Everything works offline once set up, and nothing is sent anywhere to speak.

| Voice | What it is | Default? |
|---|---|---|
| Recorded voice | The shipped recorded clips for buttons (iOS and Android) | Yes, for buttons |
| Android voices | The device's text-to-speech voices, with rate and pitch | Yes on Android, for typed words, phrases and buttons with no clip |
| Apple voices | iOS system voices. Premium and Enhanced are preferred automatically when installed. iOS Personal Voice is listed once allowed | Yes, for typed words |
| Kokoro (iOS, opt-in) | A natural-sounding neural voice that runs on the device | No. A caregiver turns it on in Settings |

## Recorded voice clips

- **What:** one short MP3 per word (mono, 24 kHz, 128 kbps). The 36 starter words ship inside both apps: `ios/BestWishes/BestWishes/StarterPack/*.mp3` and a byte-identical copy in `android/app/src/main/assets/starter/` (Android `StarterPackTest` checks they match). Together they are about 0.5 MB. Other words' clips come from the server (`audio_url`) and are kept on the device.
- **Where they come from:** the Hope's Voice server made them from the word's text with xAI's text-to-speech (the "Eve" voice), the same way it makes clips for new buttons. No other voice, app or recording was copied.
- **License:** under xAI's terms the customer owns the output, so the clips belong to this project and ship under the repository's MIT license. They are not from an open-source voice model; Kokoro (below) is the open-model voice.
- **When a clip does not play:** a typed word, a phrase, a button with custom spoken text (on Android also a renamed button), a lone "I" (the clip says the letter), and Settings › Voice › Buttons speak with › A voice on this device. A caregiver's own recording for a button always plays first.

## Kokoro on iOS

- **Model:** [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M), Apache-2.0, as the int8 ONNX export (about 92 MB) from the `kokoro-onnx` model-files release. It is **not in git and not in the app download**. In Settings, a caregiver taps "Download Kokoro voices"; the file is checked against a pinned SHA-256 (`KokoroModelStore.sha256`) and then kept in Application Support, excluded from backups.
- **Voices:** three Kokoro voice packs (`af_heart`, `af_bella`, `am_michael`; Apache-2.0) ship in the app as small `.f32` files (about 0.5 MB each).
- **Runtime:** [ONNX Runtime](https://onnxruntime.ai) 1.32.0 (MIT), CPU only. Core ML is not used because building its plan takes seconds on first load. It is fetched at build time by `ios/scripts/fetch-onnxruntime.sh` from Microsoft's official NuGet package on nuget.org, pinned by SHA-256 of both the package and the xcframework inside it. It is not vendored in git, and no third-party mirror is used. CI runs the script before building.
- **Phonemizer: no espeak-ng.** espeak-ng is GPL-3.0, which does not fit an MIT app. English text is turned into phonemes from `cmu-lexicon.txt`, the [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict) (BSD-style license, copy in `CMUDICT-LICENSE`) converted to Kokoro's phoneme alphabet. A word that is not in the lexicon makes that utterance unsupported, and the Apple voice speaks it instead. Numbers up to 999,999 are read as words.
- **Memory guard:** Kokoro is listed only on devices with about 4 GB of memory or more (`KokoroSupport.minimumPhysicalMemory`), and only once the model is installed. On a smaller device Settings says it is unavailable, and the model is never loaded. The engine also refuses to load if the app has less than about 1.2 GB free.
- **Speed and fallback:** each (engine, voice, speed, text) clip is cached as a small WAV in the Caches folder, so a tap on a cached word plays instantly. The words on screen are rendered in the background at low priority. If a clip is not cached and Kokoro takes more than 400 ms, or fails, that one utterance is spoken by the Apple voice and the clip is still finished and cached for next time.
- **Lone "I":** a bare "I" is spoken as the word "eye" before the cache key is made, so it is always the pronoun.

To rebuild the lexicon or voice files, run `ios/scripts/build-kokoro-data.py` (usage is in its header). Update the pinned hashes if the model or runtime version changes.
