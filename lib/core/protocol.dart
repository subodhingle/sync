import 'dart:io';
import 'dart:convert';
import 'dart:math';

import '../models/models.dart';

final _random = Random.secure();
String secret([int bytes = 18]) =>
    base64Url.encode(List.generate(bytes, (_) => _random.nextInt(256)));
String pairingPin() => _random.nextInt(1000000).toString().padLeft(6, '0');
bool privateIp(String host) {
  final addr = InternetAddress.tryParse(host);
  if (addr == null || addr.type != InternetAddressType.IPv4) return false;
  final b = addr.rawAddress;
  return b[0] == 10 ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 169 && b[1] == 254);
}

class Invite {
  final String host, pin;
  final int port;
  Invite(this.host, this.port, this.pin);
  String get endpoint => '$host:$port';
  String get code => 'syncwave://$endpoint?pin=$pin';
  static Invite parse(String value, String entered) {
    final input = value.trim();
    final uri = Uri.parse(
      input.startsWith('syncwave://') ? input : 'syncwave://$input',
    );
    final pin = uri.queryParameters['pin'] ?? entered.trim();
    if (uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasFragment ||
        !privateIp(uri.host) ||
        !uri.hasPort ||
        uri.port < 1024 ||
        uri.port > 65535 ||
        !RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const FormatException(
        'Enter a local IPv4 address, port and 6-digit PIN.',
      );
    }
    return Invite(uri.host, uri.port, pin);
  }
}

class Timeline {
  int sequence = -1, position = 0, at = 0;
  bool running = false;
  int read(int now) => position + (running ? max(0, now - at) : 0);
  bool receive(Json j) {
    final seq = j['seq'] as int;
    if (seq <= sequence) return false;
    sequence = seq;
    position = j['position'];
    at = j['at'];
    running = j['play'];
    return true;
  }

  Json command(int when, int pos, bool play) => {
    'type': 'command',
    'seq': sequence + 1,
    'at': when,
    'position': pos,
    'play': play,
  };
}

class Admission {
  final Map<String, String> tokens = {};
  bool locked = false;
  bool returning(String id, String? token) =>
      token != null && tokens[id] == token;
  String grant(String id) => tokens[id] = secret(32);
  void revoke(String id) => tokens.remove(id);
  bool mayRequest(String id, String? token) => !locked || returning(id, token);
}
