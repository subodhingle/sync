# SyncWave · Sync App

SyncWave turns a group of Android phones and iPhones into synchronized speakers for a recording you select. One phone hosts the timeline. Each speaker buffers locally, measures the host clock and schedules native rendering. No account, cloud service, bundled music or internet connection is required during use.

**Development build.** A desktop test runs the Flutter session coordinator with three encrypted peers and silent output adapters. Android emulator checks cover startup, navigation and silent scheduled playback using the real native bridge. Phone-to-phone acoustic accuracy, Bluetooth interoperability, long background sessions and iOS compilation are still unverified. See [progress and limitations](PROGRESS.md).

## First party

1. Install the same revision on both phones. Use built-in speakers at a low volume. Join the same non-isolating Wi-Fi or hotspot.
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
flutter build appbundle --release
```

Look in `build/app/outputs/flutter-apk/` and `build/app/outputs/bundle/release/`. The release build has no upload key configured. Follow [Flutter's Android signing instructions](https://docs.flutter.dev/deployment/android#sign-the-app) before distributing. Keep signing material outside source control.

### iPhone

Use macOS with Xcode, the iOS SDK, Flutter, Swift Package Manager and CocoaPods for plugins that need it. The deployment target is iOS 15. The commands below prepare the artwork and give the permission plugin the correct usage descriptions.

```sh
export PERMISSION_HANDLER_INFO_PLIST="$PWD/ios/Runner/Info.plist"
flutter pub get
dart ios/tool/icons.dart
flutter build ios --debug --no-codesign
open ios/Runner.xcworkspace
```

In Xcode choose the Runner target, your team and a unique bundle ID. Review the Audio background mode and privacy declarations. Select a physical iPhone, enable Developer Mode as required, and run. For an archive use `flutter build ipa --release` on a configured signing machine. Allow **Local Network** for LAN and **Bluetooth** for BLE. If declined, enable the relevant switch in iOS Settings. Use the system route picker or Settings to connect an external speaker. Keep discovery in the foreground. Background audio permission does not guarantee that iOS will keep networking active.

## Reproduce the native and end-to-end tests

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
