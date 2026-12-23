import 'dart:io';
import 'dart:typed_data';

import 'package:opus_codec_dart/opus_codec_dart.dart';

// Transport for canonical PCM WAV. Each packet is 20ms of Opus audio.
// Keep the original header and trim libopus audio-mode lookahead on decode.
class OpusFile {
  static const _frame = 3840, _lookahead = 312 * 4;
  static bool _valid(Uint8List h) {
    if (h.length != 44) return false;
    final b = ByteData.sublistView(h);
    return b.getUint32(0) == 0x52494646 &&
        b.getUint32(8) == 0x57415645 &&
        b.getUint32(12) == 0x666d7420 &&
        b.getUint32(16, Endian.little) == 16 &&
        b.getUint16(20, Endian.little) == 1 &&
        b.getUint16(22, Endian.little) == 2 &&
        b.getUint32(24, Endian.little) == 48000 &&
        b.getUint16(34, Endian.little) == 16 &&
        b.getUint32(36) == 0x64617461;
  }

  static int _size(Uint8List h) =>
      ByteData.sublistView(h).getUint32(40, Endian.little);
  static bool encode(String input, String output) {
    final file = File(input).openSync();
    try {
      final header = file.readSync(44);
      if (!_valid(header) || _size(header) + 44 != file.lengthSync())
        return false;
      initOpus();
      final enc = SimpleOpusEncoder(
        sampleRate: 48000,
        channels: 2,
        application: Application.audio,
      );
      final out = File(output).openSync(mode: FileMode.write);
      try {
        out.writeFromSync(header);
        for (int n = 0; n < _size(header) + _lookahead; n += _frame) {
          final bytes = Uint8List(_frame)..setAll(0, file.readSync(_frame));
          final packet = enc.encode(input: Int16List.view(bytes.buffer));
          out.writeFromSync([packet.length >> 8, packet.length & 255]);
          out.writeFromSync(packet);
        }
      } finally {
        out.closeSync();
        enc.destroy();
      }
      return true;
    } finally {
      file.closeSync();
    }
  }

  static void decode(String input, String output) {
    final file = File(input).openSync();
    try {
      final h = file.readSync(44);
      if (!_valid(h) || _size(h) > 536870912)
        throw const FormatException('Invalid audio stream');
      initOpus();
      final dec = SimpleOpusDecoder(sampleRate: 48000, channels: 2);
      final out = File(output).openSync(mode: FileMode.write);
      try {
        out.writeFromSync(h);
        int skip = _lookahead, remaining = _size(h);
        while (remaining > 0) {
          final size = file.readByteSync() * 256 + file.readByteSync();
          if (size < 1 || size > 1500)
            throw const FormatException('Invalid Opus frame');
          final packet = file.readSync(size);
          if (packet.length != size)
            throw const FormatException('Incomplete audio');
          final bytes = Uint8List.sublistView(dec.decode(input: packet));
          if (bytes.length != _frame)
            throw const FormatException('Unexpected packet duration');
          final take = remaining.clamp(0, bytes.length - skip);
          out.writeFromSync(bytes, skip, skip + take);
          remaining -= take;
          skip = 0;
        }
      } finally {
        out.closeSync();
        dec.destroy();
      }
    } finally {
      file.closeSync();
    }
  }
}
