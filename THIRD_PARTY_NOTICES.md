# Third-party dependencies

The Flutter checkout and downloaded package sources were checked against the versions in [pubspec.lock](pubspec.lock). The table lists direct runtime dependencies. See **Settings → Open-source licenses** for the Flutter registry of package notices. Review all native notices and SDK terms again before publishing a binary.

| Component | Version | License and role |
| --- | --- | --- |
| [Flutter](https://github.com/flutter/flutter) and Dart | 3.50.4 / 3.14.4 | BSD-3-Clause framework and language SDK, bundled components retain their licenses |
| [material_ui](https://pub.dev/packages/material_ui) | 1.14.0 | BSD-3-Clause, Material components |
| [flutter_riverpod](https://pub.dev/packages/flutter_riverpod) | 3.5.0 | MIT, state |
| [go_router](https://pub.dev/packages/go_router) | 18.2.1 | BSD-3-Clause, navigation |
| [drift](https://pub.dev/packages/drift) and [sqlite3](https://pub.dev/packages/sqlite3) | 2.36.0 / 3.9.4 | MIT wrappers, upstream SQLite public domain |
| [file_picker](https://pub.dev/packages/file_picker) | 13.6.3 | MIT, user-selected local files |
| [path_provider](https://pub.dev/packages/path_provider) | 2.1.7 | BSD-3-Clause, private directories |
| [permission_handler](https://pub.dev/packages/permission_handler) | 13.1.1 | MIT, platform permissions |
| [record](https://pub.dev/packages/record) | 7.2.0 | BSD-3-Clause, optional local PCM capture |
| [qr_flutter](https://pub.dev/packages/qr_flutter) | 4.1.0 | BSD-3-Clause, invite rendering. Older release, widget rendering covered in the host workflow |
| [mobile_scanner](https://pub.dev/packages/mobile_scanner) | 7.5.1 | BSD-3-Clause wrapper. Android uses Google ML Kit and its separate [terms](https://developers.google.com/ml-kit/terms). Apple uses platform frameworks |
| [battery_plus](https://pub.dev/packages/battery_plus) | 7.1.2 | BSD-3-Clause, optional status |
| [nsd](https://pub.dev/packages/nsd) | 5.0.1 | MIT, mDNS and Bonjour |
| [bluetooth_low_energy](https://pub.dev/packages/bluetooth_low_energy) | 6.2.1 | MIT, Android and iOS central and peripheral roles |
| [dsrp](https://pub.dev/packages/dsrp) | 0.5.5 | Apache-2.0, SRP-6a. Pre-1.0, pin and review upgrades |
| [cryptography](https://pub.dev/packages/cryptography) | 2.9.0 | Apache-2.0, authenticated encryption and HKDF |
| [crypto](https://pub.dev/packages/crypto) | 3.0.8 | BSD-3-Clause, file hashes |
| [ffi](https://pub.dev/packages/ffi) | 2.2.0 | BSD-3-Clause, native memory helpers |
| [opus_codec_dart](https://pub.dev/packages/opus_codec_dart) | 4.0.0 | BSD-2-Clause binding and build hook, [libopus 1.6.1](https://opus-codec.org/license/) BSD-3-Clause with separate patent grants |
| [Google Oboe](https://github.com/google/oboe) | 1.11.2 | [Apache-2.0](https://github.com/google/oboe/blob/main/LICENSE), Android low-latency output |

Android MediaCodec, AAudio, Apple AVFoundation, Core Audio, CoreBluetooth and the mobile SDKs are platform components under their respective SDK agreements. Android NDK libc++ is distributed under the [LLVM license with exceptions](https://llvm.org/LICENSE.txt). Development dependencies include Flutter test and integration test packages and flutter_lints. This project uses its own windowed sinc filter. No SpeexDSP source is bundled.

The [Snapcast architecture](https://github.com/snapcast/snapcast) was consulted as a design reference only. No Snapcast code or binaries are included. No music or user recordings are distributed with this repository.
