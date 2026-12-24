# Use SyncWave on your own iPhone

There is no public TestFlight or App Store link yet. You can sign and run the source on your own iPhone with a free Apple account. This requires a Mac. An unsigned build cannot be installed by tapping it in Safari.

## What you need

- An iPhone with iOS 15 or newer, a Mac and a USB cable.
- A free Apple account. [Apple’s Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account/) include a seven-day provisioning period. Run the app from Xcode again to renew it.
- [Xcode](https://developer.apple.com/xcode/) with iOS support and [Flutter for iOS](https://docs.flutter.dev/platform-integration/ios/setup). Use Flutter 3.50.4 and Dart 3.14.4. This project uses Swift Package Manager. Open Xcode once to install components and complete the setup.

## Install from the source

1. [Download the iPhone project](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave-source.zip) on the Mac and unzip it into a new folder. In Terminal, type `cd ` with a trailing space, drag the extracted folder containing `pubspec.yaml` into Terminal, then press Return.
2. Close any copy of this project already open in Xcode. Run the following command. It resolves the locked packages, prepares the icons, compiles the iOS device build and opens a new Xcode window with the app’s permission settings. Use this command again when reopening the project.

   ```bash
   bash scripts/prepare-iphone.sh
   ```

3. In **Xcode → Settings → Accounts**, sign in with your Apple account. Connect the iPhone, unlock it and trust the Mac when prompted. Follow [Apple’s Developer Mode guide](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) if the phone requests it.
4. Select the blue **Runner** project and then the **Runner** app target. Under **Signing & Capabilities**, enable automatic signing, choose your **Personal Team** and change the bundle identifier to a unique value, such as `com.yourname.syncwave.local`. If Xcode reports that this identifier is already taken, change it.
5. Select the connected iPhone as the destination. For a build that launches away from Xcode, choose **Product → Scheme → Edit Scheme → Run → Info**, set the build configuration to **Release**, and clear **Debug executable**. Choose **Product → Run**. If prompted, trust only your own developer profile in **Settings → General → VPN & Device Management**.
6. Open SyncWave. Allow Local Network when joining over Wi-Fi, Bluetooth for nearby discovery, and Camera only if scanning an invitation. Microphone access is optional and only used for acoustic calibration.

## First connection

For external speakers, connect them in iOS Settings, then open **Bluetooth speakers → Choose audio output** in SyncWave. Tap the output icon in the sheet. The list shows the active output reported by iOS. It may represent a whole system group. iPhone cannot independently route music to arbitrary pairs of Bluetooth speakers. Pair each one to a separate phone if needed.

Connect both phones to the same Wi-Fi or hotspot. On one choose **Create Party → Local network**. On the other choose **Join Party** and scan the host's QR code or enter its address and PIN. Compare the verification digits, approve the phone, and import an authorized recording on the host. See [troubleshooting](TROUBLESHOOTING.md) if a device does not appear.

## For maintainers

The [iPhone build workflow](https://github.com/subodhingle/sync/actions/workflows/iphone.yml) uses an Apple Silicon or Intel macOS runner, verifies the pinned Flutter SDK, and checks the clock exports in the device binary. It uses no signing keys. The [unsigned device build](https://github.com/subodhingle/sync/releases/download/v0.2.0/SyncWave-unsigned-ios.zip) is a developer artifact. Use the source and signing steps above for installation.

For a public beta, an enrolled [Apple Developer Program](https://developer.apple.com/programs/) account, a registered bundle identifier, an App Store Connect record and a signed archive are needed. Use a Mac with the correct team, review privacy and encryption disclosures, archive the app and submit for [TestFlight external testing](https://developer.apple.com/testflight/). Complete Apple's review requirements before sharing a public invitation. Review GPLv3 compatibility with the chosen distribution terms before publishing. Never add Apple signing certificates or account credentials to this repository.
