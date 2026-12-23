# SyncWave progress

## Implemented

- Flutter application for Android and iOS with onboarding, permissions, session creation, join, QR, player, library, playlists, devices, speaker arrangement, calibration, EQ, settings and diagnostics.
- Native Android Oboe playback, MediaCodec decoding, media controls and foreground service. Swift AVAudioEngine, playback session, lock screen controls and shared Objective-C++ bridge on iOS.
- Shared C++ clock estimation, monotonic frame scheduling, bounded PCM buffering, adaptive read-ahead, resampling, channel mixing and crossfaded corrections.
- Local and hybrid network joining, BLE-only hash matching, PIN authentication, approval and lock, encrypted transfer, clock probes, readiness barrier, reconnect attempts, late joining, controller delegation and route profiles.
- Local comparison of user-supplied acoustic references. Optional Opus transport for a limited WAV subset.

## Validation

| Check | Result |
| --- | --- |
| Flutter doctor | Flutter stable 3.50.4 and Android toolchain detected. No mobile device was attached. Windows desktop toolchain warnings do not affect the standalone MSVC checks. |
| Dependency resolution | Passed. Versions pinned in pubspec.lock. |
| Flutter analysis | Passed without diagnostics on the tested source. |
| Flutter test with SW_NATIVE | 25 passed, including three app coordinators using a real C++ clock DLL, encrypted local sockets, SQLite, synthetic offsets and silent adapters. |
| Native CTest | 2 passed in Debug, including a [one-hour clock simulation](docs/SIMULATION.md) and silent renderer checks. |
| Physical report utility | 3 Python tests passed. |
| Android compilation | Independent Kotlin, resources and NDK checks passed. Full package validation in progress. |
| iOS compilation | Not run. Swift syntax and Apple project XML checked on Windows. Requires macOS and Xcode. |
| Phone runs | Not run. No acoustic, real BLE timing, battery, locked-screen or capacity results. |

## Remaining work

1. Complete [physical tests](docs/DEVICE_TESTS.md) with existing authorized recordings. Establish actual arrival distributions and tune the delay thresholds. Investigate phone and external speaker buffering, moving routes, power management and long session drift.
2. Validate real permissions, reconnect behavior, QR scanning, GATT limits and background execution on supported Android and iOS versions. A busy network, a suspended phone or a missing BLE file can delay the barrier. Remove unready members to proceed.
3. Current transfer requires a complete verified local file. Opus packets are prebuffered, with a canonical 48 kHz stereo PCM16 WAV input restriction. General live progressive playback and gapless switching between separate files remain open. Decoder and surround channel layouts vary by device.
4. The remote transport delegate does not take over the server, session secrets or host queue. Full host migration is outstanding. Visual positioning does not model room acoustics. Estimated output timing is not a microphone measurement.
5. Complete signing, store metadata, dependency and independent security review before public binary distribution.
