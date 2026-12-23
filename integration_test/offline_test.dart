import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:syncwave/main.dart' as app;
import 'package:syncwave/models/models.dart';
import 'package:syncwave/services/audio/audio.dart';
import 'package:syncwave/services/synchronization/clock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Start offline, navigate to the library and inspect this phone', (
    tester,
  ) async {
    app.main();
    Future<void> waitFor(Finder target) async {
      for (int i = 0; i < 150 && target.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(target, findsWidgets);
    }

    Future<void> open(String label) async {
      final target = find.text(label).first;
      await waitFor(target);
      await tester.ensureVisible(target);
      await tester.pumpAndSettleForNavigation();
      await tester.tap(target);
      await tester.pumpAndSettleForNavigation();
    }

    for (int i = 0; i < 150; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Create Party').evaluate().isNotEmpty) break;
      if (find.text('Get started').evaluate().isNotEmpty) {
        await open('Get started');
        await open('Continue');
        break;
      }
    }
    await waitFor(find.text('Create Party'));
    await open('Library');
    await waitFor(find.text('Add local music'));
    await open('Settings');
    await waitFor(find.text('Audio calibration'));
    await open('Audio calibration');
    await waitFor(find.text('Manual delay'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Native clock and silent scheduled render, pause and seek', (
    tester,
  ) async {
    final sync = ClockSync();
    addTearDown(sync.dispose);
    for (int i = 1; i <= 20; i++) {
      final a = i * 100000;
      expect(sync.sample(a, a + 4100, a + 4200, a + 300), isTrue);
    }
    expect(sync.ready, isTrue);
    expect(sync.local(1004000), 1000000);

    // The platform decoder accepts a path. Wrap only zero-valued samples
    // in a temporary PCM container. The test has no microphone or music.
    final folder = await Directory.systemTemp.createTemp('silent-buffer-');
    final audio = Audio();
    try {
      final b = ByteData(44 + 48000 * 4 * 6);
      b.setUint32(0, 0x52494646);
      b.setUint32(4, b.lengthInBytes - 8, Endian.little);
      b.setUint32(8, 0x57415645);
      b.setUint32(12, 0x666d7420);
      b.setUint32(16, 16, Endian.little);
      b.setUint16(20, 1, Endian.little);
      b.setUint16(22, 2, Endian.little);
      b.setUint32(24, 48000, Endian.little);
      b.setUint32(28, 192000, Endian.little);
      b.setUint16(32, 4, Endian.little);
      b.setUint16(34, 16, Endian.little);
      b.setUint32(36, 0x64617461);
      b.setUint32(40, b.lengthInBytes - 44, Endian.little);
      final file = await File('${folder.path}/buffer.wav')
          .writeAsBytes(b.buffer.asUint8List());
      final track = Track('', file.path, 'Silent buffer');
      await audio.align();
      await audio.prepare(track);
      expect(track.durationUs, closeTo(6000000, 20000));
      expect((await audio.status())['bufferUs'], greaterThan(0));
      await audio.mix({'gain': 0.0, 'channel': 'full', 'rate': 1.0});
      await audio.schedule(audio.now() + 500000, 0, true);
      await tester.pump(const Duration(milliseconds: 1300));
      expect((await audio.status())['positionUs'], greaterThan(0));
      await audio.schedule(audio.now() + 350000, 3000000, false);
      await tester.pump(const Duration(milliseconds: 850));
      final paused = await audio.status();
      expect(paused['playing'], isFalse);
      expect(paused['positionUs'], closeTo(3000000, 1000));
    } finally {
      await audio.close();
      await folder.delete(recursive: true);
    }
  });
}

// The welcome artwork animates continuously and device status refreshes
// periodically, so an unbounded pumpAndSettle would be unreliable here.
extension on WidgetTester {
  Future<void> pumpAndSettleForNavigation() async {
    await pump();
    await pump(const Duration(milliseconds: 500));
    await pump();
  }
}
