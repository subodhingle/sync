import 'package:flutter/services.dart';

import '../../models/models.dart';

class Audio {
  static const _channel = MethodChannel('syncwave/audio');
  final _timer = Stopwatch()..start();
  int _base = 0;
  int now() => _base + _timer.elapsedMicroseconds;
  Future<void> align() async {
    int best = 1 << 60;
    for (int i = 0; i < 7; i++) {
      final a = _timer.elapsedMicroseconds;
      final stamp = (await _channel.invokeMethod<int>('now'))!;
      final b = _timer.elapsedMicroseconds;
      if (b - a < best) {
        best = b - a;
        _base = stamp - ((a + b) ~/ 2);
      }
    }
  }

  void controls(void Function(String) handler) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'control') handler(call.arguments as String);
      });
  Future<Json> status() async =>
      (await _channel.invokeMapMethod<String, dynamic>('status'))!;
  Future<void> prepare(Track track) async {
    final j = (await _channel.invokeMapMethod<String, dynamic>('prepare', {
      'path': track.path,
      'title': track.title,
      'artist': track.artist,
    }))!;
    track.durationUs = j['durationUs'];
    if ((j['title'] as String?)?.isNotEmpty == true) track.title = j['title'];
    if ((j['artist'] as String?)?.isNotEmpty == true)
      track.artist = j['artist'];
    track.art = j['art'];
    track.channels = j['channels'] ?? 2;
  }

  Future<Uint8List> reference(String path) async =>
      (await _channel.invokeMethod<Uint8List>('reference', {'path': path}))!;
  Future<void> schedule(int at, int position, bool play) =>
      _channel.invokeMethod('schedule', {
        'atUs': at,
        'positionUs': position,
        'playing': play,
      });
  Future<void> mix(Json settings) => _channel.invokeMethod('mix', settings);
  Future<void> close() => _channel.invokeMethod('dispose');
}
