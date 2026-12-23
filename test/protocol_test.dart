import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncwave/core/protocol.dart';
import 'package:syncwave/database/store.dart';
import 'package:syncwave/models/models.dart';
import 'package:syncwave/services/audio/opus.dart';
import 'package:syncwave/services/calibration/acoustic.dart';
import 'package:syncwave/services/networking/lan.dart';
import 'package:syncwave/services/networking/transfer.dart';
import 'package:syncwave/services/synchronization/clock.dart';

void main() {
  test('Invitations restrict destinations, port and PIN', () {
    final invite = Invite.parse('192.168.1.2:50424', '028321');
    expect(Invite.parse(invite.code, '').pin, '028321');
    for (final endpoint in [
      '127.0.0.1:10000',
      '10.0.0.1:443',
      '1.1.1.1:8200',
      '10.0.0.1:8500/path',
      'example.com:8111',
    ]) {
      expect(() => Invite.parse(endpoint, '543210'), throwsFormatException);
    }
  });
  test('Locked session admits only returning unrevoked members', () {
    final acl = Admission();
    final token = acl.grant('a');
    acl.locked = true;
    expect(acl.mayRequest('a', token), isTrue);
    expect(acl.mayRequest('b', token), isFalse);
    acl.revoke('a');
    expect(acl.mayRequest('a', token), isFalse);
  });
  test('Future transitions, late join, duplicate and out of order', () {
    final t = Timeline();
    final start = t.command(2000000, 24000, true);
    expect(t.receive(start), isTrue);
    expect(t.read(2100000), 124000);
    final joinAt = 2400000;
    final late = Timeline()..receive(t.command(joinAt, t.read(joinAt), true));
    expect(late.read(3600000), t.read(3600000));
    final pause = t.command(3800000, t.read(3800000), false);
    expect(t.receive(pause), isTrue);
    expect(t.receive(pause), isFalse);
    expect(t.receive(start), isFalse);
    expect(t.read(4200000), 1824000);
  });
  test('Output latency and manual offset change lead and rate direction', () {
    const tuning = Correction();
    expect(tuning.rate(1100, 0), 1);
    expect(tuning.rate(9000, 0), lessThan(1));
    expect(tuning.rate(-14000, 0), greaterThan(1));
    expect(tuning.rate(31000, 0), isNull);
    expect(
      tuning.lead(rttMs: 20, jitterMs: 5, latencyUs: 300000, delayMs: -850),
      greaterThan(1150000),
    );
  });
  test('SQLite retains calibration independently by output', () async {
    final store = Store(NativeDatabase.memory());
    addTearDown(store.close);
    await store.write('routes', {'Speaker': 0, 'Wired': -12, 'External': -114});
    expect((await store.read('routes'))['External'], -114);
    expect((await store.read('routes'))['Unknown'], isNull);
  });
  test('Silent microphone data cannot produce a correction', () {
    expect(
      () => arrivalUs(Uint8List(16000), Uint8List(64000), 0, 1000000),
      throwsFormatException,
    );
  });
  test(
    'Encrypted WebSocket peers, UDP probes and host disconnection',
    () async {
      final timer = Stopwatch()..start();
      int now() => timer.elapsedMicroseconds;
      final hello = Completer<String>(),
          reply = Completer<Json>(),
          pong = Completer<Json>(),
          lost = Completer<void>();
      final host = Lan(
        (peer, j) {
          if (j['type'] == 'hello') hello.complete(peer);
        },
        (_) {},
        now,
      );
      final client = Lan(
        (peer, j) {
          if (j['type'] == 'pong') {
            pong.complete(j);
          } else {
            reply.complete(j);
          }
        },
        (_) {
          if (!lost.isCompleted) lost.complete();
        },
        now,
      );
      addTearDown(host.close);
      addTearDown(client.close);
      await host.host('935142', loopback: true);
      final address = Invite('127.0.0.1', host.port, '935142');
      await client.connect(address);
      await client.send('host', {'type': 'hello'});
      final peer = await hello.future.timeout(const Duration(seconds: 5));
      expect(client.check('host'), host.check(peer));
      await host.send(peer, {'type': 'approved'});
      expect((await reply.future)['type'], 'approved');
      final key = secret(32), tag = secret(9);
      host.key(peer, tag, key);
      client.key('host', tag, key);
      final a = now();
      expect(await client.probe(a), isTrue);
      final response = await pong.future.timeout(const Duration(seconds: 4));
      expect(response['a'], a);
      expect(response['d'], greaterThan(a));
      await host.close();
      await lost.future.timeout(const Duration(seconds: 5));
    },
  );
  test(
    'Ordered, bounded file transfer, hash verification and duplicate rejection',
    () async {
      final dir = await Directory.systemTemp.createTemp('sw-data-');
      addTearDown(() => dir.delete(recursive: true));
      final file = await File('${dir.path}/silent.wav')
          .writeAsBytes(Uint8List(510000));
      final t = Track(await digest(file.path), file.path, 'Silence');
      final src = await MediaSource.from(t, false, dir.path);
      final receiver = Receiver(src.description, dir.path);
      final sender = Sender();
      await sender.send(src, (j) async {
        if (j['type'] == 'chunk') {
          final end = await receiver.append(j);
          sender.ack(end);
          await expectLater(receiver.append(j), throwsFormatException);
        }
      });
      expect(await digest((await receiver.finish()).path), t.hash);
      final wrong = Receiver({...src.description, 'bytes': 2}, dir.path);
      await wrong.append({
        'sha': t.hash,
        'offset': 0,
        'data': base64.encode([0, 0]),
      });
      await expectLater(wrong.finish(), throwsFormatException);
    },
  );
  test(
    'Opus stream preserves silent PCM frame count through final packet',
    () async {
      final dir = await Directory.systemTemp.createTemp('sw-codec-');
      addTearDown(() => dir.delete(recursive: true));
      final bytes = Uint8List(44 + 4 * 4944);
      final h = ByteData.sublistView(bytes);
      h.setUint32(0, 0x52494646);
      h.setUint32(4, bytes.length - 8, Endian.little);
      h.setUint32(8, 0x57415645);
      h.setUint32(12, 0x666d7420);
      h.setUint32(16, 16, Endian.little);
      h.setUint16(20, 1, Endian.little);
      h.setUint16(22, 2, Endian.little);
      h.setUint32(24, 48000, Endian.little);
      h.setUint32(28, 192000, Endian.little);
      h.setUint16(32, 4, Endian.little);
      h.setUint16(34, 16, Endian.little);
      h.setUint32(36, 0x64617461);
      h.setUint32(40, bytes.length - 44, Endian.little);
      final wav = await File('${dir.path}/in.wav').writeAsBytes(bytes);
      final packets = '${dir.path}/packets', out = '${dir.path}/out.wav';
      expect(OpusFile.encode(wav.path, packets), isTrue);
      OpusFile.decode(packets, out);
      expect(await File(out).length(), bytes.length);
    },
  );
}
