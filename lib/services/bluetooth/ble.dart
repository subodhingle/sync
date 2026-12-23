import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;

import 'link.dart';

ble.UUID _uuid(int code) => ble.UUID.fromString(
  '3727${code.toRadixString(16).padLeft(4, '0')}-65b8-46e6-aeef-a9e9989fab54',
);

/// Central and peripheral roles use the same control protocol.
/// OS-specific identifiers are scoped to this discovery session. These
/// handles must never serve as participant identities or credentials.
class BleTransport {
  BleTransport({
    required this.onMessage,
    required this.onLost,
    required this.changed,
  });

  final void Function(String peer, Map<String, dynamic> msg) onMessage;
  final void Function(String peer) onLost;
  final void Function() changed;
  final nearby = <String, String>{};
  final rssi = <String, int>{};
  String status = 'Not checked';
  String? check(String peer) => _links[peer]?.check;
  String? sessionId;

  static final serviceId = _uuid(0);
  static const _attTimeout = Duration(seconds: 6);
  static const _roleError = 'Bluetooth hosting unavailable. Try Wi-Fi instead.';
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _links = <String, BleLink>{};
  final _centrals = <String, ble.Central>{};
  final _peripherals = <String, ble.Peripheral>{};
  final _handles = <ble.UUID, String>{};
  final _attempts = PairingLimit();
  final _clock = Stopwatch()..start();
  final _local = <Field, ble.GATTCharacteristic>{};
  final _remote = <Field, ble.GATTCharacteristic>{};
  final _radio = _Operations();
  final _incoming = _Operations();
  final _metadata = <ble.UUID, Uint8List>{};
  ble.PeripheralManager? _server;
  ble.CentralManager? _client;
  ble.Peripheral? _target;
  String _pin = '';
  bool _advertising = false;
  bool _scanning = false;
  bool _connecting = false;
  int _nextId = 0;
  int _generation = 0;
  Timer? _signalTimer;
  Timer? _scanLimit;

  void _update(String value) {
    status = value;
    changed();
  }

  Future<void> _enable(
    ble.BluetoothLowEnergyManager manager,
    int generation,
  ) async {
    if (manager.state == ble.BluetoothLowEnergyState.unknown) {
      await manager.stateChanged
          .firstWhere((e) => e.state != ble.BluetoothLowEnergyState.unknown)
          .timeout(const Duration(seconds: 30));
    }
    if (manager.state == ble.BluetoothLowEnergyState.unauthorized &&
        Platform.isAndroid) {
      if (await manager.authorize() &&
          manager.state == ble.BluetoothLowEnergyState.unauthorized) {
        try {
          await manager.stateChanged
              .firstWhere(
                (e) => e.state != ble.BluetoothLowEnergyState.unauthorized,
              )
              .timeout(const Duration(seconds: 4));
        } on TimeoutException {
          // Fall through to the actionable error for a stale permission state.
        }
      }
    }
    if (generation != _generation)
      throw StateError('Bluetooth operation cancelled');
    final error = bluetoothError(manager.state);
    if (error != null) throw StateError(error);
    _subscriptions.add(
      manager.stateChanged.listen((event) {
        final message = bluetoothError(event.state);
        if (generation != _generation || message == null) return;
        for (final peer in _links.keys.toList()) {
          _lost(peer, message);
        }
        _update(message);
      }),
    );
  }

  Future<void> host(String sessionId, String name, String pin) async {
    await close();
    final generation = _generation;
    try {
      final server = _server = ble.PeripheralManager();
      await _enable(server, generation);
      _metadata.addAll({
        _uuid(Field.session.code): utf8.encode(sessionId),
        _uuid(Field.host.code): utf8.encode(name),
        _uuid(Field.capabilities.code): utf8.encode('SW1 SRP BLE LAN'),
      });
      this.sessionId = sessionId;
      _pin = pin;
      for (final field in Field.values) {
        _local[field] = ble.GATTCharacteristic.mutable(
          uuid: _uuid(field.code),
          properties: [
            if (field.readable) ble.GATTCharacteristicProperty.read,
            if (field.writable) ble.GATTCharacteristicProperty.write,
            if (field.notifiable) ble.GATTCharacteristicProperty.notify,
          ],
          permissions: [
            if (field.readable) ble.GATTCharacteristicPermission.read,
            if (field.writable) ble.GATTCharacteristicPermission.write,
          ],
          descriptors: const [],
        );
      }
      _subscriptions.add(
        server.characteristicReadRequested.listen((event) {
          _read(
            server,
            event,
          ).catchError((Object _) => _update('Bluetooth read failed'));
        }),
      );
      _subscriptions.add(
        server.characteristicWriteRequested.listen((event) {
          _incoming.run(() => _write(server, event)).catchError((Object _) {
            final peer = _handles[event.central.uuid];
            if (peer != null) _lost(peer, 'Bluetooth write failed');
          });
        }),
      );
      // iOS exposes subscriptions rather than GATT connection state.
      _subscriptions.add(
        server.characteristicNotifyStateChanged.listen((event) {
          if (event.characteristic.uuid == _uuid(Field.authorization.code) &&
              !event.state) {
            _centralLeft(event.central);
          }
        }),
      );
      if (Platform.isAndroid) {
        _subscriptions.add(
          server.connectionStateChanged.listen((event) {
            if (event.state == ble.ConnectionState.disconnected)
              _centralLeft(event.central);
          }),
        );
      }
      await server.removeAllServices().timeout(_attTimeout);
      await server
          .addService(
            ble.GATTService(
              uuid: serviceId,
              isPrimary: true,
              includedServices: const [],
              characteristics: _local.values.toList(),
            ),
          )
          .timeout(_attTimeout);
      // Supplying an Android advertising name changes the system adapter
      // name. Leave it unset and expose the party name over GATT instead.
      await server
          .startAdvertising(
            ble.Advertisement(
              serviceUUIDs: [serviceId],
              name: Platform.isIOS
                  ? String.fromCharCodes(name.runes.take(8))
                  : null,
            ),
          )
          .timeout(_attTimeout);
      _advertising = true;
      _update('Advertising');
    } catch (error) {
      if (generation == _generation) {
        await close();
        _update(error is StateError ? error.message : _roleError);
      }
      rethrow;
    }
  }

  Future<void> _read(
    ble.PeripheralManager server,
    ble.GATTCharacteristicReadRequestedEventArgs event,
  ) async {
    final value = _metadata[event.characteristic.uuid];
    final offset = event.request.offset;
    if (value == null || offset < 0 || offset > value.length) {
      await server.respondReadRequestWithError(
        event.request,
        error: value == null
            ? ble.GATTError.readNotPermitted
            : ble.GATTError.invalidOffset,
      );
      return;
    }
    await server.respondReadRequestWithValue(
      event.request,
      value: Uint8List.sublistView(value, offset),
    );
  }

  Future<void> _write(
    ble.PeripheralManager server,
    ble.GATTCharacteristicWriteRequestedEventArgs event,
  ) async {
    if (_server != server || _pin.isEmpty) return;
    final central = event.central;
    final request = event.request;
    final requestField = event.characteristic.uuid == _uuid(Field.request.code);
    var id = _handles[central.uuid];
    if (request.offset != 0 ||
        request.value.length > 512 ||
        !Field.values.any(
          (f) => f.writable && _uuid(f.code) == event.characteristic.uuid,
        )) {
      await server.respondWriteRequestWithError(
        request,
        error: ble.GATTError.invalidPDU,
      );
      return;
    }
    if (id == null) {
      if (!requestField ||
          _links.length >= 9 ||
          !_attempts.allow(_clock.elapsed)) {
        await server.respondWriteRequestWithError(
          request,
          error: ble.GATTError.insufficientResources,
        );
        _update('Bluetooth busy. Wait a minute or try Wi-Fi.');
        return;
      }
      final max = await server.getMaximumNotifyLength(central);
      final peer = 'ble-${++_nextId}';
      _handles[central.uuid] = id = peer;
      _centrals[peer] = central;
      _links[peer] = _link(
        peer,
        _pin,
        true,
        max,
        (field, value) => _radio.run(
          () => server.notifyCharacteristic(
            central,
            _local[field]!,
            value: value,
          ),
        ),
      );
    }
    await server.respondWriteRequest(request).timeout(_attTimeout);
    _links[id]?.receive(request.value);
  }

  BleLink _link(
    String peer,
    String pin,
    bool host,
    int max,
    Future<void> Function(Field, Uint8List) write,
  ) {
    return BleLink(
      host: host,
      pin: pin,
      maxWrite: max.clamp(20, 512),
      write: write,
      deliver: (msg) => onMessage(peer, msg),
      failed: (reason) {
        unawaited(_disconnectRadio(peer));
        _lost(peer, reason);
      },
    );
  }

  void _centralLeft(ble.Central central) {
    final peer = _handles[central.uuid];
    if (peer != null) _lost(peer, 'Bluetooth peer disconnected');
  }

  Future<void> scan() async {
    await close();
    final generation = _generation;
    try {
      final client = _client = ble.CentralManager();
      await _enable(client, generation);
      _subscriptions.add(
        client.discovered.listen((event) {
          if (!_scanning || _peripherals.length >= 64) return;
          final id = _handles.putIfAbsent(
            event.peripheral.uuid,
            () => 'nearby-${++_nextId}',
          );
          _peripherals[id] = event.peripheral;
          final label = event.advertisement.name?.trim();
          nearby[id] = label == null || label.isEmpty
              ? 'SyncWave ${id.split('-').last}'
              : label;
          rssi[id] = event.rssi;
          changed();
        }),
      );
      _subscriptions.add(
        client.connectionStateChanged.listen((event) {
          if (event.state == ble.ConnectionState.disconnected &&
              event.peripheral.uuid == _target?.uuid) {
            _target = null;
            _lost('host', 'Bluetooth host disconnected');
          }
        }),
      );
      _subscriptions.add(
        client.characteristicNotified.listen((event) {
          if (event.peripheral.uuid != _target?.uuid) return;
          if (_remote.values.any(
            (entry) => entry.uuid == event.characteristic.uuid,
          )) {
            _links['host']?.receive(event.value);
          }
        }),
      );
      _scanning = true;
      await client
          .startDiscovery(serviceUUIDs: [serviceId])
          .timeout(_attTimeout);
      _scanLimit = Timer(const Duration(seconds: 40), () async {
        await _stopScan();
        if (_generation == generation && !_connecting && _target == null)
          _update('Scan complete');
      });
      _update('Scanning');
    } catch (error) {
      if (generation == _generation) {
        await close();
        _update(
          error is StateError
              ? error.message
              : 'Bluetooth scanning unavailable',
        );
      }
      rethrow;
    }
  }

  Future<void> _stopScan() async {
    _scanLimit?.cancel();
    if (!_scanning) return;
    _scanning = false;
    final client = _client;
    if (client != null) await _bestEffort(client.stopDiscovery);
  }

  Future<void> connect(String peer, String pin) async {
    final client = _client;
    final peripheral = _peripherals[peer];
    if (_connecting || _target != null) throw StateError('Already connecting');
    if (client == null || peripheral == null)
      throw StateError('Scan again to find the party.');
    if (pin.isEmpty) throw StateError('Enter the pairing PIN.');
    final generation = _generation;
    _connecting = true;
    try {
      await _stopScan();
      _target = peripheral;
      _update('Connecting');
      await client.connect(peripheral).timeout(const Duration(seconds: 15));
      if (Platform.isAndroid) {
        // MTU negotiation is optional. A 23-byte ATT MTU works too.
        await _bestEffort(() async {
          await client.requestMTU(peripheral, mtu: 247);
        });
      }
      final services = await client
          .discoverGATT(peripheral)
          .timeout(_attTimeout);
      final service = services.firstWhere(
        (s) => s.uuid == serviceId,
        orElse: () => throw StateError('This is not a SyncWave party.'),
      );
      for (final field in Field.values) {
        _remote[field] = service.characteristics.firstWhere(
          (c) => c.uuid == _uuid(field.code),
          orElse: () => throw StateError('Incompatible SyncWave version.'),
        );
      }
      Future<String> read(Field field) async => utf8.decode(
        await client
            .readCharacteristic(peripheral, _remote[field]!)
            .timeout(_attTimeout),
      );
      if (await read(Field.capabilities) != 'SW1 SRP BLE LAN') {
        throw StateError('Incompatible Bluetooth host.');
      }
      sessionId = await read(Field.session);
      nearby[peer] = await read(Field.host);
      for (final field in Field.values.where((f) => f.notifiable)) {
        await client
            .setCharacteristicNotifyState(
              peripheral,
              _remote[field]!,
              state: true,
            )
            .timeout(_attTimeout);
      }
      final max = await client.getMaximumWriteLength(
        peripheral,
        type: ble.GATTCharacteristicWriteType.withoutResponse,
      );
      if (_generation != generation || _target != peripheral)
        throw StateError('Connection closed');
      final link = _links['host'] = _link(
        'host',
        pin,
        false,
        max,
        (field, value) => _radio.run(
          () => client.writeCharacteristic(
            peripheral,
            _remote[field]!,
            type: ble.GATTCharacteristicWriteType.withResponse,
            value: value,
          ),
        ),
      );
      _update('Verifying PIN');
      await link.pair();
      if (_generation != generation || !link.connected)
        throw StateError('Connection closed');
      final last = rssi[peer];
      if (last != null) rssi['host'] = last;
      _signalTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        _radio.run(() async {
          final signal = await client.readRSSI(peripheral);
          if (link.connected && identical(link, _links['host'])) {
            rssi['host'] = signal;
            changed();
          }
        }).ignore();
      });
      _update('Connected');
    } catch (error) {
      if (generation == _generation) {
        await disconnect('host');
        _update(
          error is StateError
              ? error.message
              : 'Could not connect. Check the PIN and Bluetooth range.',
        );
      }
      rethrow;
    } finally {
      if (generation == _generation) _connecting = false;
    }
  }

  Future<void> send(String peer, Map<String, dynamic> msg) async {
    final link = _links[peer];
    if (link == null) throw StateError('Bluetooth peer is offline');
    await link.send(msg);
  }

  void _lost(String peer, String reason) {
    final link = _links.remove(peer);
    if (link == null) return;
    link.close();
    if (peer == 'host') {
      _signalTimer?.cancel();
      _target = null;
      _remote.clear();
    }
    rssi.remove(peer);
    _update(reason);
    if (peer != 'host' || !_connecting) onLost(peer);
    final central = _centrals.remove(peer);
    if (central != null) _handles.remove(central.uuid);
  }

  Future<void> _disconnectRadio(String peer) async {
    final client = _client;
    final server = _server;
    if (peer == 'host') {
      final target = _target;
      _target = null;
      _remote.clear();
      if (target != null && client != null) {
        await _bestEffort(() => client.disconnect(target));
      }
    } else {
      final central = _centrals.remove(peer);
      if (central != null) {
        _handles.remove(central.uuid);
        if (server != null && Platform.isAndroid) {
          await _bestEffort(() => server.disconnect(central));
        }
      }
    }
  }

  Future<void> disconnect(String peer) async {
    _links.remove(peer)?.close();
    if (peer == 'host') _signalTimer?.cancel();
    rssi.remove(peer);
    await _disconnectRadio(peer);
    changed();
  }

  Future<void> close() async {
    ++_generation;
    _signalTimer?.cancel();
    _scanLimit?.cancel();
    _pin = '';
    _connecting = false;
    for (final link in _links.values) {
      link.close();
    }
    _links.clear();
    final subscriptions = _subscriptions.toList();
    _subscriptions.clear();
    await Future.wait(subscriptions.map((s) => s.cancel()));
    await _stopScan();
    await _disconnectRadio('host');
    final server = _server;
    if (server != null) {
      if (_advertising) await _bestEffort(server.stopAdvertising);
      for (final peer in _centrals.keys.toList()) {
        await _disconnectRadio(peer);
      }
      await _bestEffort(server.removeAllServices);
    }
    _advertising = false;
    _server = null;
    _client = null;
    _metadata.clear();
    _local.clear();
    _peripherals.clear();
    _handles.clear();
    _centrals.clear();
    sessionId = null;
    nearby.clear();
    rssi.clear();
    _update('Idle');
  }
}

String? bluetoothError(ble.BluetoothLowEnergyState state) => switch (state) {
  ble.BluetoothLowEnergyState.poweredOn => null,
  ble.BluetoothLowEnergyState.poweredOff => 'Turn on Bluetooth in Settings.',
  ble.BluetoothLowEnergyState.unauthorized =>
    'Allow Bluetooth in Settings or use Wi-Fi.',
  ble.BluetoothLowEnergyState.unsupported =>
    'Bluetooth LE is unavailable. Try Wi-Fi.',
  ble.BluetoothLowEnergyState.unknown => 'Bluetooth is not ready. Try again.',
};

/// Bound unauthenticated work across all temporary radio identifiers.
class PairingLimit {
  final _attempts = Queue<Duration>();
  bool allow(Duration now) {
    while (_attempts.isNotEmpty &&
        now - _attempts.first >= const Duration(minutes: 1)) {
      _attempts.removeFirst();
    }
    if (_attempts.length >= 18) return false;
    _attempts.add(now);
    return true;
  }
}

// Android permits one outstanding ATT operation on a connection.
// Serializing notifications also avoids simultaneous writes to one
// native characteristic for different subscribers on older Android.
class _Operations {
  Future<void> _tail = Future.value();
  Future<void> run(Future<void> Function() operation) {
    final next = _tail.then(
      (_) => operation().timeout(BleTransport._attTimeout),
    );
    _tail = next.catchError((Object _) {});
    return next;
  }
}

Future<void> _bestEffort(Future<void> Function() fn) async {
  try {
    await fn().timeout(const Duration(seconds: 3));
  } catch (_) {
    // The radio may have been switched off before cancellation.
  }
}
