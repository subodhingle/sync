import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nsd/nsd.dart' as nsd;

import '../../core/protocol.dart';

/// Discovery is a convenience only. Addresses and display names from
/// multicast DNS are untrusted, and every connection must pair independently.
class Discovery {
  Discovery(this.changed);

  static const serviceType = '_syncwave._tcp';
  final void Function() changed;
  final nearby = <String, String>{};
  nsd.Discovery? _browser;
  nsd.Registration? _registration;
  int _generation = 0;
  final _resolved = <nsd.Service, List<String>>{};
  Future<void> _resolver = Future.value();

  // A late Bonjour response must not leave a previous party advertised.
  Future<T> _start<T>(
    Future<T> operation,
    Future<void> Function(T) cancel,
  ) async {
    try {
      return await operation.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      operation.then(cancel).ignore();
      rethrow;
    }
  }

  Future<void> publish(String name, int port) async {
    final generation = ++_generation;
    await _stop();
    if (generation != _generation) return;
    final registration = await _start(
      nsd.register(
        nsd.Service(name: serviceName(name), type: serviceType, port: port),
      ),
      nsd.unregister,
    );
    if (generation != _generation) {
      await nsd.unregister(registration);
      return;
    }
    _registration = registration;
  }

  Future<void> scan() async {
    final generation = ++_generation;
    await _stop();
    if (generation != _generation) return;
    final browser = await _start(
      nsd.startDiscovery(serviceType, autoResolve: false),
      nsd.stopDiscovery,
    );
    if (generation != _generation) {
      await nsd.stopDiscovery(browser);
      return;
    }
    _browser = browser;
    browser.addListener(_update);
    _update();
  }

  void _update() {
    final browser = _browser;
    if (browser == null) return;
    final visible = browser.services.take(64).toSet();
    _resolved.removeWhere((service, _) => !visible.contains(service));
    for (final service in visible) {
      if (_resolved.containsKey(service)) continue;
      _resolved[service] = [];
      // Older Android versions serialize NSD resolution. A stale service
      // can disappear between discovery and resolution, so isolate errors.
      _resolver = _resolver.then((_) async {
        if (browser != _browser || !_resolved.containsKey(service)) return;
        try {
          final endpoints = await _resolve(service)
              .timeout(const Duration(seconds: 6));
          if (browser != _browser || !_resolved.containsKey(service)) return;
          _resolved[service] = endpoints;
          _display();
        } catch (_) {
          // A disappearing or invalid announcement should not stop browsing.
        }
      });
    }
    _display();
  }

  Future<List<String>> _resolve(nsd.Service service) async {
    final resolved = await nsd.resolve(service);
    final port = resolved.port;
    if (port == null || port < 1024 || port > 65535) return [];
    var addresses = resolved.addresses ?? const <InternetAddress>[];
    final host = resolved.host;
    if (addresses.isEmpty && host != null) {
      final address = InternetAddress.tryParse(host);
      if (address != null) {
        addresses = [address];
      } else if (RegExp(r'\.local\.?$', caseSensitive: false).hasMatch(host)) {
        // iOS NSNetService can return only an mDNS hostname. Never perform
        // external DNS lookups on behalf of an untrusted advertisement.
        addresses = await InternetAddress.lookup(
          host,
          type: InternetAddressType.IPv4,
        );
      }
    }
    return [
      for (final ip in addresses)
        if (isLocal(ip)) '${ip.address}:$port',
    ];
  }

  void _display() {
    nearby.clear();
    for (final entry in _resolved.entries) {
      for (final address in entry.value) {
        nearby[address] = serviceName(entry.key.name ?? '');
      }
    }
    changed();
  }

  Future<void> close() async {
    ++_generation;
    await _stop();
  }

  Future<void> _stop() async {
    final browser = _browser;
    final registration = _registration;
    _browser = null;
    _registration = null;
    browser?.removeListener(_update);
    _resolved.clear();
    _resolver = Future.value();
    if (nearby.isNotEmpty) {
      nearby.clear();
      changed();
    }
    await Future.wait([
      if (browser != null) nsd.stopDiscovery(browser),
      if (registration != null) nsd.unregister(registration),
    ]).timeout(const Duration(seconds: 4));
  }

  // Limit advertised instance names by octets, not UTF-16 characters.
  static String serviceName(String name) {
    final output = StringBuffer();
    var bytes = 0;
    for (final rune in name.trim().runes) {
      if (rune < 32 || rune == 127 || rune == 0x202e) continue;
      final character = String.fromCharCode(rune);
      bytes += utf8.encode(character).length;
      if (bytes > 63) break;
      output.write(character);
    }
    return output.isEmpty ? 'SyncWave' : output.toString();
  }

  // Exclude externally routable addresses and the loopback interface.
  static bool isLocal(InternetAddress address) => privateIp(address.address);
}
