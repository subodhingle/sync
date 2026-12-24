# Troubleshooting

| Symptom | Check |
| --- | --- |
| No nearby parties | Keep both apps open. Allow Bluetooth for BLE and Local Network on iOS. Check that the host is advertising. Use a QR code or the private IPv4 address and port if multicast is blocked. |
| LAN pairing fails | Check both devices are on the same subnet, that the router allows client-to-client traffic, and that the displayed address is the Wi-Fi or hotspot interface. Disable guest isolation for your own test network or use another network. A VPN can change routing. |
| BLE host is unsupported | Some Android phones cannot advertise. Try another host or create a LAN-only party. For a paired external speaker, use system audio settings independently. |
| Join request remains pending | Compare verification codes. Only the host can admit devices. Check session lock, group size, PIN, expiry and recent pairing attempts. Leave and join again after the host creates a new party. |
| Waiting for ready | Check the client phase. BLE requires the identical file including tags. For LAN allow storage for the full file and optional converted audio. Use a supported decoder and keep the app open. Remove a stalled client if needed. |
| Sound is late or echoing | Start on built-in speakers. Check underruns and RTT. Flat EQ and zero manual delay provide a baseline. Recalibrate after route changes. A positive delay shifts that phone later. External speakers may change latency dynamically. |
| Calibration rejects a measurement | Confirm consent and microphone access. Use a distinctive existing recording, silence other sources and avoid moving the phone. Disable system audio enhancements if appropriate. Reject suspicious matches. |
| Playback pauses on lock or interruption | Restart from the foreground. Check focus, route, media permissions and battery saver. Network work can be suspended by the OS even while audio continues. |
| First build stalls | Check access to pub.dev, Google's SDK and Maven servers, Maven Central, Gradle and Flutter artifacts. Install the SDK, NDK and CMake from Android Studio. Keep the checkout outside write-protected folders and use a short build path. |
| iOS permission always declined | Close the project and reopen it with `bash scripts/prepare-iphone.sh` so Swift Package Manager sees the app’s Info.plist. Rebuild and inspect the app permissions in Settings. See the [iPhone guide](IPHONE.md). |
| Native library missing in desktop tests | Build the native CMake Debug target and expose its DLL or shared library directory to the test process. Mobile apps package the library through the platform projects. |
