# SyncWave progress

## Implemented

- Flutter application for Android and iOS with onboarding, permissions, session creation, join, QR, player, library, playlists, devices, speaker arrangement, calibration, EQ, settings and diagnostics.
- Native Android Oboe playback, MediaCodec decoding, media controls and foreground service. Swift AVAudioEngine, playback session, lock screen controls and shared Objective-C++ bridge on iOS.
- Shared C++ clock estimation, monotonic frame scheduling, bounded PCM buffering, adaptive read-ahead, resampling, channel mixing and crossfaded corrections.
- Local and hybrid network joining, BLE-only hash matching, PIN authentication, approval and lock, encrypted transfer, clock probes, readiness barrier, reconnect attempts, late joining, controller delegation and route profiles.
- Local comparison of user-supplied acoustic references. Optional Opus transport for a limited WAV subset.
- GPLv3 licensing, in-app notices, Android Camera2 with ZXing, iOS AVFoundation scanning, a Windows release signing helper and an unsigned iPhone build workflow.

## Validation

### Bluetooth speaker beta 0.2.0

- The new **Bluetooth speakers** screen opens pairing settings, the Android media output switcher where available and the iOS system audio picker. Android direct groups request two to four separate media routes. One decoder feeds a renderer per route. Unsupported or redirected groups are rejected.
- Flutter analysis passed. The universal Android APK built with version code 2 and the same signing certificate as 0.1.0. APK v2 and v3 signature checks, ZIP alignment, embedded licenses and the native routing entry point on all three ABIs were verified.
- An isolated Android 16.1 x86-64 emulator installed 0.1.0 and upgraded to 0.2.0 without an uninstall. The signed app launched, completed onboarding and correctly reported no Bluetooth speakers. **Pair speakers** opened Android’s Connected Devices settings and **Media output** opened the system output dialog.
- The [0.2.0 release](https://github.com/subodhingle/sync/releases/tag/v0.2.0) is public. All five downloads matched the original files by SHA-256. The APK downloaded through the [website](https://subodhingle.github.io/sync/) passed signature verification again.
- 31 Flutter tests passed with the native clock enabled. Coverage includes the speaker chooser, rejection, pausing before a group change, loss of a route and the iOS picker. Thirteen JVM tests exercised the Kotlin output group with simulated native handles. These tests cannot establish radio support or real acoustic timing.
- [The iPhone build](https://github.com/subodhingle/sync/actions/runs/51507761733) compiled on macOS. The arm64 check and native clock export checks passed. Verified the downloaded unsigned application bundle, identifier, version 0.2.0 and iOS 15 deployment target. No distribution certificate or Apple account was used.
- Physical Bluetooth speakers and an iPhone have not been tested. See the [hardware checklist](docs/DEVICE_TESTS.md#multiple-bluetooth-speakers-on-one-phone).

### Android beta 0.1.0

- The GPLv3 version passed Flutter analysis and all 25 Flutter tests with the native clock enabled. A clean checkout built the universal release APK. Android signing verification passed for APK Signature Schemes v2 and v3 and 16 KB ZIP alignment.
- Verified package name `io.syncwave.syncwave`, version 0.1.0 (1), minimum API 27 and target API 37. The release contains the clock, native renderer, SQLite and Opus for all three supported ABIs. License assets match the source and the Flutter notices include libopus.
- A fresh installation on a temporary Android 16.1 x86-64 emulator reached onboarding, permissions, the party dashboard, settings and the open-source license list. The emulator's system UI briefly stopped responding during cold boot and recovered. No SyncWave crash was observed. Physical phones and the new camera flow still require validation.
- The [release](https://github.com/subodhingle/sync/releases/tag/v0.1.0) includes the signed APK, corresponding source, GPLv3 and SHA-256 checksums. The [download page](https://subodhingle.github.io/sync/) includes a QR code that resolves to the same HTTPS URL.

### Development and device checks

| Check | Result |
| --- | --- |
| Flutter doctor | Flutter stable 3.50.4 and Android toolchain detected. No mobile device was attached. Windows desktop toolchain warnings do not affect the standalone MSVC checks. |
| Dependency resolution | Passed. Versions pinned in pubspec.lock. |
| Flutter analysis | Passed without diagnostics on the tested source. |
| Flutter test with SW_NATIVE | 25 passed, including three app coordinators using a real C++ clock DLL, encrypted local sockets, SQLite, synthetic offsets and silent adapters. |
| Native CTest | 2 passed in Debug, including a [one-hour clock simulation](docs/SIMULATION.md) and silent renderer checks. |
| Physical report utility | 3 Python tests passed. |
| Android debug package | A clean checkout built with API 37 and NDK 28.2.13676358. APK signature and archive integrity passed. Clock, audio, SQLite and Opus shared libraries verified for arm64-v8a, armeabi-v7a and x86_64. |
| Android release bundle | `flutter build appbundle --release` passed. Verified archive integrity, manifest, classes, bundle configuration and four required native libraries on all three ABIs. The AAB is unsigned and requires an upload key for Play distribution. |
| Android emulator | Two integration tests passed on an isolated Android 16.1 x86_64 emulator. The checks covered app startup, navigation, calibration controls, native FFI clock lookup, decoder preparation, playback progress and scheduled pause with a seek using a silent buffer. |
| iOS compilation | Passed for the unsigned 0.2.0 device target. Signing and device testing require a Mac and an iPhone. |
| Phone runs | Not run. No acoustic, real BLE timing, battery, locked-screen or capacity results. |

## Remaining work

1. Complete [physical tests](docs/DEVICE_TESTS.md) with existing authorized recordings. Establish actual arrival distributions and tune the delay thresholds. Investigate phone and external speaker buffering, moving routes, power management and long session drift.
2. Validate real permissions, reconnect behavior, QR scanning, GATT limits and background execution on supported Android and iOS versions. A busy network, a suspended phone or a missing BLE file can delay the barrier. Remove unready members to proceed.
3. Current transfer requires a complete verified local file. Opus packets are prebuffered, with a canonical 48 kHz stereo PCM16 WAV input restriction. General live progressive playback and gapless switching between separate files remain open. Decoder and surround channel layouts vary by device.
4. The remote transport delegate does not take over the server, session secrets or host queue. Full host migration is outstanding. Visual positioning does not model room acoustics. Estimated output timing is not a microphone measurement.
5. Complete store metadata, Apple distribution signing, dependency review and independent security review before a production launch. The pinned bluetooth_low_energy_android and nsd_android packages still apply the legacy Kotlin Gradle plugin. Flutter warns that later SDKs may require updated versions. Use the tested SDK and recheck before upgrading.

## Build notes

These earlier Android development builds used revision `6ddefe3` and the official checksum-verified Gradle 9.5 binary distribution cached locally. The debug APK and unsigned App Bundle are local development files. For the public beta, see [GitHub Releases](https://github.com/subodhingle/sync/releases).

| File | Size in bytes | SHA-256 |
| --- | ---: | --- |
| SyncWave-debug.apk | 203226366 | `5f79f654e92a671e8484bbf415e36f73f3db8ad4975e367cca83dbbd4355e7a3` |
| SyncWave-release-unsigned.aab | 76823312 | `f3e32839d283a6963e39bdeb7c7e3761b728dc5bbac5f6b5f8d7d8a55ed17dc6` |

Build release artifacts with `flutter build appbundle --release` so Flutter generates a release-specific plugin registry. Skipping package preparation immediately after debug tests can retain a reference to the development-only integration_test plugin.
