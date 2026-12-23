# Bluetooth and local discovery

## Set up two phones

1. Turn Bluetooth on in system settings. Keep both apps open while finding and pairing phones. You do not need to pair one phone with the other in the system device list.
2. Choose **Create Party**. Choose **Hybrid** for automatic file sharing on local Wi-Fi or a hotspot. Choose **Bluetooth only** when each phone already has an identical, authorized local file. Import the file on every phone through Library. Re-encoding a song or changing its tags changes its byte hash.
3. On the other phone open **Join Party → Nearby parties**. Pick a result under **Bluetooth**, enter the private PIN from the host, then choose **Ask to join**. Android advertisements can appear under a generic name. Confirm the intended party and verification code with the host before approving anyone.
4. For Hybrid, both phones also need a reachable local IP path. A hotspot that isolates clients can block it. A client may need to join Wi-Fi or the hotspot manually. The phone's OS owns that choice.
5. To use an external Bluetooth speaker, connect it to its own phone in system settings and make it that phone's media output. This is independent of the app's BLE control link. Check the route on the sync dashboard and repeat calibration.

If permission was denied, open system settings for SyncWave, allow nearby devices or Bluetooth, return to the foreground and scan again. Android 11 and earlier can require location access and Location Services for scanning. See [Android Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions). iOS can require Local Network access for Hybrid. Discovery runs in the foreground. Keep phones awake for the first trial and review [Apple’s CoreBluetooth background restrictions](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html).

If advertising fails, test another host or choose **Local network** and use the QR code or enter the host's IPv4 address and port. A device can support scanning without supporting peripheral advertising. iOS and Android can impose lower simultaneous connection limits than the app.

## Radio protocol

The Flutter plugin [bluetooth_low_energy](https://pub.dev/packages/bluetooth_low_energy/versions/6.2.1) provides the host's peripheral role and the client's central role. Android uses its native BLE APIs and iOS uses CoreBluetooth. The app never stores platform radio addresses as participant identities. Nearby handles expire on a new scan. Device names and advertised session IDs are public discovery hints.

The primary service UUID is `37270000-65b8-46e6-aeef-a9e9989fab54`. Each characteristic replaces the last four digits of the first UUID segment with the hexadecimal code below. Codes are fixed in `lib/services/bluetooth/link.dart`.

| Code | Field | Access | Role |
| --- | --- | --- | --- |
| 0001 | Session | Read | Temporary public session ID |
| 0002 | Host | Read | Public party name |
| 0003 | Client | Write | Encrypted hello and client identity |
| 0004 | Request | Write | Version handshake and requests |
| 0005 | Authorization | Write, notify | PIN exchange, decisions, ACKs and end |
| 0006 | Clock | Write, notify | Four-timestamp probes and replies |
| 0007 | Playback | Write, notify | Scheduled transport commands, mix, control |
| 0008 | Status | Write, notify | Device state and group updates |
| 0009 | File | Write, notify | File identifier, prepare and ready |
| 000A | Endpoint | Notify | Hybrid network connection details |
| 000B | Capabilities | Read | Protocol marker and supported transports |

The host advertises only the service UUID on Android. The plugin's name option would change the Android adapter name. iOS can include a short local name. The client reads the public fields, subscribes to notifications, then starts the handshake. The PIN, music and endpoint are absent from advertisements. The characteristics carry control records only. Speaker audio uses a phone's normal media output.

### Authentication and delivery

- Each link has an independent [SRP-6a](https://www.rfc-editor.org/rfc/rfc5054.html) exchange through [dsrp](https://pub.dev/packages/dsrp). The server creates a fresh, memory-only verifier from the temporary PIN. Both sides use RFC 5054 Appendix A group 4 and SHA-256. The client verifies the server's proof before passing application commands.
- [cryptography](https://pub.dev/packages/cryptography) supplies HKDF-SHA256 and ChaCha20-Poly1305. The two directions, comparison value and transports are domain-separated. Both directions begin at record zero with fresh keys. The implicit counter increments per authenticated record. A corrupt, replayed or skipped record terminates the connection. Retries repeat the same ciphertext without producing a new record. The six-digit comparison value is separate from the PIN.
- The transport limits new BLE attempts to 18 per minute across all handles and at most nine simultaneous remote links. Host approval and session policy apply above this layer. A person with the PIN can establish a mutually authenticated transport, so share it privately and check the peer before approving. Hiding a device name or being physically nearby does not establish identity. This implementation has not had an independent security review.
- For payloads, the encrypted JSON byte limit is 8192 bytes before the 16-byte authentication tag. Each fragment starts with three big-endian unsigned 16-bit fields for record ID, zero-based part index and part count. Record IDs wrap, independently of the encryption counter. Fragment payloads fit the OS characteristic write or notification size. The minimum 20-byte ATT payload leaves 14 data bytes per fragment.
- The receiver accepts out-of-order fragments for its current record and ignores repeats. A zero index and count with no payload acknowledge receipt. Client writes request ATT responses. Host notifications wait for a record ACK and allow two retransmissions after two-second timeouts. An ACK confirms receipt of bytes only. The playback barrier separately requires each device to verify and prepare the selected file.
- A partial record expires after 15 seconds. Idle links use encrypted keepalives and a watchdog. iOS peripheral disconnection is inferred from loss of the authorization subscription or timeout. Reconnecting establishes fresh keys. The scan window is 40 seconds.
- Measured Bluetooth round trips include Flutter, GATT, queueing and encryption overhead. They are useful for scheduling and diagnostics. Acoustic error requires an independent arrival-time measurement.

## Bonjour and local network

The [nsd](https://pub.dev/packages/nsd/versions/5.0.1) plugin registers `_syncwave._tcp` with the chosen ephemeral playback-control port. Only private or link-local IPv4 endpoints are accepted. Multicast filtering, IPv6-only networks and client isolation can prevent discovery. Manual entry can bypass a multicast filter when direct unicast traffic is allowed. Discovery names are untrusted and no credentials are published. Use [physical checks](DEVICE_TESTS.md) to verify both directions on real phones.
