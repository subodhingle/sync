import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../models/models.dart';
import '../../core/protocol.dart';
import '../authentication/cipher.dart';

class _Link {
  _Link(this.socket);
  final WebSocket socket;
  final cipher = CipherSession();
  Future<void> tail = Future.value();
  bool closed = false;
  Future<void> send(Json j) {
    final bytes = utf8.encode(jsonEncode(j));
    final result = tail.then((_) async {
      if (closed) throw StateError('Peer left');
      socket.add(await cipher.sealBytes(bytes));
    });
    tail = result.catchError((Object _) {
      close();
    });
    return result;
  }

  void close() {
    if (closed) return;
    closed = true;
    unawaited(socket.close().catchError((_) {}));
  }
}

class Lan {
  Lan(this.onMessage, this.onLost, this.now);
  final void Function(String, Json) onMessage;
  final void Function(String) onLost;
  final int Function() now;
  HttpServer? _server;
  final _links = <String, _Link>{};
  final _attempts = <int>[];
  int _opening = 0;
  bool _closing = false;
  int get port => _server?.port ?? 0;
  String? check(String peer) => _links[peer]?.cipher.check;
  static Future<List<String>> addresses() async {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    int rank(String name) {
      if (RegExp(r'^(wlan|ap\d|en0|bridge|swlan|Wi-Fi)').hasMatch(name))
        return 0;
      if (RegExp(r'^(pdp_ip|rmnet|tun|utun|ppp)').hasMatch(name)) return 2;
      return 1;
    }

    list.sort((a, b) => rank(a.name).compareTo(rank(b.name)));
    return [
      for (final i in list)
        for (final a in i.addresses)
          if (privateIp(a.address)) a.address,
    ];
  }

  Future<void> host(String pin, {bool loopback = false}) async {
    _closing = false;
    _server = await HttpServer.bind(
      loopback ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4,
      0,
    );
    _server!.idleTimeout = const Duration(seconds: 10);
    _server!.listen((request) async {
      final ip = request.connectionInfo?.remoteAddress.address ?? '';
      _attempts.removeWhere((n) => now() - n > 60000000);
      if (_closing ||
          !(privateIp(ip) || (loopback && ip == '127.0.0.1')) ||
          request.uri.path != '/v1' ||
          !WebSocketTransformer.isUpgradeRequest(request) ||
          _attempts.length >= 24 ||
          _opening >= 6 ||
          _links.length >= 15) {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      _opening++;
      _attempts.add(now());
      try {
        final socket = await WebSocketTransformer.upgrade(
          request,
          compression: CompressionOptions.compressionOff,
        );
        await _pair('net-${secret(8)}', socket, pin, true);
      } catch (_) {
        /* Malformed or unauthenticated connections are discarded. */
      } finally {
        _opening--;
      }
    }, onError: (Object _) {});
    try {
      await _udpBind(port);
    } on SocketException {
      /* Fall back to encrypted WebSocket clock probes. */
    }
  }

  Future<void> connect(Invite invite) async {
    _closing = false;
    final socket = await WebSocket.connect(
      'ws://${invite.endpoint}/v1',
      compression: CompressionOptions.compressionOff,
    ).timeout(const Duration(seconds: 8));
    await _pair('host', socket, invite.pin, false);
    _remote = InternetAddress(invite.host);
    _remotePort = invite.port;
    try {
      await _udpBind(0);
    } on SocketException {
      /* Control channel fallback. */
    }
  }

  Future<void> _pair(
    String peer,
    WebSocket socket,
    String pin,
    bool hosting,
  ) async {
    final link = _Link(socket);
    final input = StreamIterator(socket);
    final cipher = link.cipher;
    Future<Json> receive() async {
      if (!await input.moveNext().timeout(const Duration(seconds: 12)))
        throw const FormatException('Pairing closed');
      final raw = input.current;
      if (raw is! String || raw.length > 4096)
        throw const FormatException('Invalid pairing');
      return jsonDecode(raw) as Json;
    }

    try {
      socket.pingInterval = const Duration(seconds: 6);
      if (hosting) {
        socket.add(jsonEncode(await cipher.challenge(pin)));
        socket.add(jsonEncode(await cipher.accept(await receive())));
      } else {
        socket.add(jsonEncode(await cipher.respond(pin, await receive())));
        await cipher.finish(await receive());
      }
      if (_closing) throw StateError('Session closed');
      _links[peer]?.close();
      _links[peer] = link;
      unawaited(_listen(peer, link, input));
    } catch (_) {
      link.close();
      unawaited(input.cancel());
      rethrow;
    }
  }

  Future<void> _listen(
    String peer,
    _Link link,
    StreamIterator<dynamic> input,
  ) async {
    try {
      while (await input.moveNext()) {
        final frame = input.current;
        if (frame is! Uint8List || frame.length > 180000) break;
        final bytes = await link.cipher.openBytes(frame);
        if (_links[peer] != link || link.closed) break;
        onMessage(peer, jsonDecode(utf8.decode(bytes)) as Json);
      }
    } catch (_) {
      /* Fail closed on any record, sequence or parsing error. */
    } finally {
      link.close();
      unawaited(input.cancel());
      if (_links[peer] == link) {
        _links.remove(peer);
        _dropKey(peer);
        if (!_closing) onLost(peer);
      }
    }
  }

  Future<void> send(String peer, Json data) async {
    final link = _links[peer];
    if (link == null) throw StateError('Disconnected');
    await link.send(data);
  }

  RawDatagramSocket? _udp;
  InternetAddress? _remote;
  int _remotePort = 0;
  final _keys = <String, SecretKey>{};
  final _routes = <String, String>{};
  final _last = <String, int>{};
  final _cipher = Chacha20.poly1305Aead();
  void key(String peer, String tag, String encoded) {
    _dropKey(peer);
    _routes[tag] = peer;
    _keys[peer] = SecretKey(base64Url.decode(encoded));
  }

  void _dropKey(String peer) {
    _keys.remove(peer);
    _last.remove(peer);
    _routes.removeWhere((_, v) => v == peer);
  }

  Future<void> _udpBind(int port) async {
    _udp?.close();
    final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    _udp = udp;
    udp.writeEventsEnabled = false;
    udp.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? packet;
      while ((packet = udp.receive()) != null) {
        unawaited(_packet(packet!, now()));
      }
    }, onError: (Object _) {});
  }

  Future<void> _packet(Datagram packet, int received) async {
    try {
      if (packet.data.length > 512 || packet.data.length < 41) return;
      final tag = ascii.decode(packet.data.sublist(0, 12));
      final peer = _routes[tag];
      if (peer == null) return;
      final box = SecretBox.fromConcatenation(
        packet.data.sublist(12),
        nonceLength: 12,
        macLength: 16,
      );
      final payload = await _cipher.decrypt(box, secretKey: _keys[peer]!);
      final msg = jsonDecode(utf8.decode(payload)) as Json;
      final t1 = msg['a'] as int;
      if (t1 <= (_last[peer] ?? -1) || _routes[tag] != peer) return;
      _last[peer] = t1;
      if (peer == 'host' && msg['type'] == 'pong') {
        onMessage(peer, {...msg, 'd': received});
      } else if (peer != 'host' && msg['type'] == 'ping') {
        await _datagram(
          peer,
          tag,
          {'type': 'pong', 'a': t1, 'b': received, 'c': now()},
          packet.address,
          packet.port,
        );
      }
    } catch (_) {
      /* Invalid, stale or unauthenticated datagram. */
    }
  }

  Future<void> _datagram(
    String peer,
    String tag,
    Json msg,
    InternetAddress ip,
    int port,
  ) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(msg)),
      secretKey: _keys[peer]!,
    );
    _udp?.send([...ascii.encode(tag), ...box.concatenation()], ip, port);
  }

  Future<bool> probe(int a) async {
    if (_udp == null || _remote == null || _keys['host'] == null) return false;
    try {
      await _datagram(
        'host',
        _routes.keys.single,
        {'type': 'ping', 'a': a},
        _remote!,
        _remotePort,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void disconnect(String peer) {
    _dropKey(peer);
    _links.remove(peer)?.close();
  }

  Future<void> close() async {
    _closing = true;
    _udp?.close();
    _udp = null;
    _remote = null;
    for (final k in _links.keys.toList()) {
      disconnect(k);
    }
    await _server?.close(force: true);
    _server = null;
    _keys.clear();
    _routes.clear();
    _last.clear();
    _attempts.clear();
  }
}
