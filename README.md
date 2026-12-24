# SyncWave

**[Download for Android](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave.apk)** · **[iPhone setup](docs/IPHONE.md)** · [Share the download page](https://subodhingle.github.io/sync/) · [Release notes and checksums](https://github.com/subodhingle/sync/releases/tag/v0.2.0)

SyncWave turns a group of Android phones and iPhones into synchronized speakers for a recording you select. One phone hosts the timeline. Each speaker buffers locally, measures the host clock and schedules native rendering. No account, cloud service, bundled music or internet connection is required during use.

## Get the app

<details>
<summary>Scan to open the download page on your phone</summary>
<p><a href="https://subodhingle.github.io/sync/"><img src="docs/download-qr.png" alt="QR code for the SyncWave download page" width="164" height="164"></a></p>
</details>

| Phone | How to install |
| --- | --- |
| Android 8.1 or newer | Open the [signed universal APK](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave.apk) on your phone and tap **Install**. If prompted, temporarily allow installs from your browser or Files app. See the [installation guide](docs/ANDROID.md). |
| iPhone with iOS 15 or newer | Use a Mac, Xcode and your free Apple account to [install SyncWave on your own phone](docs/IPHONE.md). No public TestFlight or App Store build is available yet. |

**Early beta.** Physical phone-to-phone acoustic accuracy, Bluetooth interoperability and long background sessions still need testing. See [progress and limitations](PROGRESS.md). Keep the app open while joining.

## Play one song on multiple Bluetooth speakers

Open **Home → Bluetooth speakers**. Pair the speakers in the phone’s Bluetooth settings and choose one of these methods.

| Method | How it works |
| --- | --- |
| Android system sharing | Use **Media output** or your phone’s Quick Settings. Select both speakers on supported phones, then return to SyncWave and play a local track. See [Samsung Dual Audio](https://www.samsung.com/us/support/answer/ANS10003436/) and [Pixel LE Audio sharing](https://support.google.com/pixelphone/answer/16483797?hl=en). |
| Android direct group, experimental | With system sharing off, pause playback. If the phone reports two or more separate Bluetooth media outputs, select two to four and tap **Use selected speakers**. SyncWave checks the routes silently, then schedules the same decoded audio on every accepted output. Choose **Use system audio** to leave the group. |
| iPhone | Tap **Choose audio output** and use the iOS audio picker. iOS controls which groups are available. [Share Audio](https://support.apple.com/guide/airpods/share-audio-on-iphone-or-ipad-dev3786f35c8/web) supports certain headphones. It does not group arbitrary Bluetooth speakers. |
| One phone per speaker | Pair each speaker with a different phone. Follow the party steps below. This works around single-output hardware and allows separate delay calibration on each phone. |

Pairing alone does not guarantee simultaneous playback. [Android’s audio routing policy](https://source.android.com/docs/core/audio/combined-audio-routing) and the phone’s hardware decide whether independent routes are available. Some devices report a group as a single output. The direct group uses a common start time. Speaker buffers and radio conditions can still affect audible timing. See [Bluetooth troubleshooting](docs/TROUBLESHOOTING.md#bluetooth-speaker-groups).

## First party

1. Install the same version on both phones. Use built-in speakers at a low volume. Join the same Wi-Fi or hotspot that allows devices to communicate.
2. On phone A choose **Create Party → Local network**. Open **Devices → Invite speakers**.
3. On phone B choose **Join Party**. Scan A's QR code, or enter the displayed IPv4 address, port and PIN. Grant camera access only for QR scanning. Keep the QR and PIN private.
4. Compare the verification numbers on both phones before tapping **Approve** on A. Do not accept unexpected participants.
5. On A open **Library** and import a local audio file that you have permission to share. Tap the track. Wait for file verification, native decoding and clock measurement. A future start is sent after the connected speakers are ready.
6. Open **Synchronization** to inspect the estimated error, clock offset and buffering. Use **Audio calibration** for the current output. A positive manual value makes that phone later. Acoustic suggestions require a separate recording that you provide and explicit consent to use the microphone.

| Connection | Discovery and approval | Audio and timing |
| --- | --- | --- |
| Hybrid, default | BLE pairing, approval and endpoint exchange, or QR and local discovery | LAN transfer, UDP clock, encrypted WebSocket commands |
| Bluetooth only | BLE advertising and custom GATT service | Import the byte-identical recording on each phone. BLE carries hashes, clocks and control records |
| Local network | Bonjour, QR or manual IPv4 and port | LAN transfer, UDP clock and WebSocket control. Bluetooth is optional |

Pair an external Bluetooth speaker in system settings on the phone feeding it. This connection is separate from party discovery. Recheck the output after plugging in headphones, changing a speaker or moving the listening position. Private LAN modes send approved peers a temporary copy of the selection. Use authorized files only. The app cannot retract a file already received.

## Player and speaker controls

The app has a local library, saved queues and playlists, favorites, recently played tracks, shuffle, repeat, seeking, album art when available, fades and a three-band EQ. Set software gain, mute and delay per device. Party mode sends the full mix. Stereo selects left or right. Multi-room groups gain controls. Custom placement is a visual plan. Surround uses available decoded channels or labels a stereo derivation as simulated. Sharing transport control keeps the original host responsible for the session.

The system pickers and platform decoders determine which MP3, WAV, FLAC, AAC, M4A, OGG and Opus files work. Start with PCM WAV or standard MP3. Files are limited to 512 MiB. The optional Opus transfer mode packetizes canonical 48 kHz stereo PCM16 WAV files. Other inputs use exact transfer. Playback begins after verification and buffering of the whole transfer. This version does not support live microphone broadcasting or guaranteed gapless transitions.

## Build

Use Flutter stable 3.50.4 with Dart 3.14.4 and the committed lockfile. The first build needs internet to fetch toolchains and packages. Run all commands from the checkout root. A short writable path helps on Windows.

```sh
flutter doctor -v
flutter pub get
flutter analyze
flutter test
```

### Android

Install the Android SDK platform 37, an appropriate JDK for Gradle 9.5, NDK 28.2.13676358 and CMake 3.22.1. The minimum device API is 27. Flutter supplies the Gradle launcher files on the first build. Start the app in the foreground and allow Nearby devices when prompted. On older Android versions, BLE scanning can also need Location Services.

```sh
flutter build apk --debug
flutter run -d DEVICE_ID
flutter build apk --release
flutter build appbundle --release
```

Look in `build/app/outputs/flutter-apk/` and `build/app/outputs/bundle/release/`. Sign your builds using [your own release key](docs/ANDROID.md#building-and-signing-your-own-copy). Private signing material is never included in the repository.

### iPhone

Use macOS with Xcode, the iOS SDK, Flutter and Swift Package Manager. The deployment target is iOS 15. Start with the [iPhone source](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave-source.zip) and see the [iPhone setup guide](docs/IPHONE.md) for signing on a free Personal Team. This command prepares the artwork, passes the app's Info.plist to the permission plugin, compiles the unsigned device target and opens Xcode.

```sh
bash scripts/prepare-iphone.sh
```

In Xcode choose the Runner target, your team and a unique bundle ID. Review the Audio background mode and privacy declarations. Select a physical iPhone, enable Developer Mode as required, and run. For an archive use `flutter build ipa --release` on a configured signing machine. Allow **Local Network** for LAN and **Bluetooth** for BLE. If declined, enable the relevant switch in iOS Settings. Use the system route picker or Settings to connect an external speaker. Keep discovery in the foreground. Background audio permission does not guarantee that iOS will keep networking active.

## Reproduce the native and end-to-end tests

The Kotlin checks exercise the production Android output group against simulated device routes. With Kotlin 2.4 and JDK 17 installed, run these from the repository root.

```sh
kotlinc android/app/src/main/kotlin/io/syncwave/syncwave/OutputGroup.kt test/android/OutputGroupTest.kt -include-runtime -d group-tests.jar
java -jar group-tests.jar
```

```sh
cmake -S native -B out/native
cmake --build out/native --config Debug
ctest --test-dir out/native -C Debug --output-on-failure
```

On Windows with MSVC, expose the test DLL to Flutter before running the multi-peer test. On Linux set `LD_LIBRARY_PATH` to the absolute native build directory instead.

```powershell
$env:PATH = "$PWD\out\native\Debug;$env:PATH"
flutter test --dart-define=SW_NATIVE=true -r expanded
.\out\native\Debug\simulator.exe
python -B scripts/test_timing_report.py
```

The default test command skips the separate native-library session test. For a connected phone or Android emulator run `flutter test integration_test/offline_test.dart -d DEVICE_ID`. This checks onboarding or an existing installation, library navigation, the native clock ABI, decoding, scheduling, pause and seek. The native decoder test creates a temporary WAV container of zero-valued samples and deletes it after the test. Automated tests use only silent buffers and timing data. For audible testing supply your own authorized recordings and follow the [physical device checklist](docs/DEVICE_TESTS.md).

## Engineering notes

- [Architecture, timeline and storage](docs/ARCHITECTURE.md)
- [Bluetooth service and protocol](docs/BLUETOOTH.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Simulated clock results](docs/SIMULATION.md)
- [Physical measurement template](docs/PERFORMANCE.md)
- [Dependencies and licenses](THIRD_PARTY_NOTICES.md)

## License

Copyright © 2026 SyncWave contributors. SyncWave is free software under the [GNU General Public License, version 3 only](LICENSE) (SPDX `GPL-3.0-only`). You may use, study, modify and redistribute the software under that license. Distribute covered modifications under GPLv3 and provide the corresponding source when distributing binaries. SyncWave comes without warranty. Third-party components retain [their respective notices](THIRD_PARTY_NOTICES.md).

The [release source](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave-source.zip) includes the Flutter project, native source, build scripts, platform projects and lockfile. Please include a reproducible example in bug reports, and omit private recordings, pairing codes, addresses and signing keys.
