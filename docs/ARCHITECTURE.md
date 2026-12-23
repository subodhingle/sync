# Architecture

## Ownership and state

Flutter uses Material 3, GoRouter, and a Riverpod-owned AppState. Screens under `lib/features` observe the coordinator in `lib/providers/app.dart`. It delegates discovery, secure transport, transfer, calibration, audio and timing to separate services. The host owns queue selection and the authoritative timeline. An approved delegate can request transport actions. The host validates the sender, serializes the resulting command and retains membership authority. The session is not migrated when its host exits.

Drift opens a private SQLite database on a background isolate. The database stores the random app ID, library metadata and relative filenames, playlists, EQ, recent party names, preferences and route delays. Imported files live in Application Support. Received media is separate, under a temporary session directory cleared on initialization, replacement and exit. Credentials are in memory. The host session ends after eight monotonic hours. Android backups are disabled. Platform-managed storage, caches and backups should be reviewed before release. There is no app-managed upload.

## Joining and authorization

A host binds a TCP listener and tries UDP on the same ephemeral port. Bonjour advertises `_syncwave._tcp`. Discovery hints are untrusted. QR and manual paths require a numeric local IPv4 destination, user port and six-digit PIN. The QR is a bearer invitation for the PIN step and is sensitive. No network service is needed for BLE-only mode.

LAN uses WebSocket framing over local TCP with encrypted application records. The pairing proof exchange precedes encryption. Each connection performs SRP-6a via dsrp, derives directional keys via HKDF and uses authenticated ChaCha20-Poly1305 records. The ordered receive counter and playback sequence reject stale records. The application requires human approval after pairing. The host admits at most nine remote speakers and rate-limits new connections. A random token authorizes reconnection and is revoked on removal. Locking the party rejects fresh requests. A removed party member who still knows the PIN may request approval again when the party is unlocked. End the party to invalidate the invitation.

Approved LAN peers get separate random UDP keys and routing tags through the encrypted channel. Probe packets carry a new nonce, an authentication tag and an increasing request time. Clients accept only outstanding probes. Host and clients fall back to the ordered channel if UDP fails. The hybrid BLE approval hands off the local endpoint and temporary credential and the client repeats pairing on LAN. See [BLE details](BLUETOOTH.md).

## Preparing a selection

1. The host imports a picker-selected file and hashes its bytes with SHA-256. Each selection has a generation number. A new generation cancels old senders.
2. LAN senders maintain at most four unacknowledged 96 KiB blocks per connection. An offset mismatch, size violation or digest failure prevents READY. ACK timeouts abort a stalled transfer. After reconnect, the current selection is offered again from the start.
3. Optional Opus mode creates length-prefixed 20 ms frames in a worker isolate for canonical 48 kHz stereo PCM16 WAV input. The receiver verifies the encoded stream and rebuilds locally decodable WAV, removing the audio-mode encoder lookahead and trimming the tail. This trades network size for CPU, storage and a lossy conversion. Both encoding and receive buffering finish before playback. BLE-only mode compares the original bytes by hash and never transfers audio.
4. Native prepare primes decoded pages. READY requires the active track, a prepared decoder and enough clock samples. The host commits only when all current members have reported ready. The lead includes measured RTT, jitter, output latency and manual offset. Late joiners get a projected position at a new deadline. Existing phones keep playing.

## Clocks and presentation

The model follows the continuous clock alignment and timestamped playout ideas described by [Snapcast](https://github.com/snapcast/snapcast) and its [protocol notes](https://github.com/snapcast/snapcast/blob/develop/doc/binary_protocol.md). The wire protocol, renderer and estimator here are independent implementations.

All scheduling units are monotonic microseconds. On Android the native epoch uses System.nanoTime and AAudio presentation timestamps. iOS uses process-relative mach_absolute_time and Core Audio render host times. Dart aligns a Stopwatch to the native domain with the lowest round trip of seven bridge calls and periodically refreshes the mapping. Dart timers collect observations and initiate preparation. The render callback chooses the actual sample boundary.

For client send a, host receive b, host send c, client receive d, the estimator uses offset = ((b−a) + (c−d))/2 and RTT = (d−a) − (c−b). C++ discards invalid timestamps, retains up to 32 samples, selects the fastest subset and filters offsets using the median and median absolute deviation. Spaced anchors feed a least squares skew estimate bounded to ±500 ppm. The model maps both directions around the current epoch. Initial readiness requires 20 observations or 28 under high jitter or RTT. Confidence is a heuristic, not a measured probability. A systematically asymmetric link can bias any four-time estimate.

The native renderer receives the desired audible deadline plus the signed per-route delay. It compares this against predicted presentation time and accounts for the frame offset inside the buffer. Do not subtract the device latency again in Dart. Android uses Oboe and a decoder worker backed by MediaExtractor and MediaCodec. iOS uses an AVAudioEngine source node, AVAudioFile and AVAudioSession. AVAudioPlayerNode is used for offline reference rendering. The renderer uses preallocated PCM pages, a windowed sinc filter and atomic control state. Large timeline changes crossfade the old and new positions. A missing page advances the cursor through silence and raises the read-ahead target.

The Correction policy in `lib/services/synchronization/clock.dart` has configurable 2, 10 and 30 ms bands. Small errors use estimated clock skew, larger ones adjust the playback rate, and errors over 30 ms schedule a new position with a cooldown. Measured status is an estimate that includes platform callback timing. It cannot see downstream wireless speaker buffering.

## Acoustic measurement

The user confirms microphone use, selects an existing recording, and keeps the host at the listener position. Members render that selection in successive solo slots. The host records mono PCM into memory, correlates an energetic reference window against each slot, rejects weak matches, and computes suggested delays relative to the first phone. A common capture offset cancels for stable audio routes. Accepting the proposal saves the route-specific adjustments. Declining discards them. Mic data is not saved as an audio file. A device may change its output when the microphone is opened. Check the resulting route and repeat if needed.

## Trust and release review

This implementation uses library cryptography with a project-specific framing and session protocol. Independent security review is outstanding. Use trusted local networks and check the verification digits with the person joining. The server limits records after WebSocket reassembly and cannot prevent resource exhaustion by every malicious LAN participant. No DRM or protected service capture is implemented. Physical testing, platform permissions, distribution signing and current store disclosures remain release gates.
