import 'dart:typed_data';

/// One bounded record at a time per direction and peer. A message sequence
/// is consumed only after the entire record is present. The authenticated
/// record layer is authoritative for replay protection.
abstract final class Frames {
  static const header = 6;
  static const maxMessage = 8192;
  static const maxWire = maxMessage + 16;
  static const maxParts = (maxWire + 13) ~/ 14;
  static const expiry = Duration(seconds: 15);

  static List<Uint8List> split(int id, Uint8List data, int maxWrite) {
    if (maxWrite < 20 ||
        maxWrite > 512 ||
        id < 0 ||
        id > 0xffff ||
        data.isEmpty ||
        data.length > maxWire) {
      throw const FormatException('Invalid BLE control record');
    }
    final stride = maxWrite - header;
    final count = (data.length + stride - 1) ~/ stride;
    return List.generate(count, (part) {
      final from = stride * part;
      final length = (data.length - from).clamp(1, stride);
      final out = Uint8List(header + length);
      ByteData.sublistView(out)
        ..setUint16(0, id)
        ..setUint16(2, part)
        ..setUint16(4, count);
      out.setRange(header, out.length, data, from);
      return out;
    });
  }

  static Uint8List ack(int id) =>
      (ByteData(header)..setUint16(0, id)).buffer.asUint8List();

  static int? ackId(Uint8List data) {
    if (data.length != header) return null;
    final raw = ByteData.sublistView(data);
    return raw.getUint32(2) == 0 ? raw.getUint16(0) : null;
  }
}

typedef Delivery = ({int id, Uint8List? payload});

class Reassembly {
  int _next = 0;
  bool _started = false;
  Duration? _since;
  int _length = 0;
  int _count = 0;
  final Map<int, Uint8List> _parts = {};

  bool expired(Duration now) => _since != null && now - _since! > Frames.expiry;

  /// [Delivery.payload] is null when an ACK was lost and a complete
  /// previous message was retried. Never dispatch that payload twice.
  Delivery? add(Uint8List packet, Duration now) {
    if (expired(now)) throw const FormatException('BLE record expired');
    if (packet.length <= Frames.header || packet.length > 512) {
      throw const FormatException('Invalid BLE packet size');
    }
    final raw = ByteData.sublistView(packet);
    final id = raw.getUint16(0);
    final part = raw.getUint16(2);
    final count = raw.getUint16(4);
    if (count > Frames.maxParts || part >= count) {
      throw const FormatException('Invalid BLE fragment index');
    }
    if (_started && id == ((_next - 1) & 0xffff)) {
      return part == count - 1 ? (id: id, payload: null) : null;
    }
    if (id != _next || (_count != 0 && count != _count)) {
      throw const FormatException('Unexpected BLE message sequence');
    }
    _count = count;
    _since ??= now;
    if (_parts.containsKey(part)) return null;
    _length += packet.length - Frames.header;
    if (_length > Frames.maxWire)
      throw const FormatException('BLE record exceeds limit');
    _parts[part] = Uint8List.sublistView(packet, Frames.header);
    if (_parts.length != count) return null;
    final joined = BytesBuilder(copy: false);
    for (var i = 0; i < count; ++i) {
      joined.add(_parts[i]!);
    }
    _parts.clear();
    _count = 0;
    _length = 0;
    _since = null;
    _started = true;
    _next = (_next + 1) & 0xffff;
    return (id: id, payload: joined.takeBytes());
  }
}
