import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../authentication/cipher.dart';
import 'frames.dart';

/// Numbering is part of the public GATT contract. Never renumber.
enum Field {
  session(1),
  host(2),
  client(3),
  request(4),
  authorization(5),
  clock(6),
  playback(7),
  status(8),
  file(9),
  endpoint(10),
  capabilities(11);

  const Field(this.code);
  final int code;

  bool get readable => this == session || this == host || this == capabilities;
  bool get writable => switch (this) {
    client ||
    request ||
    authorization ||
    clock ||
    status ||
    playback ||
    file => true,
    _ => false,
  };
  bool get notifiable => switch (this) {
    authorization || clock || playback || status || file || endpoint => true,
    _ => false,
  };

  static Field channel(dynamic type, {required bool host}) => switch (type) {
    'hello' => host ? authorization : client,
    'approved' || 'deny' || 'end' => authorization,
    'endpoint' => host ? endpoint : request,
    'ping' || 'pong' => clock,
    'prepare' || 'ready' => file,
    'status' || 'devices' => status,
    'request' => host ? playback : request,
    _ => playback,
  };
}

/// A single authenticated BLE link. Independent serializer chains mean
/// ATT write responses, notifications and their ACKs never wait on one
/// another's message queues.
class BleLink {
  BleLink({
    required this.host,
    required String pin,
    required this.maxWrite,
    required this.write,
    required this.deliver,
    required this.failed,
    this.ackTimeout = const Duration(seconds: 2),
  }) : _pin = pin {
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_rx.expired(_age.elapsed) ||
          _age.elapsed - _lastHeard > const Duration(seconds: 40)) {
        _fail('Bluetooth peer timed out');
      } else if (!host &&
          connected &&
          _pending == 0 &&
          _age.elapsed - _lastHeard >= const Duration(seconds: 10)) {
        send({'_ble': 'ping'}).ignore();
      }
    });
  }

  final bool host;
  String _pin;
  final int maxWrite;
  final Future<void> Function(Field, Uint8List) write;
  final void Function(Map<String, dynamic>) deliver;
  final void Function(String) failed;
  final Duration ackTimeout;
  final _session = CipherSession(transport: 'ble');
  final _rx = Reassembly();
  final _ready = Completer<bool>();
  final _age = Stopwatch()..start();
  Duration _lastHeard = Duration.zero;
  late final Timer _watchdog;
  int _sequence = 0;
  int _pending = 0;
  int _queuedRx = 0;
  bool _negotiating = false;
  bool _closed = false;
  bool _paired = false;
  Future<void> _sendQueue = Future.value();
  Future<void> _receiveQueue = Future.value();
  int? _awaiting;
  Completer<bool>? _acked;
  bool get connected => !_closed && _paired;
  String get check => _session.check;

  Future<void> pair() async {
    if (host || _negotiating || _closed) throw StateError('Invalid BLE role');
    _negotiating = true;
    await _raw(Field.request, utf8.encode('{"version":1}'));
    if (!await _ready.future.timeout(const Duration(seconds: 40))) {
      throw StateError(
        'Could not verify the host. Check the PIN and try again.',
      );
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _pin = '';
    _watchdog.cancel();
    if (!_ready.isCompleted) _ready.complete(false);
    final ack = _acked;
    if (ack != null && !ack.isCompleted) ack.complete(false);
  }

  void _fail(String reason) {
    if (_closed) return;
    close();
    failed(reason);
  }

  Future<void> send(Map<String, dynamic> message) {
    if (!connected) throw StateError('Bluetooth pairing required');
    // A newer status will be sampled next cycle. A slow connection must
    // not fill with obsolete position reports ahead of scheduled playback.
    if (_pending > 0 && message['type'] == 'status') return Future.value();
    final bytes = utf8.encode(jsonEncode(message));
    if (bytes.length > Frames.maxMessage) {
      throw const FormatException('BLE control message exceeds 8192 bytes');
    }
    if (_pending >= 32) {
      _fail('Bluetooth is congested. Try Wi-Fi instead.');
      throw StateError('Bluetooth send queue full');
    }
    final field = Field.channel(message['type'], host: host);
    _pending++;
    final op = _sendQueue.then((_) async {
      if (_closed) throw StateError('Bluetooth peer disconnected');
      await _raw(field, await _session.sealBytes(bytes));
    });
    _sendQueue = op.whenComplete(() => _pending--).catchError((Object error) {
      _fail('Bluetooth delivery failed. Reconnect or use Wi-Fi.');
    });
    return op;
  }

  Future<void> _raw(Field field, Uint8List bytes) async {
    final id = _sequence;
    _sequence = (_sequence + 1) & 0xffff;
    final frames = Frames.split(id, bytes, maxWrite);
    if (host) {
      _awaiting = id;
      _acked = Completer<bool>();
    }
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        for (final frame in frames) {
          if (_closed) throw StateError('Link closed');
          await write(field, frame);
        }
        // Client writes already receive ATT responses for every fragment.
        if (!host ||
            await _acked!.future.timeout(ackTimeout, onTimeout: () => false)) {
          return;
        }
      }
      throw TimeoutException('BLE record was not acknowledged');
    } finally {
      _awaiting = null;
      _acked = null;
    }
  }

  void receive(Uint8List frame) {
    if (_closed) return;
    final ack = Frames.ackId(frame);
    if (ack != null) {
      if (host && _awaiting == ack && !_acked!.isCompleted) {
        _lastHeard = _age.elapsed;
        _acked!.complete(true);
      }
      return;
    }
    Delivery? delivery;
    try {
      delivery = _rx.add(frame, _age.elapsed);
    } on FormatException {
      _fail('Incomplete Bluetooth message. Reconnect and try again.');
      return;
    }
    if (delivery == null) return;
    if (++_queuedRx > 32) {
      _fail('Bluetooth receive queue full');
      return;
    }
    final record = delivery;
    _receiveQueue = _receiveQueue
        .then((_) async {
          if (_closed) return;
          final bytes = record.payload;
          if (!host && connected && bytes != null) {
            // Timestamp incoming pongs without waiting one extra ATT RTT.
            await Future.wait([
              write(Field.authorization, Frames.ack(record.id)),
              _handle(bytes),
            ]);
          } else {
            if (!host) await write(Field.authorization, Frames.ack(record.id));
            if (bytes == null || _closed) return;
            await _handle(bytes);
          }
          _lastHeard = _age.elapsed;
        })
        .whenComplete(() => _queuedRx--)
        .catchError((Object error) async {
          if (host && !_paired && !_closed) {
            try {
              await _raw(Field.authorization, utf8.encode('{"denied":true}'));
            } catch (_) {
              // The peer may already be gone.
            }
          }
          _fail(
            _paired ? 'Invalid Bluetooth record' : 'Bluetooth pairing failed',
          );
        });
  }

  Future<void> _handle(Uint8List bytes) async {
    if (connected) {
      final message = _decode(await _session.openBytes(bytes));
      if (_closed) return;
      if (message.containsKey('_ble')) {
        if (host && message['_ble'] == 'ping') {
          await send({'_ble': 'pong'});
        }
      } else {
        deliver(message);
      }
      return;
    }
    if (bytes.length > 1024)
      throw const FormatException('Large handshake packet');
    final data = _decode(bytes);
    if (data.containsKey('denied')) throw StateError('PIN rejected');
    if (host) {
      if (!_negotiating) {
        if (data['version'] != 1)
          throw const FormatException('Invalid BLE version');
        _negotiating = true;
        await _raw(
          Field.authorization,
          utf8.encode(jsonEncode(await _session.challenge(_pin))),
        );
        return;
      }
      await _raw(
        Field.authorization,
        utf8.encode(jsonEncode(await _session.accept(data))),
      );
    } else if (data.containsKey('B')) {
      await _raw(
        Field.authorization,
        utf8.encode(jsonEncode(await _session.respond(_pin, data))),
      );
      return;
    } else {
      await _session.finish(data);
    }
    if (_closed) return;
    _pin = '';
    _paired = true;
    _ready.complete(true);
  }

  static Map<String, dynamic> _decode(Uint8List bytes) =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}
