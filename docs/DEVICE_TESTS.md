# Physical device checklist

These are instructions for a new test run. No physical result is implied. Use [the report template](PERFORMANCE.md) for every run. Check boxes only after observing the expected behavior. Record a failure, limitation or blocked test explicitly.

## Prepare

- [ ] Install the same app revision on each phone. Record build type, hardware, OS, exact route, Bluetooth accessory model, network, battery saver and background settings. Use a release or profile build for timing.
- [ ] Give each phone a short alias such as A or B. Keep PINs, QR images, addresses, names and media out of shared reports. Verify no party or fake timing readings appear on first launch.
- [ ] Select a local, non-DRM recording you own and have permission to play and share with these participants. Supply a second, different recording for mismatch tests. Use existing user recordings only. No online catalog, generated signal or bundled test audio is required.
- [ ] Set comfortable low volume. For baseline trials use the built-in speakers, Party mode, flat EQ, zero manual delay, identical gain and no optional transcoding. Mark speaker and microphone positions. Keep those positions fixed across repeated runs.
- [ ] Turn off cellular data and internet access while keeping the local network functional. Confirm local import, playback, pause, resume and seek on each phone independently. Repeat with denied camera, microphone and Bluetooth permissions. Local playback should still work. Re-enable optional permissions as needed.

## Two-phone baseline

1. On A, choose **Create Party → Local network**. Open **Devices → Invite speakers**. On B, choose **Join Party → Scan a party code** on the same LAN. Repeat in separate sessions using Nearby and manual IPv4 address, port and PIN.
2. Confirm a wrong PIN cannot join. Reject one correct request. Try again and approve B. Confirm both device lists show just A and B with the correct operating systems and connection types. Withhold approval to verify no file or playback control reaches an unapproved device.
3. Import a permitted recording on A from the system picker. Choose it for playback. Verify B obtains the selection, verifies it and becomes ready before the first scheduled start. Record import, transfer, decode, READY, commit and first-audible timing separately wherever observable.
4. Repeat the start at least 20 times per combination, then exercise pause, resume, seek in both directions, stop, restart, next and previous. Measure arrival spread at the outputs with the method below. Record audible artifacts and any failed or late commands even if the final positions converge.
5. Start a new session on A and begin playback before joining B. Verify B enters at the current timeline position when ready and does not restart A. Temporarily disconnect B from the network and restore it. Measure recovery and check the list for duplicates. Repeat by disconnecting A. Record how each phone handles host loss and termination.
6. Lock the party, try another join, remove B and attempt an automatic rejoin with its old credentials. Verify credentials no longer authorize access and the locked party blocks new requests. End the party. Confirm old invitations fail. Check the automatic expiry path on a separate run.
7. Test master and per-device gain, mute and delay. Confirm the app does not change system volume. Delegate playback to B, verify allowed controls and confirm B cannot approve other devices. Test a new controller and revocation. Verify the host remains the clock and file source.
8. Reverse the host and client roles. Create a separate report for each direction, connection mode and audio route.

## Coverage matrix

| Done | Configuration | Additional checks |
| --- | --- | --- |
| [ ] | Two Android phones | Test different vendors and Android generations. Check nearby permissions, media notification controls, focus loss and wired unplug. |
| [ ] | Two iPhones | Test Bluetooth and Local Network prompts, denial and recovery through Settings, Bonjour, route selection, interruptions and lock screen. |
| [ ] | Android host, iPhone client | Repeat local, hybrid and Bluetooth-only. Deny camera and enter the invitation manually. |
| [ ] | iPhone host, Android client | Repeat all modes with iOS in front during discovery. Test an interruption during prepare and another during playback. |
| [ ] | Five mixed phones | Add peers serially and then simultaneously. Include a slow peer. Confirm the readiness barrier, unique participants and stable playback under repeated commands. |
| [ ] | Ten mixed phones | One host and nine clients. Record actual connection capacity, failed joins, CPU, battery, memory, temperature, buffers and underruns. Test lower BLE limits without assuming all ten can connect. |
| [ ] | Android and iPhone hotspots | Test a hosting hotspot and a separate hotspot owner. Disable internet uplink if the OS permits. Repeat with direct address if multicast is blocked. Note client isolation separately. |
| [ ] | Hybrid | Select a Bluetooth result, enter the PIN and confirm the LAN endpoint is exchanged. Record the active control and transfer routes. Remove Wi-Fi and check for a clear failure or recovery without sending music over BLE. |
| [ ] | Bluetooth only | Disable Wi-Fi and cellular data. Import different files under the same display name, then import identical bytes. Verify mismatch blocks READY. Check each scheduled control, temporary loss, reconnection and the full timing distribution. |
| [ ] | Bluetooth speakers | Connect one external speaker per phone using OS settings. Repeat before and after calibration. Change accessory or disconnect it mid-playback. Check route identification, silence or pause on unplug and profile selection. |
| [ ] | Wired and mixed outputs | Test speaker, wired and Bluetooth routes together. Check route-specific latency estimates, saved adjustments, stereo L/R assignments and per-room gain. |
| [ ] | Screen locked | Lock host only, client only and all devices. Check background playback, lock-screen transport and recovery after unlocking. Document OS suspension or battery restrictions. |
| [ ] | Playback formats | Use authorized existing MP3, WAV, FLAC, AAC, M4A, OGG and Opus files as available. Mark unsupported combinations. Compare optional Opus transfer for eligible WAV with direct copy. |
| [ ] | Speaker layouts | Use identifiable user-provided channels. Confirm channel assignment, multiple phones per channel, room gain, custom placement and explicit simulated-surround labeling when applicable. |
| [ ] | Sixty-minute soak | Use a suitable authorized long source or repeated queue. Sample positions and acoustic timing at regular intervals. Record dropouts, cumulative slope, repeated starts, underruns and battery change. |

## Multiple Bluetooth speakers on one phone

1. Start with the volume low and an authorized local file. Record the phone model, OS, speaker models, media profiles and whether the phone offers system sharing. Test connecting each speaker individually.
2. Try the system output picker with two speakers. Compare the listed routes to the phone’s media controls and listen separately at each speaker. A group can be reported as one output.
3. Turn off system sharing. Pause playback, select two independent Bluetooth media outputs and apply the direct group on Android. Check both play the same file. Repeat with three and four outputs only where supported. Verify unsupported or redirected combinations fail before playback.
4. Pause for more than three seconds, resume, seek, change tracks, and turn one speaker off during playback. Confirm an invalid direct route pauses the group without moving audio to the handset. Reconnect, recheck the group, and verify **Use system audio** restores normal playback.
5. Check iPhone route changes, dismissal of the picker and reconnection. Where simultaneous routing is unavailable, use a separate phone per speaker. Record acoustic results separately using the procedure below.

## Calibration and independent acoustic checks

1. Record a baseline with automatic output estimates only. Check the app's displayed route and verify a missing value is distinguishable from a genuine zero. Test ±1, ±5, ±10 ms and range limits. A positive manual delay should move that device later. Reset before comparing baselines.
2. For optional microphone calibration, obtain consent from everyone nearby. Place the host at the listening position. Choose **Audio calibration → Measure speakers**, provide an eligible short distinctive recording you own, and grant the microphone only for this task. Test cancellation, denial, silence and noisy surroundings. An ambiguous result should not be applied silently.
3. Reject one suggestion. Confirm settings are unchanged. Repeat and accept a valid suggestion, then confirm it survives a restart for the same route. Change outputs, inspect each profile and repeat calibration. Check no temporary microphone recording remains in application storage.
4. Independently validate simultaneous playback using microphones recorded on a single multi-channel interface with a common sample clock, one near each output at matched distances. Obtain permission for any recording. Do not compare timestamps from separately started phone recorders. Measure and document channel skew, distance differences and timing uncertainty. For a listening-position experiment, measure each output's arrival at that specific position using isolated device slots with known intended offsets. Label this separately from the simultaneous-output test.
5. Locate a distinctive segment of the supplied recording on each channel using normalized cross-correlation against the same reference window. Inspect peaks for clipping, reflections, repetition and microphone bleed. Reject ambiguous windows with a logged reason and repeat the observation. For a common sample rate `Fs`, calculate signed error as `1000 × (clientSample − referenceSample) / Fs` ms. Subtract any intentional slot spacing when measuring sequentially. Keep raw arrival spread and any geometry-corrected results separate.
6. Repeat after calibration with the same locations and source. Record median, P95 and maximum errors, coverage and failure counts. Retain timing numbers and discard microphone recordings after processing. Software position estimates and BLE round-trip measurements are separate diagnostics.
