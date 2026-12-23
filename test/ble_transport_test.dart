import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;
import 'package:flutter_test/flutter_test.dart';

import 'package:syncwave/services/authentication/cipher.dart';
import 'package:syncwave/services/bluetooth/ble.dart';
import 'package:syncwave/services/bluetooth/frames.dart';
import 'package:syncwave/services/bluetooth/link.dart';
import 'package:syncwave/services/discovery/discovery.dart';

void main() {
  group('PIN pairing and record authentication', () {
    test(
      'mutual verification, directional keys, replay and tamper rejection',
      () async {
        final host = CipherSession();
        final client = CipherSession();
        const pin = '314159';
        await expectLater(client.seal([1]), throwsStateError);
        final challenge = await host.challenge(pin);
        final response = await client.respond(pin, challenge);
        final proof = await host.accept(response);
        await client.finish(proof);
        expect(host.check, matches(RegExp(r'^\d{6}$')));
        expect(host.check, client.check);
        final first = await client.seal([1, 2, 3]);
        final second = await client.seal([4]);
        await expectLater(client.open(first), throwsA(anything));
        await expectLater(host.open(second), throwsA(anything));
        final modified = base64Decode(first);
        modified[0] ^= 4;
        await expectLater(host.openBytes(modified), throwsA(anything));
        expect(await host.open(first), [1, 2, 3]);
        await expectLater(host.open(first), throwsA(anything));
        expect(await host.open(second), [4]);
        expect(await client.open(await host.seal([5])), [5]);
        await expectLater(host.accept(response), throwsStateError);
      },
    );

    test('wrong PIN produces no accepted key', () async {
      final host = CipherSession();
      final client = CipherSession();
      final challenge = await host.challenge('010101');
      final response = await client.respond('010102', challenge);
      await expectLater(host.accept(response), throwsA(anything));
      await expectLater(host.seal([0]), throwsStateError);
      await expectLater(client.seal([0]), throwsStateError);
    });

    test('reject malformed handshake before starting expensive work', () async {
      final client = CipherSession();
      await expectLater(
        client.respond('123456', {'salt': 'AA=='}),
        throwsFormatException,
      );
    });
  });

  group('BLE framing', () {
    test('minimum MTU, out-of-order, duplicate and lost ACK', () {
      final payload = Uint8List.fromList(
        List.generate(Frames.maxWire, (i) => i % 251),
      );
      final frames = Frames.split(0, payload, 20);
      final rx = Reassembly();
      const t = Duration.zero;
      expect(rx.add(frames.last, t), isNull);
      for (var i = 0; i < frames.length - 2; ++i) {
        expect(rx.add(frames[i], t), isNull);
        expect(rx.add(frames[i], t), isNull);
      }
      final assembled = rx.add(frames[frames.length - 2], t)!;
      expect(assembled.payload, payload);
      final duplicate = rx.add(frames.last, t)!;
      expect(duplicate.id, assembled.id);
      expect(duplicate.payload, isNull);
      expect(Frames.ackId(Frames.ack(assembled.id)), assembled.id);
      expect(Frames.ackId(frames.first), isNull);
    });

    test(
      'packet loss expires a partial message and invalid lengths fail closed',
      () {
        final parts = Frames.split(0, Uint8List(256), 64);
        final rx = Reassembly();
        rx.add(parts.first, Duration.zero);
        expect(
          () => rx.add(parts.last, const Duration(seconds: 16)),
          throwsFormatException,
        );
        expect(
          () => Frames.split(0, Uint8List(9000), 20),
          throwsFormatException,
        );
        expect(() => Frames.split(0, Uint8List(1), 19), throwsFormatException);
        expect(
          () => Reassembly().add(Uint8List(4), Duration.zero),
          throwsFormatException,
        );
        final skipped = Frames.split(1, Uint8List(10), 32);
        expect(
          () => Reassembly().add(skipped.first, Duration.zero),
          throwsFormatException,
        );
      },
    );
  });

  test(
    'real BLE link pairing, loss recovery, clock messages and reconnect',
    () async {
      for (var round = 0; round < 2; round++) {
        final received = Completer<void>();
        final errors = <String>[];
        final outgoing = <Field>[];
        final command = {'type': 'command', 'position': 19002};
        late final BleLink host, client;
        var dropNotification = false, dropAck = false, deliveries = 0;
        host = BleLink(
          host: true,
          pin: '000934',
          maxWrite: 20,
          ackTimeout: const Duration(milliseconds: 100),
          write: (field, data) async {
            outgoing.add(field);
            if (dropNotification && field == Field.playback) {
              dropNotification = false;
              return;
            }
            client.receive(data);
          },
          deliver: (message) {
            expect(message, {'type': 'ping'});
            received.complete();
          },
          failed: errors.add,
        );
        client = BleLink(
          host: false,
          pin: '000934',
          maxWrite: 63,
          write: (field, data) async {
            if (dropAck && Frames.ackId(data) != null) {
              dropAck = false;
              return;
            }
            host.receive(data);
          },
          deliver: (message) {
            expect(message, command);
            deliveries++;
          },
          failed: errors.add,
        );
        try {
          expect(client.connected, isFalse);
          expect(() => client.send(command), throwsStateError);
          await client.pair();
          expect(client.check, host.check);
          expect(host.connected, isTrue);
          dropNotification = true;
          dropAck = true;
          await host.send(command);
          await client.send({'type': 'ping'});
          await received.future.timeout(const Duration(seconds: 4));
          expect(deliveries, 1);
          expect(outgoing, contains(Field.playback));
          expect(errors, isEmpty);
        } finally {
          client.close();
          host.close();
        }
        expect(client.connected, isFalse);
        expect(host.connected, isFalse);
        expect(() => host.send(command), throwsStateError);
      }
    },
  );

  test('Bluetooth denied, off and unsupported prompt actionable fallback', () {
    expect(bluetoothError(ble.BluetoothLowEnergyState.poweredOn), isNull);
    expect(
      bluetoothError(ble.BluetoothLowEnergyState.unauthorized),
      contains('Settings'),
    );
    expect(
      bluetoothError(ble.BluetoothLowEnergyState.poweredOff),
      contains('Turn on'),
    );
    expect(
      bluetoothError(ble.BluetoothLowEnergyState.unsupported),
      contains('Wi-Fi'),
    );
  });

  test('pairing throttle applies across transient peer IDs', () {
    final limit = PairingLimit();
    for (var i = 0; i < 18; i++) {
      expect(limit.allow(Duration.zero), isTrue);
    }
    expect(limit.allow(const Duration(seconds: 59)), isFalse);
    expect(limit.allow(const Duration(minutes: 1)), isTrue);
  });

  test('mDNS restricts addresses and sanitizes DNS label length', () {
    expect(Discovery.isLocal(InternetAddress('192.168.1.24')), isTrue);
    expect(Discovery.isLocal(InternetAddress('10.0.2.4')), isTrue);
    expect(Discovery.isLocal(InternetAddress('172.32.0.2')), isFalse);
    expect(Discovery.isLocal(InternetAddress('203.0.113.1')), isFalse);
    expect(Discovery.isLocal(InternetAddress.loopbackIPv4), isFalse);
    expect(utf8.encode(Discovery.serviceName('🌊' * 30)).length, 60);
    expect(Discovery.serviceName('\n'), 'SyncWave');
  });
}
