// Render the same WaveMark geometry as the Flutter UI. This script uses the
// Dart SDK bundled with Flutter and needs no image library or network access.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

void main(List<String> arguments) {
  final catalog = arguments.isEmpty
      ? Directory.fromUri(
          Platform.script.resolve(
            '../Runner/Assets.xcassets/AppIcon.appiconset/',
          ),
        )
      : Directory(arguments.single);
  final index = File.fromUri(catalog.uri.resolve('Contents.json'));
  final contents = jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
  final seen = <String>{};
  for (final entry
      in (contents['images'] as List).cast<Map<String, dynamic>>()) {
    final name = entry['filename'] as String;
    if (!seen.add(name)) continue;
    final points = double.parse((entry['size'] as String).split('x').first);
    final scale = int.parse((entry['scale'] as String).split('x').first);
    final file = File.fromUri(catalog.uri.resolve(name));
    final script = File.fromUri(Platform.script);
    if (file.existsSync() &&
        file.lastModifiedSync().isAfter(script.lastModifiedSync()))
      continue;
    file.writeAsBytesSync(_icon((points * scale).round()));
  }
}

Uint8List _icon(int side) {
  final bytes = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void u32(int n) =>
      bytes.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  void chunk(String name, List<int> data) {
    final payload = [...name.codeUnits, ...data];
    u32(data.length);
    bytes.add(payload);
    var crc = 0xffffffff;
    for (final value in payload) {
      crc ^= value;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >> 1) ^ (crc.isOdd ? 0xedb88320 : 0);
      }
    }
    u32(crc ^ 0xffffffff);
  }

  final header = ByteData(8)
    ..setUint32(0, side)
    ..setUint32(4, side);
  chunk('IHDR', [...header.buffer.asUint8List(), 8, 2, 0, 0, 0]);
  const heights = [.2, .45, .64, .33, .53, .28];
  final rgb = Uint8List((3 * side + 1) * side);
  var cursor = 0;
  for (var y = 0; y < side; y++) {
    cursor++; // PNG filter type 0
    final v = (y + .5) / side;
    for (var x = 0; x < side; x++) {
      final u = (x + .5) / side;
      final bar = ((u - .5) / .111 + 2.5).round().clamp(0, 5);
      final dx = u - .5 - (bar - 2.5) * .111;
      final dy = math.max(0.0, (v - .5).abs() - heights[bar] / 2 + .0295);
      final cover = (.5 + (.0295 - math.sqrt(dx * dx + dy * dy)) * side).clamp(
        0.0,
        1.0,
      );
      final t = ((u + (v - .5) * .5) / 1.25).clamp(0.0, 1.0);
      int mix(int a, int b) =>
          ((a + (b - a) * t) * (1 - cover) + 255 * cover).round();
      rgb[cursor++] = mix(0x24, 0x71);
      rgb[cursor++] = mix(0x55, 0x41);
      rgb[cursor++] = mix(0xe8, 0xe6);
    }
  }
  chunk('IDAT', zlib.encode(rgb));
  chunk('IEND', []);
  return bytes.toBytes();
}
