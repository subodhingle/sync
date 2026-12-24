# Install SyncWave for Android

**Android 8.1 or newer** on ARM64, ARMv7 or x86-64. This beta is distributed through GitHub Releases.

1. Open [the release](https://github.com/subodhingle/sync/releases/tag/v0.2.0) on your phone. Choose **SyncWave.apk**. The APK works across the supported architectures. Choose SyncWave-source.zip only if you want the source code.
2. Open the downloaded file. If Android asks, allow the browser or Files app you used to install this app. Leave Play Protect enabled. After installation, turn the temporary permission back off in Settings.
3. Open SyncWave. Connect both phones to the same Wi-Fi or hotspot. Select **Create Party → Local network** on one phone and **Join Party** on the other. Compare the verification digits before approval. Import an authorized local track on the host.

If your device policy or local Android developer verification rules block the installation, follow the device's official guidance. Do not disable security services. See [Android's distribution guide](https://developer.android.com/distribute/marketing-tools/alternative-distribution).

## Updates and previous builds

Keep the signed installation in place when upgrading to a newer release from this repository. A debug installation or a fork can have a different signing identity. If Android rejects an update for that reason, first preserve your original music files and any important settings. Removing the previous app erases its private data.

The release includes **SHA256SUMS.txt**. You can compare the APK against the published SHA-256 digest from a computer with `Get-FileHash SyncWave.apk` or `shasum -a 256 SyncWave.apk`. Developers can verify the certificate with `apksigner verify --print-certs SyncWave.apk`. Use the official release page to check the expected certificate.

## Building and signing your own copy

Use the [build instructions](../README.md#build). Run `flutter build apk --release` and sign the result with your own Android key using [apksigner](https://developer.android.com/tools/apksigner). The app intentionally has no hardcoded keystore. The [Windows signing helper](../scripts/sign-android.ps1) expects Android SDK Build Tools 36.0.0, JDK keytool on PATH, and the ANDROID_HOME environment variable. It checks alignment, refuses to overwrite an existing output, and verifies the resulting signature.

For a **new fork's first release only**, use `./scripts/sign-android.ps1 -InitializeKey`. For subsequent releases, keep the key and run `./scripts/sign-android.ps1 -Destination release-output/SyncWave-next.apk` from the checkout root. Increase the version code before distribution. Use your own application ID for independently distributed forks.

The signing helper uses a private directory under the Windows user's `.android` directory. The PKCS12 password is protected for that Windows account using DPAPI. Securely back up your key and recoverable password separately before moving or resetting the machine. A DPAPI file alone is not a portable backup. Do not post passwords, keys, or backup files to issues, release assets, or the repository. See [Android's signing guidance](https://developer.android.com/studio/publish/app-signing).
