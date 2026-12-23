import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';

typedef _Feed = Int32 Function(
  Pointer<Void>,
  Int64,
  Int64,
  Int64,
  Int64,
  Pointer<Double>,
);

class ClockSync {
  static final _dll = Platform.isIOS
      ? DynamicLibrary.process()
      : DynamicLibrary.open(
          Platform.isWindows ? 'syncwave.dll' : 'libsyncwave.so',
        );
  static final _create = _dll
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'sw_create',
      );
  static final _destroy = _dll
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('sw_destroy');
  static final _feed = _dll
      .lookupFunction<
        _Feed,
        int Function(Pointer<Void>, int, int, int, int, Pointer<Double>)
      >('sw_sample');
  final _clock = _create();
  final _out = calloc<Double>(6);
  int count = 0;
  double get offset => _out[1];
  double get drift => _out[2];
  double get rtt => _out[3];
  double get jitter => _out[4];
  double get confidence => _out[5];
  int get needed => jitter > 2000 || rtt > 100000 ? 28 : 20;
  bool get ready => count >= needed;
  int host(int local) => (local + offset + (local - _out[0]) * drift).round();
  int local(int host) =>
      (_out[0] + (host - _out[0] - offset) / (1 + drift)).round();
  bool sample(int a, int b, int c, int d) {
    final n = _feed(_clock, a, b, c, d, _out);
    if (n > 0) count = n;
    return n > 0;
  }

  void dispose() {
    _destroy(_clock);
    calloc.free(_out);
  }
}

class Correction {
  final int monitor, gentle, resync;
  const Correction({
    this.monitor = 2000,
    this.gentle = 10000,
    this.resync = 30000,
  });
  // Positive error means this renderer is ahead of the shared timeline.
  double? rate(int errorUs, double skew) {
    final magnitude = errorUs.abs();
    if (magnitude > resync) return null;
    final change = magnitude < monitor
        ? 0.0
        : errorUs / (magnitude < gentle ? 5000000 : 2000000);
    return (1 + skew - change).clamp(.98, 1.02);
  }

  int lead({
    required double rttMs,
    required double jitterMs,
    required int latencyUs,
    required int delayMs,
    bool ble = false,
  }) => max(
    ble ? 1800000 : 1000000,
    (4 * rttMs * 1000 + 8 * jitterMs * 1000).ceil() +
        latencyUs +
        delayMs.abs() * 1000 +
        400000,
  );
}
