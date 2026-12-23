import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dsrp/dsrp.dart' as srp;

/// One SRP-6a mutual authentication per ordered, reliable connection.
/// Never persist a PIN verifier. Callers rate-limit new connections and
/// close on error. The control layer must *also* require human approval.
class CipherSession {
  CipherSession({String transport = 'lan'}) : _id = 'syncwave/1/$transport';

  final String _id;
  srp.Server? _server;
  srp.User? _user;
  bool _started = false;
  SecretKey? _outbound;
  SecretKey? _inbound;
  String _check = '';
  int _sent = 0, _received = 0;
  final _cipher = Chacha20.poly1305Aead();

  String get check => _check;

  void _start(String pin) {
    if (_started || pin.isEmpty) throw StateError('Invalid pairing attempt');
    _started = true;
  }

  Future<Map<String, dynamic>> challenge(String pin) async {
    _start(pin);
    final id = _id;
    final (server, challenge) = await Isolate.run(() => _challenge(id, pin));
    _server = server;
    return {
      'salt': base64Encode(challenge.verifierKeySalt),
      'B': base64Encode(challenge.ephemeralServerPublicKey),
    };
  }

  Future<Map<String, dynamic>> respond(
    String pin,
    Map<String, dynamic> challenge,
  ) async {
    _start(pin);
    final id = _id;
    final salt = _field(challenge, 'salt');
    final b = _field(challenge, 'B', publicKey: true);
    final user = await Isolate.run(() => _response(id, pin, salt, b));
    _user = user;
    final proof = user.getUserSessionVerifiers();
    return {
      'A': base64Encode(proof.ephemeralUserPublicKey),
      'M1': base64Encode(proof.sessionKeyVerifier),
    };
  }

  Future<Map<String, dynamic>> accept(Map<String, dynamic> response) async {
    final server = _server ?? (throw StateError('No challenge pending'));
    _server = null;
    final a = _field(response, 'A', publicKey: true);
    final m1 = _field(response, 'M1');
    final (proof, session) = await Isolate.run(() async {
      final proof = await server.verifySession(
        ephemeralUserPublicKey: a,
        userSessionKeyVerifier: m1,
      );
      return (proof, server.sessionKey!);
    });
    await _install(session, host: true);
    return {'M2': base64Encode(proof)};
  }

  Future<void> finish(Map<String, dynamic> proof) async {
    final user = _user ?? (throw StateError('No response pending'));
    _user = null;
    await user.verifySession(_field(proof, 'M2'));
    await _install(user.sessionKey, host: false);
  }

  Future<void> _install(Uint8List key, {required bool host}) async {
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKey> derive(String purpose) => kdf.deriveKey(
      secretKey: SecretKey(key),
      info: utf8.encode('$_id/$purpose'),
    );
    try {
      final uplink = await derive('client-to-host');
      final downlink = await derive('host-to-client');
      final code = await (await derive('compare')).extractBytes();
      final number = ByteData.sublistView(Uint8List.fromList(code))
          .getUint32(0);
      _check = (number % 1000000).toString().padLeft(6, '0');
      _outbound = host ? downlink : uplink;
      _inbound = host ? uplink : downlink;
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  /// Independent fresh keys per role allow implicit 96-bit counters.
  /// Serialize sends and receives separately. Skipped or repeated records
  /// cannot authenticate at a different position in the stream.
  static Uint8List _nonce(int sequence) =>
      (ByteData(12)..setUint64(4, sequence)).buffer.asUint8List();

  Future<Uint8List> sealBytes(List<int> bytes) async {
    final key = _outbound ?? (throw StateError('Pairing required'));
    final box = await _cipher.encrypt(
      bytes,
      secretKey: key,
      nonce: _nonce(_sent++),
    );
    return box.concatenation(nonce: false);
  }

  Future<Uint8List> openBytes(Uint8List bytes) async {
    final key = _inbound ?? (throw StateError('Pairing required'));
    if (bytes.length < 16) throw const FormatException('Short sealed record');
    final index = _received;
    final split = bytes.length - 16;
    final clear = await _cipher.decrypt(
      SecretBox(
        Uint8List.sublistView(bytes, 0, split),
        nonce: _nonce(index),
        mac: Mac(Uint8List.sublistView(bytes, split)),
      ),
      secretKey: key,
    );
    if (index != _received) throw StateError('Concurrent record replay');
    _received++;
    return Uint8List.fromList(clear);
  }

  Future<String> seal(List<int> bytes) async =>
      base64Encode(await sealBytes(bytes));
  Future<Uint8List> open(String encoded) => openBytes(base64Decode(encoded));
}

// RFC 5054, Appendix A, group 4. Group and hash are fixed locally and
// cannot be selected by an unauthenticated peer.
final _g = BigInt.from(5);
final _n = BigInt.parse(
  'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E08'
  '8A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B'
  '302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9'
  'A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE6'
  '49286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8'
  'FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D'
  '670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C'
  '180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718'
  '3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D'
  '04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7D'
  'B3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D226'
  '1AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C'
  'BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFC'
  'E0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF',
  radix: 16,
);

Uint8List _field(
  Map<String, dynamic> message,
  String name, {
  bool publicKey = false,
}) {
  final encoded = message[name];
  if (encoded is! String || encoded.length > 512) {
    throw const FormatException('Invalid pairing field');
  }
  final bytes = base64Decode(encoded);
  if (publicKey ? bytes.isEmpty || bytes.length > 384 : bytes.length != 32) {
    throw const FormatException('Invalid pairing length');
  }
  return bytes;
}

Future<(srp.Server, srp.Challenge)> _challenge(String id, String pin) async {
  // These short-lived PIN verifiers exist only during the handshake.
  // Use the RFC-style SHA-256 KDF, with online throttling by the transport.
  final verifier = await srp.User.createSaltedVerificationKey(
    userId: id,
    password: pin,
    generator: _g,
    safePrime: _n,
    kdf: srp.KdfChoice.sha256,
  );
  final server = srp.Server(
    userId: id,
    salt: verifier.salt,
    verifierKey: verifier.key,
    generator: _g,
    safePrime: _n,
    hashFunction: srp.HashFunctionChoice.sha256,
  );
  verifier.erase();
  return (server, await server.createChallenge());
}

Future<srp.User> _response(
  String id,
  String pin,
  Uint8List salt,
  Uint8List b,
) => srp.User.fromUserCredsAndChallenge(
  userId: id,
  password: pin,
  kdf: srp.KdfChoice.sha256,
  challenge: srp.Challenge.fromServer(
    generator: _g,
    safePrime: _n,
    ephemeralServerPublicKey: b,
    verifierKeySalt: salt,
    hashFunctionChoice: srp.HashFunctionChoice.sha256,
  ),
);
