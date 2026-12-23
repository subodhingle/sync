import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:file_picker/file_picker.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:permission_handler/permission_handler.dart';

import '../models/models.dart';
import '../core/protocol.dart';
import '../database/store.dart';
import '../services/bluetooth/ble.dart';
import '../services/discovery/discovery.dart';
import '../services/networking/lan.dart';
import '../services/networking/transfer.dart';
import '../services/audio/audio.dart';
import '../services/synchronization/clock.dart';
import '../services/calibration/acoustic.dart';
export '../models/models.dart';

final appProvider = ChangeNotifierProvider<AppState>(
  (ref) => AppState()..init(),
);

class AppState extends ChangeNotifier {
  AppState() : _audio = Audio(), _testRoot = null;
  @visibleForTesting
  AppState.loopback(Audio audio, String directory, Store store)
    : _audio = audio,
      _testRoot = directory {
    _store = store;
  }
  final String? _testRoot;
  bool loaded = false,
      onboarded = false,
      isHost = false,
      inSession = false,
      busy = false,
      playing = false,
      shuffle = false,
      repeat = false,
      syncing = true,
      opus = false;
  bool get locked => _auth.locked;
  bool get canControl => !inSession || isHost || _delegate == id;
  String id = '',
      deviceName = '',
      sessionName = '',
      pin = '',
      endpoint = '',
      wifiStatus = 'Checking',
      error = '',
      phase = 'Choose music or start a party',
      mode = 'hybrid',
      speakerMode = 'party';
  ThemeMode theme = ThemeMode.dark;
  int underruns = 0, fadeMs = 25;
  double master = 1, bass = 0, mid = 0, treble = 0;
  Track? current;
  Peer _me = Peer('', '', '', 'Local');
  int get positionUs => _me.positionUs;
  int get durationUs => current?.durationUs ?? 0;
  int get latencyUs => _me.latencyUs;
  int get bufferUs => _me.bufferUs;
  int get delayMs => _me.delayMs;
  String get route => _me.route;
  String get invite => endpoint.isEmpty ? '' : 'syncwave://$endpoint?pin=$pin';
  String get bluetoothStatus => _ble.status;
  Map<String, String> get nearby => _discovery.nearby;
  Map<String, String> get bleNearby => _ble.nearby;
  int? get suggestionMs => suggestions[id];
  final suggestions = <String, int>{};
  final library = <Track>[], queue = <Track>[], recent = <Track>[];
  final playlists = <String, List<Track>>{};
  final history = <String>[], logs = <String>[];
  final peers = <Peer>[], pending = <Peer>[];
  final _profiles = <String, int>{};
  final Audio _audio;
  late final _discovery = Discovery(_notify);
  late final _ble = BleTransport(
    onMessage: _message,
    onLost: _lost,
    changed: _notify,
  );
  late final _lan = Lan(_message, _lost, _audio.now);
  late Store _store;
  late String _root, _cache;
  bool _disposed = false,
      _closing = false,
      _reconnecting = false,
      _ticking = false,
      _waiting = false,
      _calibrating = false;
  int _epoch = 0,
      _ticks = 0,
      _lastResync = 0,
      _expires = 0,
      _lastProbe = 0,
      _lastSample = 0,
      _version = 0;
  double _rate = 1;
  Timer? _poll, _probe;
  String _session = '',
      _delegate = '',
      _credential = '',
      _target = '',
      _linkMode = '',
      _wanted = '';
  String? _solo;
  ClockSync? _clock;
  Completer<void>? _retrying;
  int _lastUdp = 0, _udpAttempts = 0;
  Timeline _line = Timeline();
  Admission _auth = Admission();
  final _links = <String, String>{}, _pending = <String, String>{};
  final _serial = <String, Future<void>>{};
  final _senders = <String, Sender>{};
  final _probeTimes = <int>{};
  final _tuning = const Correction();
  MediaSource? _source;
  Receiver? _receiver;
  int _now() => _audio.now();
  int _hostNow() => _clock?.host(_now()) ?? _now();
  int _local(int stamp) => _clock?.local(stamp) ?? stamp;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _log(String event) {
    logs.insert(0, '${(_now() / 1000000).toStringAsFixed(1)} s   $event');
    if (logs.length > 120) logs.removeLast();
  }

  void _phase(String value) {
    phase = value;
    _log(value);
    _notify();
  }

  void clearError() {
    error = '';
    _notify();
  }

  void _fail(Object e) {
    if (_disposed || _closing) return;
    error = e.toString().replaceAll(
      RegExp(r'^(Bad state|Exception|FormatException): '),
      '',
    );
    if (pin.isNotEmpty) error = error.replaceAll(pin, '••••••');
    _log(error);
    _notify();
  }

  Future<void> _guard(
    Future<void> Function() action, {
    bool block = false,
  }) async {
    if (block && busy) return;
    if (block) {
      busy = true;
      _notify();
    }
    try {
      await action();
    } catch (e) {
      _fail(e);
    } finally {
      if (block) busy = false;
      _notify();
    }
  }

  Future<void> init() => _guard(() async {
    if (loaded) return;
    error = '';
    await _audio.align();
    if (_testRoot == null) {
      final opened = await Store.open();
      _store = opened.$1;
      _root = opened.$2;
    } else {
      _root = _testRoot;
    }
    final temp = _testRoot ?? (await getTemporaryDirectory()).path;
    _cache = '$temp/syncwave-media';
    await _clearCache();
    final data = await _store.read('library');
    id = data['id'] ?? secret();
    deviceName =
        data['name'] ??
        '${Platform.isIOS ? 'iPhone' : 'Android'} ${id.substring(0, 4)}';
    _me = Peer(id, deviceName, Platform.operatingSystem, 'Local');
    peers
      ..clear()
      ..add(_me);
    onboarded = data['onboarded'] ?? false;
    theme = ThemeMode.values.byName(data['theme'] ?? 'dark');
    _profiles.addAll(Map<String, int>.from(data['profiles'] ?? {}));
    history.addAll(List<String>.from(data['history'] ?? []));
    for (final j in data['tracks'] ?? []) {
      final file = File('$_root/${j['file']}');
      if (await file.exists()) {
        final t = Track.from(j, file.path);
        final art = File('$_root/${t.hash}.art');
        if (await art.exists()) t.art = await art.readAsBytes();
        library.add(t);
      }
    }
    List<Track> restore(dynamic keys) => [
      for (final hash in keys ?? []) ...library.where((t) => t.hash == hash),
    ];
    recent.addAll(restore(data['recent']));
    queue.addAll(restore(data['queue']));
    (data['lists'] as Json? ?? {}).forEach((k, v) => playlists[k] = restore(v));
    bass = data['bass'] ?? 0.0;
    mid = data['mid'] ?? 0.0;
    treble = data['treble'] ?? 0.0;
    fadeMs = data['fade'] ?? 25;
    await _save();
    _audio.controls(_control);
    await _readStatus();
    await refresh();
    loaded = true;
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
  }, block: true);

  Future<void> _clearCache() async {
    final dir = Directory(_cache);
    if (await dir.exists()) {
      await for (final f in dir.list(followLinks: false)) {
        if (f is File) await f.delete();
      }
    } else {
      await dir.create(recursive: true);
    }
  }

  Future<void> _save() {
    List<String> hashes(List<Track> list) => list.map((t) => t.hash).toList();
    return _store.write('library', {
      'id': id,
      'name': deviceName,
      'onboarded': onboarded,
      'theme': theme.name,
      'profiles': _profiles,
      'history': history,
      'tracks': library.map((t) => t.save()).toList(),
      'recent': hashes(recent),
      'queue': hashes(queue),
      'lists': playlists.map((k, v) => MapEntry(k, hashes(v))),
      'bass': bass,
      'mid': mid,
      'treble': treble,
      'fade': fadeMs,
    });
  }

  Future<void> onboard() => _guard(() async {
    onboarded = true;
    await _save();
  });
  Future<void> settings({ThemeMode? theme, String? deviceName}) =>
      _guard(() async {
        if (theme != null) this.theme = theme;
        if (deviceName != null && deviceName.trim().isNotEmpty)
          this.deviceName = _me.name = shortText(deviceName.trim());
        await _save();
      });
  Future<void> refresh() => _guard(() async {
    final ips = _testRoot != null ? ['192.168.0.2'] : await Lan.addresses();
    wifiStatus = ips.isEmpty ? 'No local IPv4' : ips.first;
    if (loaded) await _audio.align();
    unawaited(_battery());
  });
  Future<void> _battery() async {
    try {
      _me.battery = await Battery().batteryLevel;
    } catch (_) {
      _me.battery = null;
    }
  }

  Future<void> _recordHistory() async {
    history.remove(sessionName);
    history.insert(0, sessionName);
    if (history.length > 8) history.removeLast();
    await _save();
  }

  Future<void> _edit(void Function() action) => _guard(() async {
    action();
    await _save();
  });
  Future<void> toggleRepeat() => _edit(() => repeat = !repeat);
  Future<void> toggleShuffle() => _edit(() => shuffle = !shuffle);
  Future<void> favorite(Track t) => _edit(() => t.favorite = !t.favorite);
  Future<void> enqueue(Track t) => _edit(() => queue.add(t));
  Future<void> dequeue(int i) => _edit(() => queue.removeAt(i));
  Future<void> reorder(int from, int to) =>
      _edit(() => queue.insert(to, queue.removeAt(from)));
  Future<void> savePlaylist(String name) =>
      _edit(() => playlists[name] = [...queue]);
  Future<void> loadPlaylist(String name) => _edit(() {
    queue
      ..clear()
      ..addAll(playlists[name]!);
  });
  Future<void> deletePlaylist(String name) =>
      _edit(() => playlists.remove(name));
  Future<void> setOpus(bool value) => _edit(() => opus = value);
  Future<List<Track>> _pick(bool single) async {
    final selected = single
        ? [await FilePicker.pickFile(type: FileType.audio)]
        : await FilePicker.pickFiles(type: FileType.audio);
    final imported = <Track>[];
    for (final pick in selected.whereType<PlatformFile>()) {
      final ext = pick.name.split('.').last.toLowerCase();
      if (pick.path == null || !formats.contains(ext))
        throw const FormatException('Choose a local, supported audio file.');
      final file = File(pick.path!);
      if (await file.length() > maxFileBytes)
        throw const FormatException('Choose a file under 512 MiB.');
      final hash = await digest(file.path);
      var track = library.where((t) => t.hash == hash).firstOrNull;
      if (track == null) {
        final path = '$_root/$hash.$ext';
        await file.copy(path);
        track = Track(
          hash,
          path,
          pick.name.substring(0, pick.name.lastIndexOf('.')),
        );
        library.add(track);
      }
      imported.add(track);
    }
    await _save();
    return imported;
  }

  Future<void> importMusic() => _guard(() async {
    final tracks = await _pick(false);
    if (tracks.isEmpty) return;
    if (inSession && !isHost) {
      if (mode == 'ble' && _wanted.isNotEmpty) await _match();
    } else {
      for (final t in tracks) {
        if (!queue.contains(t)) queue.add(t);
      }
      if (current == null) await _load(tracks.first, false);
      await _save();
    }
  }, block: true);

  Future<void> _networkPermission() async {
    if (!Platform.isAndroid || _testRoot != null) return;
    final sdk = await const MethodChannel('syncwave/audio')
        .invokeMethod<int>('androidVersion');
    if ((sdk ?? 0) >= 37 &&
        !await Permission.accessLocalNetwork.request().isGranted) {
      throw StateError(
        'Allow Nearby devices in Android settings to use local Wi-Fi. Bluetooth-only mode also works without a LAN.',
      );
    }
  }

  Future<void> create(String name, String kind) => _guard(() async {
    if (inSession) return;
    await _reset();
    await refresh();
    sessionName = shortText(name);
    mode = kind;
    pin = pairingPin();
    _session = secret();
    _expires = _now() + const Duration(hours: 8).inMicroseconds;
    try {
      if (mode != 'ble') {
        await _networkPermission();
        final ips = _testRoot != null ? ['192.168.0.2'] : await Lan.addresses();
        if (ips.isEmpty)
          throw StateError('Connect to Wi-Fi or enable your hotspot.');
        await _lan.host(pin, loopback: _testRoot != null);
        endpoint = '${ips.first}:${_lan.port}';
        if (_testRoot == null)
          try {
            await _discovery.publish(name, _lan.port);
          } catch (_) {
            _log('Discovery unavailable. Use QR or IP.');
          }
      }
      if (mode != 'lan') {
        try {
          await _ble.host(_session, name, pin);
        } catch (e) {
          if (mode == 'ble') rethrow;
          mode = 'lan';
          _fail('Bluetooth unavailable. Use QR or LAN.');
        }
      }
      isHost = inSession = true;
      _phase('Waiting for speakers');
      await _recordHistory();
    } catch (_) {
      await _reset();
      rethrow;
    }
  }, block: true);
  Future<void> scan() => _guard(() async {
    if (inSession) return;
    await refresh();
    await _guard(() async {
      await _networkPermission();
      await _discovery.scan();
    });
    await _guard(_ble.scan);
  }, block: true);

  Future<void> join(String address, String code, {bool ble = false}) =>
      _guard(() async {
        if (inSession) return;
        await _reset(keepScan: ble);
        _target = address;
        _linkMode = ble ? 'ble' : 'lan';
        pin = ble ? code : Invite.parse(address, code).pin;
        if (!RegExp(r'^\d{6}$').hasMatch(pin))
          throw const FormatException('Enter the six-digit PIN');
        _phase('Pairing with host');
        try {
          await _connect();
        } catch (_) {
          await _reset();
          throw StateError(
            'Could not pair. Check the address, permissions and PIN.',
          );
        }
      }, block: true);

  Future<void> _connect() async {
    if (_linkMode == 'ble') {
      await _ble.connect(_target, pin);
    } else {
      final invitation = Invite.parse(_target, pin);
      await _networkPermission();
      await _lan.connect(
        _testRoot == null
            ? invitation
            : Invite('127.0.0.1', invitation.port, pin),
      );
    }
    _phase('Waiting for host approval · Compare code ${check('host') ?? '—'}');
    await _send('host', {
      'type': 'hello',
      'id': id,
      'name': deviceName,
      'os': Platform.operatingSystem,
      'token': _credential,
      'delayMs': delayMs,
    });
  }

  bool _isBle(String peer) =>
      peer == 'host' ? _linkMode == 'ble' : peer.startsWith('ble-');
  Future<void> _send(String peer, Json data) =>
      _isBle(peer) ? _ble.send(peer, data) : _lan.send(peer, data);
  Future<void> _all(Json data) async {
    await Future.wait(
      _links.values.toList().map((peer) => _guard(() => _send(peer, data))),
    );
  }

  Future<void> _disconnect(String peer) async {
    if (_isBle(peer)) {
      await _ble.disconnect(peer);
    } else {
      _lan.disconnect(peer);
    }
    _lost(peer);
  }

  void _lost(String peer) {
    if (_closing || _disposed) return;
    if (peer == 'host') {
      if (!inSession) {
        _phase('Disconnected');
        return;
      }
      if (_reconnecting) {
        if (_retrying?.isCompleted == false) _retrying!.complete();
        return;
      }
      _reconnecting = true;
      _probe?.cancel();
      _clock?.dispose();
      _clock = null;
      _probeTimes.clear();
      _me.ready = false;
      if (current != null)
        unawaited(
          _guard(() => _audio.schedule(_now() + 50000, positionUs, false)),
        );
      playing = false;
      _phase('Host disconnected. Reconnecting…');
      unawaited(_retry(_epoch));
      return;
    }
    final p = _links.keys.where((k) => _links[k] == peer).firstOrNull;
    final waiting = _pending.keys.where((k) => _pending[k] == peer).firstOrNull;
    _pending.remove(waiting);
    pending.removeWhere((e) => e.id == waiting);
    if (p != null) {
      _links.remove(p);
      peers.removeWhere((e) => e.id == p);
      _senders.remove(peer)?.cancel();
      if (_delegate == p) _delegate = '';
      _phase('A speaker left');
      unawaited(_guard(_commitIfReady));
    }
    _notify();
  }

  Future<void> _retry(int epoch) async {
    for (int n = 1; n <= 6; n++) {
      await Future<void>.delayed(Duration(seconds: min(n, 5)));
      if (epoch != _epoch || !_reconnecting) return;
      try {
        final attempt = _retrying = Completer<void>();
        await _connect();
        await attempt.future.timeout(const Duration(seconds: 10));
        if (!_reconnecting || epoch != _epoch) return;
      } catch (_) {
        _log('Reconnect attempt $n failed');
      }
      if (epoch != _epoch || !_reconnecting) return;
      await _disconnect('host');
    }
    await leave();
    _fail('Host unavailable. Rejoin when in range.');
  }

  Future<void> leave() => _guard(() async {
    if (isHost) {
      try {
        await _all({'type': 'end'}).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    await _reset();
    _phase('Choose music or start a party');
  });
  Future<void> _reset({bool keepScan = false}) async {
    _closing = true;
    _epoch++;
    _version++;
    try {
      _probe?.cancel();
      _clock?.dispose();
      _clock = null;
      _probeTimes.clear();
      for (final sender in _senders.values) {
        sender.cancel();
      }
      _senders.clear();
      await _receiver?.close();
      _receiver = null;
      _source = null;
      await _lan.close();
      if (!keepScan) await _ble.close();
      try {
        await _discovery.close();
      } catch (_) {}
      if (current != null) await _audio.close();
      current = null;
      _line = Timeline();
      _auth = Admission();
      _rate = 1;
      _links.clear();
      _pending.clear();
      pending.clear();
      _serial.clear();
      _me
        ..ready = false
        ..positionUs = 0
        ..gain = 1
        ..muted = false
        ..channel = 'full'
        ..room = ''
        ..errorMs = null
        ..confidence = null
        ..offsetMs = null
        ..rttMs = null
        ..skewPpm = null
        ..jitterMs = null
        ..rssi = null;
      peers
        ..clear()
        ..add(_me);
      _credential = _delegate = _target = _linkMode = pin = sessionName =
          endpoint = _session = _wanted = '';
      if (_retrying?.isCompleted == false) _retrying!.complete();
      _retrying = null;
      _reconnecting = _waiting = inSession = isHost = playing = false;
      syncing = true;
      _solo = null;
      _lastSample = _lastProbe = _lastResync = 0;
      suggestions.clear();
      speakerMode = 'party';
      master = 1;
      await _clearCache();
    } finally {
      _closing = false;
      _notify();
    }
  }

  void _message(String peer, Json data) {
    if (_closing || _disposed) return;
    final received = _now(), epoch = _epoch;
    final tail = _serial[peer] ?? Future<void>.value();
    _serial[peer] = tail
        .then((_) async {
          if (epoch != _epoch) return;
          if (isHost) {
            await _fromClient(peer, data, received);
          } else if (peer == 'host') {
            await _fromHost(data, received);
          }
        })
        .catchError((Object e) async {
          if (epoch != _epoch) return;
          if (!isHost &&
              inSession &&
              const {'prepare', 'chunk', 'complete'}.contains(data['type'])) {
            await _guard(
              () => _send('host', {'type': 'failed', 'version': _version}),
            );
          }
          _fail(e);
        });
  }

  Future<void> _deny(String peer) async {
    try {
      await _send(peer, {'type': 'deny'});
    } finally {
      await _disconnect(peer);
    }
  }

  Future<void> _fromClient(String peer, Json data, int received) async {
    final type = data['type'];
    if (type == 'hello') {
      final key = shortText(data['id']);
      if (_auth.returning(key, data['token']) &&
          _links[key] != null &&
          _links[key] != peer) {
        await _disconnect(_links[key]!);
      }
      if (!RegExp(r'^[A-Za-z0-9_-]{24}$').hasMatch(key) ||
          key == id ||
          _links.containsValue(peer) ||
          _pending.containsValue(peer) ||
          _links.containsKey(key) ||
          _pending.containsKey(key) ||
          peers.length + pending.length >= 10 ||
          !_auth.mayRequest(key, data['token'])) {
        return _deny(peer);
      }
      final p = Peer(
        key,
        shortText(data['name']),
        shortText(data['os']),
        _isBle(peer) ? 'BLE' : 'Wi-Fi',
      );
      p.delayMs = (data['delayMs'] as int? ?? 0).clamp(-1000, 1000);
      pending.add(p);
      _pending[key] = peer;
      if (_auth.returning(key, data['token'])) {
        await approve(key, true);
      } else {
        _notify();
      }
      return;
    }
    final key = _links.keys.where((k) => _links[k] == peer).firstOrNull;
    if (key == null) return;
    final p = peers.firstWhere((p) => p.id == key);
    switch (type) {
      case 'ping':
        await _send(peer, {
          'type': 'pong',
          'a': data['a'],
          'b': received,
          'c': _now(),
        });
      case 'status':
        p.update(data);
        if (data['delayMs'] is int)
          p.delayMs = (data['delayMs'] as int).clamp(-1000, 1000);
      case 'ready':
        if (_source == null ||
            data['hash'] != _source!.track.hash ||
            data['version'] != _version ||
            p.ready)
          return;
        p.update(data);
        p.ready = true;
        if (_waiting) {
          await _commitIfReady();
        } else if (!_calibrating) {
          final at = _now() + _lead();
          final seq = ++_line.sequence;
          await _send(peer, {
            'type': 'command',
            'seq': seq,
            'at': at,
            'position': _line.read(at),
            'play': _line.running,
            'version': _version,
          });
        }
      case 'ack':
        if (data['version'] == _version) _senders[peer]?.ack(data['offset']);
      case 'request':
        if (key == _delegate)
          await _action(data['action'], data['position'] ?? 0);
      case 'failed':
        if (data['version'] != _version) return;
        _senders.remove(peer)?.cancel();
        _phase('Could not prepare audio on ${p.name}');
        _fail(
          '${p.name} could not prepare this track. Choose a different file or remove the speaker.',
        );
    }
    _notify();
  }

  Future<void> approve(String key, bool allow) => _guard(() async {
    if (!isHost) return;
    final peer = _pending.remove(key);
    if (peer == null) return;
    final p = pending.firstWhere((p) => p.id == key);
    pending.remove(p);
    if (!allow || locked && !_auth.tokens.containsKey(key)) return _deny(peer);
    final token = _auth.grant(key);
    if (mode == 'hybrid' && _isBle(peer)) {
      await _send(peer, {
        'type': 'endpoint',
        'endpoint': endpoint,
        'token': token,
      });
      return;
    }
    _links[key] = peer;
    peers.add(p);
    final tag = secret(9), udpKey = secret(32);
    if (!_isBle(peer)) _lan.key(peer, tag, udpKey);
    await _send(peer, {
      'type': 'approved',
      'session': _session,
      'name': sessionName,
      'token': token,
      'mode': mode,
      'tag': tag,
      'udpKey': udpKey,
      'sync': syncing,
    });
    await _sendMix(p);
    await _devices();
    if (_source != null) await _offer(peer);
  });
  Future<void> lock(bool value) => _guard(() async {
    if (!isHost) return;
    _auth.locked = value;
    if (value) {
      for (final p in pending.toList()) {
        await approve(p.id, false);
      }
    }
  });
  Future<void> remove(String key) => _guard(() async {
    if (!isHost) return;
    final peer = _links[key];
    if (peer == null) return;
    _auth.revoke(key);
    await _deny(peer);
  });
  Future<void> transfer(String key) => _guard(() async {
    if (!isHost || key != id && !_links.containsKey(key)) return;
    _delegate = _delegate == key || key == id ? '' : key;
    await _all({'type': 'control', 'delegate': _delegate});
    _phase(
      _delegate.isEmpty
          ? 'Playback control returned to host'
          : 'Playback control shared',
    );
  });

  Future<void> _fromHost(Json j, int received) async {
    final type = j['type'];
    if (type == 'deny' || type == 'end') {
      await _reset();
      _phase(
        type == 'end' ? 'Session ended' : 'Join declined or access revoked',
      );
      return;
    }
    if (type == 'endpoint' && _linkMode == 'ble' && !inSession) {
      _target = Invite.parse(j['endpoint'], pin).endpoint;
      _credential = j['token'];
      _linkMode = 'lan';
      await _ble.close();
      await _connect();
      return;
    }
    if (type == 'approved' && (!inSession || _reconnecting)) {
      if (_reconnecting && _session != j['session'])
        throw StateError('Session changed');
      _session = j['session'];
      _credential = j['token'];
      sessionName = shortText(j['name']);
      mode = j['mode'];
      syncing = j['sync'] == true;
      _reconnecting = false;
      inSession = true;
      if (_retrying?.isCompleted == false) _retrying!.complete();
      _line = Timeline();
      if (_linkMode == 'lan') _lan.key('host', j['tag'], j['udpKey']);
      _clock = ClockSync();
      _lastSample = _lastUdp = _udpAttempts = 0;
      _phase('Measuring clock offset');
      _probe?.cancel();
      _probe = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => _probeClock(),
      );
      await _recordHistory();
      return;
    }
    if (!inSession || _reconnecting) return;
    switch (type) {
      case 'pong':
        final a = j['a'] as int;
        if (!_probeTimes.remove(a)) return;
        final clock = _clock!;
        if (clock.sample(a, j['b'], j['c'], j['d'] ?? received)) {
          _lastSample = _now();
          if (j.containsKey('d')) _lastUdp = _lastSample;
          _me
            ..rttMs = clock.rtt / 1000
            ..offsetMs = clock.offset / 1000
            ..skewPpm = clock.drift * 1e6
            ..jitterMs = clock.jitter / 1000
            ..confidence = clock.confidence;
          if (clock.ready) {
            if (current == null && _wanted.isEmpty && _receiver == null)
              _phase('Waiting for host to choose music');
            await _ready();
          }
        }
      case 'prepare':
        _version = j['version'];
        _me.ready = false;
        _wanted = j['hash'];
        _line = Timeline();
        playing = false;
        if (current != null) await _audio.close();
        current = null;
        await _receiver?.close();
        _receiver = null;
        await _clearCache();
        if (mode == 'ble') {
          await _match();
        } else {
          _receiver = Receiver(j, _cache);
          _phase('Receiving ${shortText(j['title'])}');
        }
      case 'chunk':
        if (j['version'] != _version) return;
        final offset = await _receiver!.append(j);
        await _send('host', {
          'type': 'ack',
          'version': _version,
          'offset': offset,
        });
        phase = 'Receiving audio · ${offset * 100 ~/ _receiver!.size}%';
      case 'complete':
        if (j['version'] != _version) return;
        final track = await _receiver!.finish();
        _receiver = null;
        await _prepare(track);
        await _ready();
      case 'command':
        if (j['version'] != _version || !_me.ready) return;
        await _apply(j);
      case 'mix':
        final before = delayMs;
        _me.applyMix(j);
        master = bounded(j['master'], 0, 1);
        speakerMode = j['speakerMode'];
        _solo = j['solo'];
        if (before != delayMs) {
          await _saveDelay();
          await _retime();
        }
        await _mix();
      case 'devices':
        peers
          ..clear()
          ..addAll(
            (j['peers'] as List).map((v) => v['id'] == id ? _me : Peer.from(v)),
          );
        _delegate = j['delegate'] ?? '';
      case 'control':
        _delegate = j['delegate'];
      case 'sync':
        syncing = j['enabled'];
        if (!syncing) {
          _rate = 1;
          await _mix();
        }
    }
    _notify();
  }

  Future<void> _probeClock() async {
    final c = _clock;
    if (c == null || _reconnecting || _closing) return;
    final a = _now();
    final interval = c.ready
        ? (mode == 'ble' ? 4000000 : 1000000)
        : (mode == 'ble' ? 300000 : 60000);
    if (a - _lastProbe < interval ||
        (_probeTimes.isNotEmpty && mode == 'ble' && a - _lastProbe < 1800000))
      return;
    _lastProbe = a;
    _probeTimes.removeWhere((n) => a - n > 3000000);
    _probeTimes.add(a);
    try {
      if (mode != 'ble' &&
          (_udpAttempts++ < 9 ||
              (_lastUdp != 0 && a - _lastUdp < 4000000) ||
              _udpAttempts % 12 == 0) &&
          await _lan.probe(a))
        return;
      await _send('host', {'type': 'ping', 'a': a});
    } catch (_) {
      _probeTimes.remove(a);
    }
  }

  Future<void> _devices() => _all({
    'type': 'devices',
    'delegate': _delegate,
    'peers': peers.map((p) => p.json()).toList(),
  });
  Future<void> _match() async {
    if (_me.ready && current?.hash == _wanted) return;
    final t = library.where((t) => t.hash == _wanted).firstOrNull;
    if (t == null || await digest(t.path) != _wanted) {
      _phase('Import the identical file in Library to join playback');
      return;
    }
    await _prepare(t);
    await _ready();
  }

  Future<void> _ready() async {
    if (!(_clock?.ready ?? false) ||
        current == null ||
        _me.ready ||
        current!.hash != _wanted)
      return;
    _me.ready = true;
    await _send('host', {
      'type': 'ready',
      'version': _version,
      'hash': _wanted,
      ..._me.status(),
    });
    _phase('Buffered and ready');
  }

  String? check(String key) {
    final peer = _pending[key] ?? _links[key] ?? key;
    return _isBle(peer) ? _ble.check(peer) : _lan.check(peer);
  }

  Future<void> _prepare(Track track) async {
    final start = _now();
    await _audio.prepare(track);
    current = track;
    _rate = 1;
    await _readStatus();
    await _mix();
    _log('Decoder prepared in ${(_now() - start) ~/ 1000} ms');
    if (library.contains(track)) {
      if (track.art != null)
        await File('$_root/${track.hash}.art').writeAsBytes(track.art!);
      await _save();
    }
  }

  Future<void> _load(Track track, bool autoplay) async {
    final epoch = _epoch;
    _version++;
    _waiting = false;
    playing = false;
    _line = Timeline();
    _source = null;
    for (final p in peers) {
      p.ready = false;
    }
    for (final s in _senders.values) {
      s.cancel();
    }
    _senders.clear();
    _phase('Preparing ${track.title}');
    await _prepare(track);
    if (epoch != _epoch) return;
    _me.ready = true;
    if (isHost) {
      final version = _version;
      final source = await MediaSource.from(
        track,
        opus && mode != 'ble' && !_calibrating,
        _cache,
      );
      if (epoch != _epoch || version != _version) return;
      _source = source;
      await Future.wait(_links.values.toList().map(_offer));
    }
    _waiting = autoplay;
    if (_waiting) {
      await _commitIfReady();
    } else {
      _phase('Ready · ${track.title}');
    }
  }

  Future<void> _offer(String peer) async {
    final source = _source!;
    final version = _version;
    await _send(peer, {...source.description, 'version': version});
    if (_isBle(peer)) return;
    _senders.remove(peer)?.cancel();
    final sender = _senders[peer] = Sender();
    unawaited(
      _guard(() async {
        try {
          await sender.send(
            source,
            (data) => _send(peer, {...data, 'version': version}),
          );
        } finally {
          if (_senders[peer] == sender) _senders.remove(peer);
        }
      }),
    );
  }

  Future<void> _commitIfReady() async {
    if (!_waiting || _calibrating || current == null) return;
    if (peers.any((p) => !p.ready)) {
      _phase(
        'Waiting for ${peers.where((p) => !p.ready).length} speaker(s) to buffer and sync',
      );
      return;
    }
    final cursor = _line.running ? positionUs : _line.position;
    _waiting = false;
    await _commit(true, cursor >= durationUs ? 0 : cursor);
  }

  int _lead() {
    if (!inSession)
      return max(90000, latencyUs + max(0, -delayMs) * 1000 + 30000);
    return peers
        .map(
          (p) => _tuning.lead(
            rttMs: (p.rttMs ?? 0).clamp(0, 1000),
            jitterMs: (p.jitterMs ?? 0).clamp(0, 500),
            latencyUs: p.latencyUs,
            delayMs: p.delayMs,
            ble: mode == 'ble',
          ),
        )
        .reduce(max);
  }

  Future<void> _commit(bool run, int? position, {int? at}) async {
    if (current == null) return;
    final when = at ?? _now() + _lead();
    final cmd = _line.command(
      when,
      (position ?? _line.read(when)).clamp(0, durationUs),
      run,
    );
    cmd['version'] = _version;
    await _apply(cmd);
    if (isHost) await _all(cmd);
  }

  Future<void> _apply(Json j) async {
    if (!_line.receive(j)) return;
    final at = _local(_line.at) + delayMs * 1000;
    _rate = 1;
    await _mix();
    await _audio.schedule(at, _line.position, _line.running);
    playing = _line.running;
    if (!_calibrating)
      _phase(playing ? (inSession ? 'Playing together' : 'Playing') : 'Paused');
    if (playing &&
        current != null &&
        library.contains(current) &&
        !_calibrating) {
      recent.remove(current);
      recent.insert(0, current!);
      if (recent.length > 30) recent.removeLast();
      unawaited(_guard(_save));
    }
  }

  Future<void> play([Track? track]) => _guard(() async {
    if (inSession && !isHost) {
      await _action('play', 0);
      return;
    }
    if (track != null || current == null) {
      final t = track ?? queue.firstOrNull ?? library.firstOrNull;
      if (t == null) throw StateError('Import music first.');
      return _load(t, true);
    }
    await _action('play', 0);
  }, block: true);
  Future<void> pause() => _guard(() => _action('pause', 0));
  Future<void> stop() => _guard(() => _action('stop', 0));
  Future<void> seek(int us) => _guard(() => _action('seek', us));
  Future<void> next() => _guard(() => _action('next', 0), block: true);
  Future<void> previous() => _guard(() => _action('previous', 0), block: true);
  Future<void> _action(String action, int value) async {
    if (!canControl || _calibrating) return;
    if (inSession && !isHost) {
      await _send('host', {
        'type': 'request',
        'action': action,
        'position': value,
      });
      return;
    }
    if (current == null) return;
    _waiting = false;
    switch (action) {
      case 'play':
        _waiting = true;
        await _commitIfReady();
      case 'pause':
        await _commit(false, null);
      case 'stop':
        await _commit(false, 0);
      case 'seek':
        await _commit(playing, value);
      case 'next':
      case 'previous':
        await _advance(action == 'next' ? 1 : -1);
    }
  }

  Future<void> _advance(int direction, {bool automatic = false}) async {
    final list = queue.isEmpty ? library : queue;
    if (list.isEmpty) return;
    final idx = list.indexOf(current!);
    if (automatic && repeat) {
      await _commit(true, 0);
      return;
    }
    if (automatic && !shuffle && idx + 1 >= list.length) {
      await _commit(false, 0);
      return;
    }
    final next = shuffle && list.length > 1
        ? (idx + 1 + Random().nextInt(list.length - 1)) % list.length
        : (idx + direction) % list.length;
    await _load(list[next], true);
  }

  void _control(String action) {
    if (_disposed || _closing) return;
    if (action == 'route') {
      unawaited(_guard(_readStatus));
      return;
    }
    if (action == 'pause' && !canControl) {
      playing = false;
      _phase('Interrupted. Wait for the host to resume.');
      return;
    }
    if (action == 'play') {
      unawaited(play());
    } else {
      unawaited(_guard(() => _action(action, 0)));
    }
  }

  Future<void> setSync(bool enabled) => _guard(() async {
    syncing = enabled;
    _rate = 1;
    await _mix();
    if (isHost) await _all({'type': 'sync', 'enabled': enabled});
    if (enabled && playing) await _retime();
  });
  Future<void> _retime() async {
    if (current == null || !playing || !_me.ready || _calibrating) return;
    final at = _hostNow() + _lead();
    await _audio.schedule(_local(at) + delayMs * 1000, _line.read(at), true);
    _lastResync = _now();
  }

  Future<void> _readStatus() async {
    final j = await _audio.status();
    _me
      ..positionUs = j['positionUs'] ?? 0
      ..latencyUs = j['latencyUs'] ?? 0
      ..bufferUs = j['bufferUs'] ?? 0;
    underruns = j['underruns'] ?? 0;
    final output = shortText(j['route']);
    if (route != output) {
      _me.route = output;
      _me.delayMs = _profiles[output] ?? 0;
      suggestions.clear();
      _log('Output changed · $output · Check calibration');
      await _retime();
    }
    if (current == null ||
        !playing ||
        _calibrating ||
        _now() < _local(_line.at) + delayMs * 1000 + 150000)
      return;
    if (j['ended'] == true) {
      playing = false;
      if (!inSession || isHost) await _advance(1, automatic: true);
      return;
    }
    if (!syncing || !inSession || !_me.ready || j['playing'] != true) return;
    final error = positionUs - _line.read(_hostNow() - delayMs * 1000);
    _me.errorMs = error / 1000;
    final rate = _tuning.rate(error, _clock?.drift ?? 0);
    if (rate == null) {
      if (_now() - _lastResync > 4000000) {
        await _retime();
        _log('Scheduled correction · ${error ~/ 1000} ms');
      }
    } else if ((_rate - rate).abs() > .00001) {
      _rate = rate;
      await _mix();
    }
  }

  Future<void> _tick() async {
    if (_disposed || _closing || _ticking) return;
    _ticking = true;
    try {
      ++_ticks;
      if (isHost && _now() > _expires) {
        await leave();
        _phase('Session expired');
        return;
      }
      if (_ticks % 240 == 0) {
        unawaited(_battery());
        await _audio.align();
      }
      if (current != null || _ticks % 12 == 0) await _readStatus();
      if (inSession && !_reconnecting) {
        if (!isHost && _ticks % (mode == 'ble' ? 20 : 4) == 0) {
          _me.rssi = _ble.rssi['host'];
          await _send('host', {
            'type': 'status',
            'delayMs': delayMs,
            ..._me.status(),
          });
        }
        if (isHost &&
            _ticks % (mode == 'ble' ? 32 : 8) == 0 &&
            _links.isNotEmpty)
          await _devices();
      }
      if (current != null || inSession) _notify();
    } catch (e) {
      if (error.isEmpty) _fail(e);
    } finally {
      _ticking = false;
    }
  }

  Future<void> _mix() async {
    if (current == null) return;
    await _audio.mix({
      'gain': _me.muted || (_solo != null && _solo != id)
          ? 0.0
          : _me.gain * master,
      'channel': _me.channel,
      'bass': bass,
      'mid': mid,
      'treble': treble,
      'rate': _rate,
      'fadeMs': fadeMs,
    });
  }

  Future<void> _sendMix(Peer p) async {
    if (p == _me) {
      await _mix();
      return;
    }
    final peer = _links[p.id];
    if (peer == null) return;
    await _send(peer, {
      'type': 'mix',
      'master': master,
      'speakerMode': speakerMode,
      'solo': _solo,
      ...p.mix(),
    });
  }

  Future<void> _mixAll() => Future.wait(peers.map(_sendMix));
  Future<void> setMaster(double value) => _guard(() async {
    master = value.clamp(0, 1);
    await _mixAll();
  });
  Future<void> setEq({
    double? bass,
    double? mid,
    double? treble,
    int? fadeMs,
  }) => _guard(() async {
    this.bass = bass ?? this.bass;
    this.mid = mid ?? this.mid;
    this.treble = treble ?? this.treble;
    this.fadeMs = fadeMs ?? this.fadeMs;
    await _mix();
    await _save();
  });
  Future<void> setSpeakerMode(String value) => _guard(() async {
    speakerMode = value;
    for (final (index, p) in peers.indexed) {
      p.channel = switch (value) {
        'stereo' => index.isEven ? 'left' : 'right',
        'surround' => const [
          'left',
          'right',
          'center',
          'rearLeft',
          'rearRight',
          'sub',
        ][index % 6],
        'custom' => p.channel,
        _ => 'full',
      };
    }
    await _mixAll();
  });
  Future<void> assign(
    String key, {
    double? gain,
    bool? muted,
    int? delayMs,
    String? channel,
    String? room,
    double? x,
    double? y,
  }) => _guard(() async {
    if (key != id && !isHost) return;
    final p = peers.firstWhere((p) => p.id == key);
    p.gain = gain?.clamp(0, 1) ?? p.gain;
    p.muted = muted ?? p.muted;
    p.channel = channel ?? p.channel;
    p.room = room ?? p.room;
    p.x = x ?? p.x;
    p.y = y ?? p.y;
    if (delayMs != null) {
      p.delayMs = delayMs.clamp(-1000, 1000);
      if (key == id) {
        await _saveDelay();
        await _retime();
      }
    }
    await _sendMix(p);
  });
  Future<void> setDelay(int value) => assign(id, delayMs: value);
  Future<void> _saveDelay() async {
    _profiles[route] = delayMs;
    await _save();
  }

  Future<void> calibrate() => _guard(() async {
    if (!isHost || peers.length < 2 || _calibrating) return;
    final tracks = await _pick(true);
    if (tracks.isEmpty) return;
    final recorder = AudioRecorder();
    final epoch = _epoch, targets = peers.toList();
    final recording = BytesBuilder(copy: false);
    StreamSubscription<List<int>>? sub;
    bool capturing = false;
    final slots = <int>[];
    suggestions.clear();
    try {
      if (!await recorder.hasPermission())
        throw StateError(
          'Microphone permission denied. Use manual adjustment.',
        );
      final reference = await _audio.reference(tracks.first.path);
      _calibrating = true;
      await _load(tracks.first, false);
      final deadline = _now() + 90000000;
      while (targets.any((p) => !p.ready)) {
        if (epoch != _epoch || _now() > deadline)
          throw StateError('Speakers did not become ready.');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      final input = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      capturing = true;
      final origin = _now();
      sub = input.listen((bytes) {
        if (recording.length < 8000000) recording.add(bytes);
      });
      for (final p in targets) {
        if (epoch != _epoch || !peers.contains(p))
          throw StateError('The group changed. Repeat the measurement.');
        _phase('Measuring ${p.name}');
        _solo = p.id;
        await _mixAll();
        final at = _now() + _lead();
        slots.add(at - origin);
        await _commit(true, 0, at: at);
        await Future<void>.delayed(
          Duration(
            microseconds: max(0, at + 2200000 + p.delayMs * 1000 - _now()),
          ),
        );
        await _commit(false, 0, at: _now() + _lead());
        await Future<void>.delayed(
          Duration(microseconds: _lead() + max(0, p.delayMs) * 1000 + 100000),
        );
      }
      await recorder.stop();
      capturing = false;
      await sub.cancel();
      sub = null;
      final bytes = recording.takeBytes();
      _phase('Comparing arrival times');
      final errors = await Isolate.run(
        () => [
          for (final at in slots)
            arrivalUs(reference, bytes, at - 1300000, at + 1300000) - at,
        ],
      );
      for (final (i, p) in targets.indexed) {
        suggestions[p.id] =
            (p.delayMs + ((errors.first - errors[i]) / 1000).round()).clamp(
              -1000,
              1000,
            );
      }
      _phase('Review the suggested delays');
    } finally {
      if (capturing) await recorder.stop();
      await sub?.cancel();
      await recorder.dispose();
      recording.clear();
      _calibrating = false;
      _solo = null;
      if (epoch == _epoch) {
        if (playing) await _commit(false, 0);
        await _mixAll();
      }
    }
  }, block: true);
  Future<void> acceptCalibration(bool accept) => _guard(() async {
    if (accept) {
      for (final p in peers.toList()) {
        if (suggestions.containsKey(p.id))
          await assign(p.id, delayMs: suggestions[p.id]);
      }
    }
    suggestions.clear();
    _phase(accept ? 'Calibration saved' : 'Suggestions discarded');
  });
  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _poll?.cancel();
    _probe?.cancel();
    _clock?.dispose();
    _clock = null;
    unawaited(_lan.close());
    unawaited(_ble.close());
    unawaited(_discovery.close());
    if (loaded) {
      unawaited(_audio.close());
      unawaited(_store.close());
    }
    super.dispose();
  }
}
