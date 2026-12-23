import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../../models/models.dart';
import '../audio/opus.dart';

const formats = {'mp3', 'wav', 'flac', 'aac', 'm4a', 'ogg', 'opus'};
const maxFileBytes = 512 * 1024 * 1024;
Future<String> digest(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

class MediaSource {
  MediaSource(this.track, this.path, this.hash, this.size, this.opus);
  final Track track;
  final String path, hash;
  final int size;
  final bool opus;
  Json get description => {
    'type': 'prepare',
    ...track.metadata(),
    'bytes': size,
    'sha': hash,
    'ext': track.path.split('.').last.toLowerCase(),
    'opus': opus,
  };
  static Future<MediaSource> from(
    Track track,
    bool useOpus,
    String cache,
  ) async {
    final path = track.path;
    if (useOpus && path.toLowerCase().endsWith('.wav')) {
      final stream = '$cache/${track.hash}.packets';
      if (await Isolate.run(() => OpusFile.encode(path, stream))) {
        return MediaSource(
          track,
          stream,
          await digest(stream),
          await File(stream).length(),
          true,
        );
      }
    }
    return MediaSource(
      track,
      path,
      track.hash,
      await File(path).length(),
      false,
    );
  }
}

class Sender {
  final _acks = <int, Completer<void>>{};
  bool _cancelled = false;
  void ack(int offset) => _acks.remove(offset)?.complete();
  void cancel() {
    _cancelled = true;
    for (final c in _acks.values) {
      c.complete();
    }
    _acks.clear();
  }

  Future<void> send(
    MediaSource source,
    Future<void> Function(Json) write,
  ) async {
    final file = await File(source.path).open();
    int offset = 0;
    try {
      while (offset < source.size && !_cancelled) {
        final data = await file.read(96 * 1024);
        if (data.isEmpty) throw const FormatException('Source truncated');
        if (_cancelled) return;
        final next = offset + data.length;
        _acks[next] = Completer<void>();
        await write({
          'type': 'chunk',
          'sha': source.hash,
          'offset': offset,
          'data': base64.encode(data),
        });
        offset = next;
        if (_acks.length >= 4)
          await _acks.values.first.future.timeout(const Duration(seconds: 20));
      }
      while (_acks.isNotEmpty) {
        await _acks.values.first.future.timeout(const Duration(seconds: 20));
      }
      if (!_cancelled) await write({'type': 'complete', 'sha': source.hash});
    } finally {
      await file.close();
    }
  }
}

class Receiver {
  Receiver(this.description, this.directory) {
    if (!formats.contains(description['ext']) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(sha) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(description['hash']) ||
        size <= 0 ||
        size > maxFileBytes) {
      throw const FormatException('Invalid transfer');
    }
  }
  final Json description;
  final String directory;
  int get size => description['bytes'];
  String get sha => description['sha'];
  String get path => '$directory/$sha.${description['ext']}';
  int received = 0;
  RandomAccessFile? _out;
  Future<int> append(Json data) async {
    final bytes = base64.decode(data['data']);
    if (data['sha'] != sha ||
        data['offset'] != received ||
        bytes.isEmpty ||
        received + bytes.length > size) {
      throw const FormatException('Unexpected audio block');
    }
    _out ??= await File('$path.part').open(mode: FileMode.write);
    await _out!.writeFrom(bytes);
    received += bytes.length;
    return received;
  }

  Future<void> close() async {
    await _out?.close();
    _out = null;
  }

  Future<Track> finish() async {
    await close();
    if (received != size || await digest('$path.part') != sha)
      throw const FormatException('File verification failed');
    final output = path;
    if (description['opus'] == true) {
      await Isolate.run(() => OpusFile.decode('$output.part', output));
      await File('$path.part').delete();
    } else {
      if (description['hash'] != sha)
        throw const FormatException('Track mismatch');
      await File('$path.part').rename(path);
    }
    return Track.from(description, path);
  }
}
