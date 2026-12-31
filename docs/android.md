# Gari for Android

The Android keyboard is a squashed subtree of Hex's Android project. The upstream tag is recorded in `android/HEX_BASE`. The app label is Gari, its package is `ing.thnkr.gari`, and the Android IME service retains its upstream Kotlin class name. The package is separate from Hex so either keyboard can be installed and selected.

The keyboard uses the existing Android Hex typing engine, recorder, and offline speech engines. Gari includes Parakeet for English dictation with Whisper for other languages and fallback. My style uses the bundled Qwen2.5 0.5B model with llama.cpp on the CPU. The writer runs in the dictation worker after audio capture ends. The native import and export check applies to all shipping libraries. Speech and writing models are pinned by digest and work without a runtime model download. Keep both ABIs in the release to test the release's x86_64 path on a stock emulator and install its ARM64 path on the Pixel.

The spoken mark is “hashtag”. A sentence boundary or “back to text” ends the instruction. Literal replacement, last-sentence deletion, case and terminal punctuation use deterministic operations. Selected softening, shortening, grammar and formality instructions can use the on-device writer. An editing instruction never inserts its command words. Say a command on existing text separately from new dictation. Instruction-only edits require the full keyboard and an exact selection or a still-matching last dictation in the originating editor. The keyboard offers Undo only after it reads back the intended text, and “hashtag undo” uses that same record. The record expires after 30 seconds or when the editor or view changes. When an editor filters or refuses a change and the result cannot be verified, Gari asks the writer to check the text.

In Gari, **Dictation → thnkr.ing vocabulary → Connect vocabulary** imports a private device credential file from Android's document picker. The signed APK contains no credential. The coordinator can use the existing Gari vocabulary credential through the approved owner channel. Keep the staging file private and erase it after import. Only the authenticated vocabulary endpoint receives the credential. Sync uses conditional reads and retains the last valid response offline. Disconnect removes that response and refreshes the already loaded keyboard dictionaries. Aliases can help recognition, and only the server's correction rules authorize replacements. This first Android integration reads the shared vocabulary and writing guide. It does not publish device corrections to thnkr.ing.

## Build and receipt

From `android/`, use JDK 21, Android SDK 36, NDK 27.2.12479018 and CMake 3.22.1. Run `./gradlew :app:assembleRelease :app:testReleaseUnitTest`. The release APK is unsigned by design. Hand its path, byte count, package, version, SHA-256 and exact reviewed revision to the dedicated Mac signer. The signer uses a persistent Gari-only identity and returns the signed APK and certificate digest. The ItemOS coordinator owns USB installation. Keep lab signatures distinct from the release certificate.

Direction, including the first failed review and the approved visible editing boundary, lives in the [ItemOS design review branch](https://github.com/tejasdc/personal-computing-sovereignty/tree/gari-android-direction/docs/design/reviews).

## iPhone capabilities outside this build

The iPhone's specific AutoFill, verification-code pairing, dictation archive upload, clipboard conversion for Apple-only formats, background capture across temporary keyboard hides, full correction learning upload, and Writing Register and bookmark commands are separate work. The upstream Android clipboard, autocorrection, speech and local learning behaviors still apply where supported.
