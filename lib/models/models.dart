import 'dart:typed_data';

typedef Json = Map<String, dynamic>;

class Track {
  Track(
    this.hash,
    this.path,
    this.title, {
    this.artist = '',
    this.durationUs = 0,
    this.channels = 2,
    this.art,
    this.favorite = false,
  });
  final String hash, path;
  String title, artist;
  int durationUs, channels;
  Uint8List? art;
  bool favorite;
  Json metadata() => {
    'hash': hash,
    'title': title,
    'artist': artist,
    'durationUs': durationUs,
    'channels': channels,
  };
  Json save() => {
    ...metadata(),
    'file': path.split('/').last,
    'favorite': favorite,
  };
  factory Track.from(Json j, String path) => Track(
    j['hash'],
    path,
    j['title'],
    artist: j['artist'] ?? '',
    durationUs: j['durationUs'] ?? 0,
    channels: j['channels'] ?? 2,
    favorite: j['favorite'] ?? false,
  );
}

class Peer {
  Peer(this.id, this.name, this.os, this.transport);
  final String id;
  String name, os, transport, route = '', channel = 'full', room = '';
  bool muted = false, ready = false;
  double gain = 1, x = .5, y = .5;
  int delayMs = 0, positionUs = 0, bufferUs = 0, latencyUs = 0;
  int? rssi, battery;
  double? rttMs, offsetMs, jitterMs, skewPpm, confidence, errorMs;
  Json mix() => {
    'gain': gain,
    'channel': channel,
    'room': room,
    'muted': muted,
    'delayMs': delayMs,
    'x': x,
    'y': y,
  };
  Json status() => {
    'route': route,
    'positionUs': positionUs,
    'bufferUs': bufferUs,
    'latencyUs': latencyUs,
    'rssi': rssi,
    'battery': battery,
    'rttMs': rttMs,
    'offsetMs': offsetMs,
    'jitterMs': jitterMs,
    'skewPpm': skewPpm,
    'confidence': confidence,
    'errorMs': errorMs,
  };
  Json json() => {
    'id': id,
    'name': name,
    'os': os,
    'transport': transport,
    'ready': ready,
    ...mix(),
    ...status(),
  };
  void applyMix(Json j) {
    gain = bounded(j['gain'], 0, 1);
    muted = j['muted'] == true;
    delayMs = (j['delayMs'] as int).clamp(-1000, 1000);
    room = shortText(j['room']);
    channel = shortText(j['channel']);
    x = bounded(j['x'], 0, 1);
    y = bounded(j['y'], 0, 1);
  }

  void update(Json j) {
    route = shortText(j['route']);
    positionUs = j['positionUs'];
    bufferUs = j['bufferUs'];
    latencyUs = (j['latencyUs'] as int).clamp(0, 3000000);
    rssi = j['rssi'];
    battery = j['battery'];
    double? metric(String key) => (j[key] as num?)?.toDouble();
    rttMs = metric('rttMs');
    offsetMs = metric('offsetMs');
    jitterMs = metric('jitterMs');
    skewPpm = metric('skewPpm');
    confidence = metric('confidence');
    errorMs = metric('errorMs');
  }

  factory Peer.from(Json j) =>
      Peer(
          j['id'],
          shortText(j['name']),
          shortText(j['os']),
          shortText(j['transport']),
        )
        ..applyMix(j)
        ..update(j)
        ..ready = j['ready'] == true;
}

String shortText(dynamic s) =>
    s is String ? s.substring(0, s.length.clamp(0, 96)) : '';
double bounded(dynamic n, double min, double max) =>
    (n as num).toDouble().clamp(min, max);
