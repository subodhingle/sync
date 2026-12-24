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

## Bluetooth speaker groups

| Symptom | What to do |
| --- | --- |
| Two paired speakers, one listed | In Bluetooth settings, check that both devices are connected for media. Open **Bluetooth speakers** and tap refresh. Some phones and stereo pairs appear as a single media route. Look for system sharing in Quick Settings. |
| Media output opens Bluetooth settings | Android’s output switcher is unavailable. On supported phones use the media controls in Quick Settings while playing. |
| Android rejects a direct group | Stop system sharing, pause SyncWave and try two separately connected speakers. The phone must honor each requested output. If it redirects both streams to one device, use system sharing or a separate phone for each speaker. |
| Playback stops after disconnecting a speaker | Reconnect it, refresh the list and tap **Recheck group** or select both again. **Use system audio** returns control to Android. Choose the song again if needed. |
| Speakers sound out of sync | Bluetooth devices can introduce different buffering delays. Use one phone per speaker and calibrate each phone separately. The direct group shares one mix and does not provide per-speaker delay adjustment. |
| No iPhone group option | Select a supported group in the system picker or use one phone per speaker. The Bluetooth-only party setting joins phones and requires an identical recording on each phone. |
