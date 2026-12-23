import 'package:drift/drift.dart' show driftRuntimeOptions;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncwave/database/store.dart';
import 'package:syncwave/providers/app.dart';
import 'package:syncwave/services/audio/audio.dart';
import 'package:syncwave/services/networking/transfer.dart';

/// No devices and no audio output. Only the platform decoder and speaker
/// are replaced. SRP, encrypted WebSocket, UDP, SQLite and native clocks run.
class _Output extends Audio {
  _Output(this.offset);
  final int offset;
  final time = Stopwatch()..start();
  final actions = <(int, int, bool)>[];
  @override
  int now() => time.elapsedMicroseconds + offset;
  @override
  Future<void> align() async {}
  @override
  void controls(void Function(String) handler) {}
  @override
  Future<void> prepare(Track track) async {
    expect(await digest(track.path), track.hash);
    track.durationUs = 30000000;
  }

  @override
  Future<void> mix(Json settings) async {}
  @override
  Future<void> schedule(int at, int position, bool play) async {
    actions.add((at, position, play));
  }

  @override
  Future<Json> status() async => {
    'route': 'Silent buffer',
    'playing': false,
    'latencyUs': 45000,
    'bufferUs': 80000,
  };
  @override
  Future<void> close() async {}
}

Future<void> _until(bool Function() condition, List<AppState> apps) async {
  final t = Stopwatch()..start();
  while (!condition()) {
    for (final a in apps) {
      if (a.error.isNotEmpty) fail(a.error);
    }
    if (t.elapsed.inSeconds > 14)
      fail(apps.map((a) => a.logs.join(' / ')).join('\n'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test(
    'Full session with offset clocks, handoff, scheduled seek, late speaker, revocation and shutdown',
    () async {
      final folder = await Directory.systemTemp.createTemp('sw-group-');
      // Each simulated phone has its own independent in-memory SQLite executor.
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(() {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
      });
      final outputs = [
        _Output(100000000),
        _Output(501000000),
        _Output(9000000),
      ];
      final apps = <AppState>[];
      for (final (n, a) in outputs.indexed) {
        final root = await Directory('${folder.path}/$n').create();
        final app = AppState.loopback(
          a,
          root.path,
          Store(NativeDatabase.memory()),
        );
        apps.add(app);
        await app.init();
        expect(app.error, isEmpty);
      }
      addTearDown(() async {
        for (final a in apps) {
          await a.leave();
          a.dispose();
        }
        await folder.delete(recursive: true);
      });
      final host = apps[0], client = apps[1], late = apps[2];
      await host.create('Test', 'lan');
      Future<void> add(AppState app) async {
        await app.join(host.invite, '');
        await _until(() => host.pending.isNotEmpty, apps);
        expect(host.check(app.id), app.check('host'));
        expect(app.inSession, isFalse);
        await host.approve(app.id, true);
        await _until(() => app.inSession, apps);
      }

      await add(client);
      final file = await File('${folder.path}/silent.wav')
          .writeAsBytes(Uint8List(422000));
      final track = Track(await digest(file.path), file.path, 'Silent buffer');
      host.library.add(track);
      await host.play(track);
      expect(
        outputs[0].actions,
        isEmpty,
        reason: 'Do not schedule before READY',
      );
      await _until(() => outputs[1].actions.isNotEmpty, apps);
      final a = outputs[0].actions.last, b = outputs[1].actions.last;
      expect(a.$3 && b.$3, isTrue);
      expect(b.$1 - a.$1, closeTo(401000000, 20000));
      expect(client.current?.hash, track.hash);
      await host.transfer(client.id);
      await _until(() => client.canControl, apps);
      await client.seek(2000000);
      await _until(() => outputs[0].actions.last.$2 == 2000000, apps);
      await add(late);
      await _until(() => outputs[2].actions.isNotEmpty, apps);
      expect(outputs[2].actions.last.$2, greaterThan(2000000));
      await host.pause();
      await _until(() => !client.playing && !late.playing, apps);
      await host.seek(3777000);
      await host.play();
      await _until(() => outputs[2].actions.last.$3, apps);
      expect(outputs[2].actions.last.$2, 3777000);
      await host.remove(late.id);
      await _until(() => !late.inSession, apps);
      await host.leave();
      await _until(() => !client.inSession, apps);
    },
    timeout: const Timeout(Duration(seconds: 80)),
    skip: const bool.fromEnvironment('SW_NATIVE')
        ? false
        : 'Build native clock first and run with --dart-define=SW_NATIVE=true',
  );
}
